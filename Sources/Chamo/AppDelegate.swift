import AppKit
import ChamoCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// Starts everything except the permission prompts (used to check that a build launches).
    var smokeTest = false

    private enum State {
        case idle, thinking
        case collecting          // context pictures, until Command+` sends them
        case answered(Prompts.Answer)
        case failed(String, title: String = "No answer")
    }

    private var statusItem: NSStatusItem!
    private let hotkeys = HotkeyMonitor()
    private let dropdown = AnswerDropdown()
    private let runner = ClaudeRunner()
    private let tracer = Tracer()

    private var state = State.idle { didSet { startCycle(); updateIcon(); refreshDropdown() } }
    private var frame = 0                    // position in the cycle when there are several answers
    private var cycleTimer: Timer?
    private var revealed = false { didSet { updateIcon() } }
    private var generation = 0               // ignores results from a question you've replaced
    private var lastImages: [QuestionImage] = []
    private var pictures: [Task<QuestionImage, Error>] = [] { didSet { updateIcon(); refreshDropdown() } }
    private static let maxPictures = 5
    private var lastTiming: String?

    private enum Explanation { case none, loading, done(String), failed(String) }
    private var explanation = Explanation.none { didSet { refreshDropdown() } }
    private var permissionTimer: Timer?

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
            case .newQuestion: self?.takePicture()
            case .toggleContext: self?.toggleContext()
            case .circle: self?.circle()
            case .cancelCircle: self?.tracer.cancel()
            case .toggleAnswer: self?.toggleAnswer()
            case .showDetails: self?.showDetails()
            case .hideDetails: self?.dropdown.orderOut(nil)
            }
        }

        // Load Vision's text model and start the Claude processes now, not on your first question.
        DispatchQueue.global(qos: .utility).async { OCR.warmUp() }
        runner.prewarm(system: Prompts.system, model: model)
        if !smokeTest { startPermissionFlow() }
    }

    func applicationWillTerminate(_ note: Notification) { runner.shutdown() }

    private func updateIcon() {
        let icon: StatusIcon
        switch state {
        case .idle: icon = .idle
        case .thinking: icon = .thinking
        case .collecting: icon = .collecting(pictures.count)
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

    /// Drops the current question and everything about it.
    private func reset(to new: State) {
        generation += 1
        tracer.cancel()
        runner.cancel()
        dropdown.orderOut(nil)
        explanation = .none
        lastImages = []
        pictures = []
        revealed = false            // every question starts hidden
        state = new
    }

    /// Command+Shift+S: a question of its own, or one more picture while collecting.
    private func takePicture() {
        guard case .collecting = state else {
            reset(to: .thinking)
            ask([capture(wholePage: false)])
            return
        }
        guard pictures.count < Self.maxPictures else { NSSound.beep(); return }
        tracer.cancel()
        add(capture(wholePage: true))
    }

    /// Command+Shift+R: draw a circle around part of the screen and it becomes a context picture. The picture is taken
    /// right away; it ends by itself when the mouse closes a loop, or with the shortcut again. Escape cancels.
    private func circle() {
        if tracer.isActive { tracer.finish(); return }
        if case .collecting = state, pictures.count >= Self.maxPictures { NSSound.beep(); return }
        guard let screen = Capture.screenUnderMouse() else { return }
        let size = screen.frame.size
        let shot = Task { @MainActor in try await Capture.screenshot(of: screen) }
        hotkeys.circling = true
        tracer.start(on: screen.frame) { [weak self] area in
            guard let self else { return }
            self.hotkeys.circling = false
            guard let area else { return }      // cancelled: whatever was there before stays
            if case .collecting = self.state {} else { self.reset(to: .collecting) }
            self.add(Task { @MainActor in
                let image = try await shot.value
                let sx = CGFloat(image.width) / size.width, sy = CGFloat(image.height) / size.height
                let pixels = area.applying(CGAffineTransform(scaleX: sx, y: sy))
                return try await Task.detached(priority: .userInitiated) { try QuestionImage.prepare(image, circled: pixels) }.value
            })
        }
        Task { @MainActor in
            do { _ = try await shot.value } catch {
                self.tracer.cancel()
                self.reset(to: .failed(error.localizedDescription))
            }
        }
    }

    private func add(_ picture: Task<QuestionImage, Error>) {
        let gen = generation
        pictures.append(picture)    // counts right away; the capture finishes in the background
        Task { @MainActor in
            do { _ = try await picture.value } catch {
                guard gen == self.generation, case .collecting = self.state else { return }
                self.reset(to: .failed(error.localizedDescription))
            }
        }
    }

    /// Command+`: start collecting, then send what was collected. With nothing collected it just stops.
    private func toggleContext() {
        tracer.cancel()
        guard case .collecting = state else { reset(to: .collecting); return }
        let taken = pictures
        reset(to: taken.isEmpty ? .idle : .thinking)
        if !taken.isEmpty { ask(taken) }
    }

    private func capture(wholePage: Bool) -> Task<QuestionImage, Error> {
        Task { @MainActor in
            let shot = try await Capture.frontWindowScreenshot()
            return try await Task.detached(priority: .userInitiated) { try QuestionImage.prepare(shot, wholePage: wholePage) }.value
        }
    }

    private func ask(_ captures: [Task<QuestionImage, Error>]) {
        let gen = generation
        let start = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(start) * 1000) }

        Task { @MainActor in
            do {
                var images: [QuestionImage] = []
                for c in captures { images.append(try await c.value) }
                guard gen == self.generation else { return }
                let ready = ms()
                self.lastImages = images
                let reply = try await self.runner.answer(jpegs: images.map(\.jpeg), model: self.model)
                guard gen == self.generation else { return }
                let total = ms()
                self.lastTiming = "Last answer: \(total) ms (screenshot and crop \(ready), Claude \(total - ready))"
                switch reply {
                case .answer(let a):
                    self.state = .answered(a)
                    // Written answers are read in the dropdown, so have the explanation on its way already.
                    if case .text = a { self.explain() }
                case .missing(let what): self.state = .failed(what + "\n\nPress ⌘ `, take a picture of it and of the question with ⇧ ⌘ S, then press ⌘ ` again.", title: "Something is missing")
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

    /// While Command+Caps Lock are held: the answer and explanation, hanging from the icon where the menu would be.
    /// The explanation keeps loading if you let go early, so it's there next time.
    private func showDetails() {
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
        case .failed(let why, let title): return [.init(title: title, body: why)]
        case .collecting:
            let n = pictures.count
            return [.init(title: "Context pictures: \(n) of \(Self.maxPictures)",
                          body: (n < Self.maxPictures ? "⇧ ⌘ S adds a picture, ⇧ ⌘ R lets you circle one.\n" : "") + (n == 0 ? "⌘ ` cancels." : "⌘ ` sends them as one question."))]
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
        if case .failed(let why, let title) = state {
            item(title + ": " + String(why.prefix { $0 != "\n" }.prefix(120)), nil, enabled: false)
            menu.addItem(.separator())
        }
        if case .collecting = state {
            let n = pictures.count
            item("Add Picture (\(n) of \(Self.maxPictures) taken)   ⇧ ⌘ S", #selector(menuNewQuestion), enabled: n < Self.maxPictures)
            item(n == 0 ? "Cancel Context Pictures   ⌘ `" : "Send as One Question   ⌘ `", #selector(menuContext))
            if n > 0 { item("Discard Pictures", #selector(discardPictures)) }
        } else {
            item("New Question   ⇧ ⌘ S", #selector(menuNewQuestion))
            item("Set Context Pictures   ⌘ `", #selector(menuContext))
        }
        item("\(revealed ? "Hide" : "Reveal") Answer   ⌘ ⇧", #selector(menuToggle), enabled: answered)
        item("Keep Explanation Open   (or hold ⌘ Caps Lock)", #selector(menuDetails), enabled: answered)
        if case .collecting = state, pictures.count >= Self.maxPictures {} else { item("Circle a Context Picture   ⇧ ⌘ R", #selector(menuCircle)) }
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
        item(lastImages.count > 1 ? "Show Last \(lastImages.count) Images Sent to Claude" : "Show Last Image Sent to Claude", #selector(showLastImages), enabled: !lastImages.isEmpty)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.takePicture() }
    }
    @objc private func menuCircle() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.circle() } }
    @objc private func menuContext() { toggleContext() }
    @objc private func discardPictures() { reset(to: .idle) }
    @objc private func menuDetails() { DispatchQueue.main.async { self.showDetails() } }
    @objc private func menuToggle() { toggleAnswer() }
    @objc private func pickModel(_ sender: NSMenuItem) { model = sender.representedObject as? String ?? ClaudeRunner.defaultModel }
    @objc private func openAX() { Permissions.requestAccessibility(); Permissions.openAccessibilitySettings() }
    @objc private func openSR() { Permissions.requestScreenRecording(); Permissions.openScreenRecordingSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func showLastImages() {
        let images = lastImages.compactMap { NSImage(data: $0.jpeg) }
        guard !images.isEmpty else { return }
        let views = images.map { img -> NSImageView in
            let fit = min(1, 700 / img.size.width, 450 / img.size.height)
            let v = NSImageView(frame: NSRect(x: 0, y: 0, width: img.size.width * fit, height: img.size.height * fit))
            v.image = img
            v.imageScaling = .scaleProportionallyUpOrDown
            return v
        }
        let alert = NSAlert()
        alert.messageText = views.count > 1 ? "Last \(views.count) images sent to Claude" : "Last image sent to Claude"
        alert.informativeText = views.count > 1 ? "Sent together as one question, first picture at the top."
            : lastImages[0].found ? "Cropped to the question." : "No question was recognized, so the whole window was sent."
        if views.count == 1 { alert.accessoryView = views[0] } else {
            // Stacked from top to bottom, scrolling.
            let width = views.map(\.frame.width).max()!, height = views.map { $0.frame.height + 10 }.reduce(0, +)
            let page = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
            var y = height
            for v in views { y -= v.frame.height + 10; v.setFrameOrigin(NSPoint(x: 0, y: y)); page.addSubview(v) }
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: min(height, 450)))
            scroll.documentView = page
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            page.scroll(NSPoint(x: 0, y: height))
            alert.accessoryView = scroll
        }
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
