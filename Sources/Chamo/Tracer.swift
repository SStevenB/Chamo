import AppKit
import ChamoCore

/// Follows the mouse, showing nothing, until its path closes a loop. Then a faint gray box marks what was taken for a
/// moment. Only watches while it is active, never clicks or moves anything, and lets every click through.
final class Tracer {
    /// Called once per trace: the circled area in points from the screen's top left, or nil if it was cancelled.
    private var onDone: ((CGRect?) -> Void)?
    private var timer: Timer?
    private var lasso = Lasso()
    private var screen = NSRect.zero
    private var started = Date()
    static let boxTime: TimeInterval = 0.1
    static let timeout: TimeInterval = 20

    var mouse: () -> NSPoint = { NSEvent.mouseLocation }    // replaced in tests
    var showsBox = true
    var isActive: Bool { onDone != nil }

    func start(on frame: NSRect, onDone: @escaping (CGRect?) -> Void) {
        cancel()
        self.onDone = onDone
        screen = frame
        lasso = Lasso()
        started = Date()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.tick() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    /// The shortcut again: use what has been drawn so far.
    func finish() { end(lasso.bounds) }
    func cancel() { end(nil) }

    private func tick() {
        let m = mouse()
        let p = CGPoint(x: min(max(m.x - screen.minX, 0), screen.width), y: min(max(screen.maxY - m.y, 0), screen.height))
        let loop = lasso.add(p)
        if let loop { end(loop) } else if Date().timeIntervalSince(started) > Self.timeout { cancel() }
    }

    private func end(_ area: CGRect?) {
        guard let done = onDone else { return }
        onDone = nil
        timer?.invalidate()
        timer = nil
        // A little room around the line, so text it brushes against stays whole.
        let area = area.map { $0.insetBy(dx: -10, dy: -10).intersection(CGRect(origin: .zero, size: screen.size)) }
        if let area, showsBox { Self.flash(area, on: screen) }
        done(area)
    }

    private static func flash(_ area: CGRect, on screen: NSRect) {
        let frame = NSRect(x: screen.minX + area.minX, y: screen.maxY - area.maxY, width: area.width, height: area.height)
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .statusBar
        p.animationBehavior = .none
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.contentView = FaintBox(frame: NSRect(origin: .zero, size: frame.size))
        p.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + boxTime) { p.orderOut(nil) }
    }
}

/// Mid gray, so it is equally faint on light and dark pages. Easy to miss unless you look for it.
final class FaintBox: NSView {
    override func draw(_ dirty: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        NSColor(white: 0.5, alpha: 0.018).setFill()
        box.fill()
        NSColor(white: 0.5, alpha: 0.055).setStroke()
        box.lineWidth = 1
        box.stroke()
    }
}
