import AppKit

/// Hangs from the menu bar icon like its menu does. Grows with the text up to a cap, then scrolls.
/// Never takes focus from the app you're in.
final class AnswerDropdown: NSPanel {
    struct Section {
        var title: String
        var body: String
        var large = false
    }

    private static let maxWidth: CGFloat = 360, minWidth: CGFloat = 220, maxHeight: CGFloat = 380
    private static let inset = NSSize(width: 14, height: 12)

    private let text = NSTextView()
    private let scroll = NSScrollView()
    private let background = NSVisualEffectView()

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 80),
                   styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none    // appear and disappear at once

        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        contentView = background

        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.textContainerInset = Self.inset
        text.textContainer?.lineFragmentPadding = 0
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        scroll.documentView = text
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.autoresizingMask = [.width, .height]
        background.addSubview(scroll)
    }

    override var canBecomeKey: Bool { true }   // so text can be selected and copied

    func fill(_ sections: [Section]) {
        let out = NSMutableAttributedString()
        for (i, s) in sections.enumerated() {
            let head = NSMutableParagraphStyle()
            head.paragraphSpacingBefore = i == 0 ? 0 : 12
            head.paragraphSpacing = 3
            out.append(NSAttributedString(string: s.title + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: head]))
            let body = NSMutableParagraphStyle()
            body.lineSpacing = 2
            out.append(NSAttributedString(string: s.body + (i == sections.count - 1 ? "" : "\n"), attributes: [
                .font: s.large ? Self.answerFont(s.body) : .systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor, .paragraphStyle: body]))
        }
        text.textStorage?.setAttributedString(out)

        // Narrow for a few words, full width once lines need to wrap; tall as the text, up to the cap.
        let room = Self.maxWidth - 2 * Self.inset.width
        let used = out.boundingRect(with: NSSize(width: room, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        let width = min(Self.maxWidth, max(Self.minWidth, ceil(used.width) + 2 * Self.inset.width + 2))
        let probe = NSRect(x: 0, y: 0, width: width, height: 10)
        setContentSize(probe.size)
        scroll.frame = probe
        text.frame = probe                                   // the container follows, so lines wrap to this width
        text.layoutManager!.ensureLayout(for: text.textContainer!)
        let full = ceil(text.layoutManager!.usedRect(for: text.textContainer!).height) + 2 * Self.inset.height
        let height = min(full, Self.maxHeight)
        setContentSize(NSSize(width: width, height: height))
        scroll.frame = NSRect(x: 0, y: 0, width: width, height: height)
        text.frame = NSRect(x: 0, y: 0, width: width, height: full)
        text.scroll(.zero)
    }

    /// Queries and code read better in a fixed-width font.
    private static func answerFont(_ s: String) -> NSFont {
        let code = s.range(of: "(?i)^\\s*(select|insert|update|delete|create|alter|with|db\\.)\\b|[{};]\\s*$", options: .regularExpression) != nil
        return code ? .monospacedSystemFont(ofSize: 12.5, weight: .medium) : .systemFont(ofSize: 15, weight: .medium)
    }

    func show(below button: NSStatusBarButton?) {
        guard let button, let w = button.window else { return }
        let anchor = w.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (w.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let x = min(max(anchor.minX, screen.minX + 8), screen.maxX - frame.width - 8)
        setFrameOrigin(NSPoint(x: x, y: min(anchor.minY, screen.maxY) - frame.height - 5))
        invalidateShadow()
        orderFrontRegardless()
        if frame.height >= Self.maxHeight { scroll.flashScrollers() }
    }

    func snapshot() -> Data {
        background.layoutSubtreeIfNeeded()
        let rep = background.bitmapImageRepForCachingDisplay(in: background.bounds)!
        background.cacheDisplay(in: background.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])!
    }
}
