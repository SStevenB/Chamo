import AppKit
import ChamoCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// Starts everything except the permission prompts (used to check that a build launches).
    var smokeTest = false

    private enum State {
        case idle, thinking
        case answered(Prompts.Answer)
        case failed(String)
    }

    private var statusItem: NSStatusItem!
    private let hotkeys = HotkeyMonitor()
    private let dropdown = AnswerDropdown()
    private let runner = ClaudeRunner()

    private var state = State.idle { didSet { startCycle(); updateIcon(); refreshDropdown() } }
    private var frame = 0                    // position in the cycle when there are several answers
    private var cycleTimer: Timer?
    private var revealed = false { didSet { updateIcon() } }
    private var generation = 0               // ignores results from a question you've replaced
    private var lastImage: QuestionImage?
    private var lastTiming: String?

    private enum Explanation { case none, loading, done(String), failed(String) }
    private var explanation = Explanation.none { didSet { refreshDropdown() } }
    private var permissionTimer: Timer?
    private var terminateSignal: DispatchSourceSignal?

    private var model: String {
        get { UserDefaults.standard.string(forKey: "model") ?? ClaudeRunner.defaultModel }
        set {
            UserDefaults.standard.set(newValue, forKey: "model")
            runner.prewarm(system: Prompts.system, model: newValue)
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: 26)   // fixed, so revealing never shifts other icons
        updateIcon()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        hotkeys.onAction = { [weak self] action in
            switch action {
            case .prepare: Capture.prefetch()
            case .newQuestion: self?.newQuestion()
            case .toggleAnswer: self?.toggleAnswer()
            case .toggleDetails: self?.toggleDetails()
            }
        }

        // Load Vision's text model and start the Claude processes now, not on your first question.
        DispatchQueue.global(qos: .utility).async { OCR.warmUp() }
        runner.prewarm(system: Prompts.system, model: model)
        CapsLockDelay.turnOff()
        // Quit properly when asked to by a signal too, so the Caps Lock delay is put back.
        signal(SIGTERM, SIG_IGN)
        terminateSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminateSignal?.setEventHandler { NSApp.terminate(nil) }
        terminateSignal?.resume()
        if !smokeTest { startPermissionFlow() }
    }

    func applicationWillTerminate(_ note: Notification) {
        CapsLockDelay.restore()
        runner.shutdown()
    }

    private func updateIcon() {
        let icon: StatusIcon
        switch state {
        case .idle: icon = .idle
        case .thinking: icon = .thinking
        case .failed: icon = .problem
        case .answered(.text): icon = revealed ? .text : .ready
        case .answered(.options(let all)):
            icon = !revealed ? .ready : frame < all.count ? .answer(all[frame]) : .pause
        }
        statusItem.button?.image = icon.image
    }

    /// Several answers: 1 → 3 → 4 → empty tile → 1 → … The empty tile marks where the row starts over.
    /// Keeps running while hidden, so revealing drops you in wherever it is.
    private func startCycle() {
        cycleTimer?.invalidate()
        cycleTimer = nil
        frame = 0
        guard case .answered(.options(let all)) = state, all.count > 1 else { return }
        scheduleFrame(count: all.count)
    }

    private func scheduleFrame(count: Int) {
        let t = Timer(timeInterval: frame < count ? 0.9 : 0.5, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.frame = (self.frame + 1) % (count + 1)
            self.updateIcon()
            self.scheduleFrame(count: count)
        }
        cycleTimer = t
        RunLoop.main.add(t, forMode: .common)    // keeps going while a menu is open
    }

    // MARK: Permissions

    private func startPermissionFlow() {
        if !Permissions.screenRecording { Permissions.requestScreenRecording() }
        if !Permissions.accessibility { Permissions.requestAccessibility() }
        if hotkeys.start() { return }
        // Wait until Accessibility is switched on, then start listening (no relaunch needed).
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if Permissions.accessibility && self.hotkeys.start() { t.invalidate() }
        }
    }

    // MARK: Question and answer

    private func newQuestion() {
        generation += 1
        let gen = generation
        runner.cancel()
        dropdown.orderOut(nil)
        explanation = .none
        lastImage = nil
        revealed = false            // every question starts hidden
        state = .thinking
        let start = Date()
        func ms(_ since: Date) -> Int { Int(Date().timeIntervalSince(since) * 1000) }

        Task { @MainActor in
            do {
                let shot = try await Capture.frontWindowScreenshot()
                let captured = ms(start)
                let image = try await Task.detached(priority: .userInitiated) { try QuestionImage.prepare(shot) }.value
                guard gen == self.generation else { return }
                let found = ms(start)
                self.lastImage = image
                let reply = try await self.runner.answer(jpeg: image.jpeg, model: self.model)
                guard gen == self.generation else { return }
                let total = ms(start)
                self.lastTiming = "Last answer: \(total) ms (screenshot \(captured), find \(found - captured), Claude \(total - found))"
                switch reply {
                case .answer(let a):
                    self.state = .answered(a)
                    // Written answers are read in the dropdown, so have the explanation on its way already.
                    if case .text = a { self.explain() }
                case .noQuestion: self.state = .failed("No quiz question found")
                case .unreadable: self.state = .failed("Claude's reply wasn't a usable answer")
                }
            } catch ClaudeError.cancelled {
                return
            } catch {
                guard gen == self.generation else { return }
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    private func toggleAnswer() {
        guard case .answered = state else { return }
        revealed.toggle()
    }

    // MARK: Dropdown

    /// Command+Caps Lock: the answer and explanation, hanging from the icon where the menu would be.
    private func toggleDetails() {
        if dropdown.isVisible { dropdown.orderOut(nil); return }
        if case .answered = state {
            switch explanation {
            case .none, .failed: explain()
            case .loading, .done: break
            }
        }
        dropdown.fill(dropdownSections())
        dropdown.show(below: statusItem.button)
    }

    private func refreshDropdown() {
        guard dropdown.isVisible else { return }
        dropdown.fill(dropdownSections())
        dropdown.show(below: statusItem.button)
    }

    private func dropdownSections() -> [AnswerDropdown.Section] {
        switch state {
        case .idle: return [.init(title: "Chamo", body: "Press ⇧ ⌘ S on a question first.")]
        case .thinking: return [.init(title: "Chamo", body: "Thinking…")]
        case .failed(let why): return [.init(title: "No answer", body: why)]
        case .answered(let a):
            let why: String
            switch explanation {
            case .none, .loading: why = "Explaining…"
            case .done(let s): why = s
            case .failed(let s): why = "Couldn't explain this one: \(s)"
            }
            let section = AnswerDropdown.Section(title: "Explanation", body: why)
            if case .text(let t) = a { return [.init(title: "Answer", body: t, large: true), section] }
            return [section]
        }
    }

    private func explain() {
        guard case .answered(let a) = state else { return }
        let gen = generation
        explanation = .loading
        Task { @MainActor in
            let result: Explanation
            do { result = .done(try await self.runner.explain(a)) } catch { result = .failed(error.localizedDescription) }
            guard gen == self.generation else { return }
            self.explanation = result
        }
    }

    // MARK: Menu

    func menuWillOpen(_ menu: NSMenu) { dropdown.orderOut(nil) }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult func item(_ title: String, _ sel: Selector?, enabled: Bool = true) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            i.isEnabled = enabled
            menu.addItem(i)
            return i
        }
        var answered = false
        if case .answered = state { answered = true }
        if case .failed(let why) = state {
            item(String(why.prefix(120)), nil, enabled: false)
            menu.addItem(.separator())
        }
        item("New Question   ⇧ ⌘ S", #selector(menuNewQuestion))
        item("\(revealed ? "Hide" : "Reveal") Answer   ⌘ ⇧", #selector(menuToggle), enabled: answered)
        item("\(dropdown.isVisible ? "Hide" : "Show") Explanation   ⌘ Caps Lock", #selector(menuDetails), enabled: answered)
        menu.addItem(.separator())

        let sub = NSMenu()
        for m in ClaudeRunner.models {
            let i = NSMenuItem(title: m.name, action: #selector(pickModel(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = m.id
            i.state = m.id == model ? .on : .off
            sub.addItem(i)
        }
        item("Model", nil).submenu = sub
        item("Show Last Image Sent to Claude", #selector(showLastImage), enabled: lastImage != nil)
        if let lastTiming { item(lastTiming, nil, enabled: false) }
        menu.addItem(.separator())

        let ax = Permissions.accessibility, sr = Permissions.screenRecording
        if !ax { item("⚠️ Allow Accessibility (shortcuts)…", #selector(openAX)) }
        if !sr { item("⚠️ Allow Screen Recording (screenshot)…", #selector(openSR)) }
        if !sr || (ax && !hotkeys.isRunning) { item("Relaunch Chamo", #selector(relaunch)) }
        if !ax || !sr { menu.addItem(.separator()) }
        item("Quit Chamo", #selector(quit))
    }

    @objc private func menuNewQuestion() {
        // Let the menu close first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.newQuestion() }
    }
    @objc private func menuDetails() { toggleDetails() }
    @objc private func menuToggle() { toggleAnswer() }
    @objc private func pickModel(_ sender: NSMenuItem) { model = sender.representedObject as? String ?? ClaudeRunner.defaultModel }
    @objc private func openAX() { Permissions.requestAccessibility(); Permissions.openAccessibilitySettings() }
    @objc private func openSR() { Permissions.requestScreenRecording(); Permissions.openScreenRecordingSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func showLastImage() {
        guard let q = lastImage, let img = NSImage(data: q.jpeg) else { return }
        let fit = min(1, 700 / img.size.width, 450 / img.size.height)
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: img.size.width * fit, height: img.size.height * fit))
        view.image = img
        view.imageScaling = .scaleProportionallyUpOrDown
        let alert = NSAlert()
        alert.messageText = "Last image sent to Claude"
        alert.informativeText = q.found ? "Cropped to the question." : "No question was recognized, so the whole window was sent."
        alert.accessoryView = view
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}
