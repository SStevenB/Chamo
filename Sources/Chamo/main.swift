import AppKit

let app = NSApplication.shared

// Debug: render the menu bar icon states to a PNG without showing anything.
if let i = CommandLine.arguments.firstIndex(of: "--render-icons"), i + 1 < CommandLine.arguments.count {
    let states: [StatusIcon] = [.idle, .thinking, .ready, .problem] + (1...5).map { .answer($0) } + [.pause, .text] + (0...5).map { .collecting($0) }
    let scale: CGFloat = 6
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: states.count * 150, pixelsHigh: 200, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.85, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: states.count * 150, height: 200).fill()
    for (n, s) in states.enumerated() {
        s.image.draw(in: NSRect(x: CGFloat(n) * 150 + 15, y: 70, width: 20 * scale, height: 18 * scale))
        s.image.draw(in: NSRect(x: CGFloat(n) * 150 + 55, y: 15, width: 40, height: 36))
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    exit(0)
}

// Debug: render the dropdown to PNGs without showing it.
if let i = CommandLine.arguments.firstIndex(of: "--render-dropdown"), i + 1 < CommandLine.arguments.count {
    let long = "The EXISTS query returns each employee at most once, however many matching rows Family has. The join returns one row per match, so Maria Rodriguez, who has two daughters, appears twice. "
    let samples: [(String, [AnswerDropdown.Section])] = [
        ("short", [.init(title: "Answer", body: "HAVING", large: true), .init(title: "Explanation", body: "Explaining…")]),
        ("code", [.init(title: "Answer", body: "SELECT name\nFROM emp\nWHERE salary > 5000;", large: true), .init(title: "Explanation", body: long)]),
        ("choice", [.init(title: "Explanation", body: long)]),
        ("long", [.init(title: "Answer", body: long, large: true), .init(title: "Explanation", body: String(repeating: long + "\n\n", count: 6))]),
    ]
    let warm = AnswerDropdown()
    warm.fill(samples[3].1)
    let t0 = Date()
    for _ in 0..<50 { warm.fill(samples[3].1) }
    print(String(format: "filling the longest dropdown: %.1f ms", Date().timeIntervalSince(t0) * 20))
    for (name, sections) in samples {
        let d = AnswerDropdown()
        d.fill(sections)
        try! d.snapshot().write(to: URL(fileURLWithPath: "\(CommandLine.arguments[i + 1])/dropdown-\(name).png"))
    }
    exit(0)
}

// Debug: follow a made-up mouse path and render the faint box over a light and a dark page, without showing anything.
if let i = CommandLine.arguments.firstIndex(of: "--render-trace"), i + 1 < CommandLine.arguments.count {
    let t = Tracer(), begin = Date()
    let screen = NSRect(x: 0, y: 0, width: 900, height: 500)
    t.mouse = {
        let s = Date().timeIntervalSince(begin)
        if s < 0.2 { return NSPoint(x: 100 + s * 500, y: 60 + s * 900) }     // on the way to the start
        let a = .pi - (s - 0.2) * 9
        return NSPoint(x: 450 + 250 * cos(a) + 6 * sin(a * 7), y: 240 + 120 * sin(a) + 5 * cos(a * 5))
    }
    var area: CGRect?
    t.showsBox = false
    t.start(on: screen) { area = $0 }
    while t.isActive { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    print("took \(area.map { "\($0.integral)" } ?? "nothing") after \(String(format: "%.2f", Date().timeIntervalSince(begin))) s")
    let box = FaintBox(frame: NSRect(origin: .zero, size: area?.size ?? NSSize(width: 10, height: 10)))
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1240, pixelsHigh: 360, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    for (n, back, ink) in [(0, NSColor.white, NSColor.black), (1, NSColor(white: 0.12, alpha: 1), NSColor.white)] {
        let x = CGFloat(n) * 620
        back.setFill()
        NSRect(x: x, y: 0, width: 620, height: 360).fill()
        ("Which one of the following is true about locks?" as NSString).draw(at: NSPoint(x: x + 90, y: 200), withAttributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: ink])
        ctx.cgContext.saveGState()
        ctx.cgContext.translateBy(x: x + 42, y: 48)
        box.draw(box.bounds)
        ctx.cgContext.restoreGState()
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    exit(0)
}

// Debug: write which permissions this build has, without asking for any. Launch it with `open` so macOS checks Chamo
// itself:  open -n build/Chamo.app --args --permissions <file>
if let i = CommandLine.arguments.firstIndex(of: "--permissions"), i + 1 < CommandLine.arguments.count {
    let caps = CapsKey()
    let report = "accessibility \(Permissions.accessibility)\nscreen recording \(Permissions.screenRecording)\ncaps key allowed \(CapsKey.isAllowed), opened \(caps.start())\n"
    try? report.write(toFile: CommandLine.arguments[i + 1], atomically: true, encoding: .utf8)
    exit(0)
}

let delegate = AppDelegate()
delegate.smokeTest = CommandLine.arguments.contains("--smoke-test")
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
