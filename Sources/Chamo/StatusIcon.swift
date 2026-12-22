import AppKit

/// The menu bar icon in each of its states. Template images, so macOS colors them to match the menu bar.
enum StatusIcon: Equatable {
    case idle, thinking, ready, problem
    case answer(Int)
    case text       // the answer is words, shown in the dropdown
    case pause      // between rounds when several answers cycle

    var image: NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            let ctx = NSGraphicsContext.current!
            // Drawn on a 24-unit grid, 18 pt tall.
            let t = NSAffineTransform(); t.translateX(by: 1, yBy: 0); t.scale(by: 18.0 / 24.0); t.concat()
            NSColor.black.set()
            switch self {
            case .answer(let n):
                NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 21, height: 21), xRadius: 6, yRadius: 6).fill()
                Self.punch("\(n)", ctx)
            case .text:
                NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 21, height: 21), xRadius: 6, yRadius: 6).fill()
                ctx.compositingOperation = .clear
                for (y, w) in [(6.6, 12.0), (11.0, 12.0), (15.4, 7.5)] {
                    NSBezierPath(roundedRect: NSRect(x: 6, y: y, width: w, height: 2.1), xRadius: 1, yRadius: 1).fill()
                }
                ctx.compositingOperation = .sourceOver
            case .pause:
                let tile = NSBezierPath(roundedRect: NSRect(x: 2.4, y: 2.4, width: 19.2, height: 19.2), xRadius: 5.2, yRadius: 5.2)
                tile.lineWidth = 1.8
                tile.stroke()
            case .idle, .thinking, .ready, .problem:
                Self.eye(alpha: self == .thinking ? 0.45 : 1)
                if self == .ready || self == .problem {
                    // Clear a small ring so the badge stays separate from the eye.
                    ctx.compositingOperation = .clear
                    NSBezierPath(ovalIn: NSRect(x: 15.6, y: 14.6, width: 9.4, height: 9.4)).fill()
                    ctx.compositingOperation = .sourceOver
                    if self == .ready {
                        NSBezierPath(ovalIn: NSRect(x: 17.3, y: 16.3, width: 6, height: 6)).fill()
                    } else {
                        NSBezierPath(roundedRect: NSRect(x: 19.2, y: 14.8, width: 2.4, height: 5.2), xRadius: 1.2, yRadius: 1.2).fill()
                        NSBezierPath(ovalIn: NSRect(x: 19.1, y: 21, width: 2.6, height: 2.6)).fill()
                    }
                }
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = label
        return img
    }

    var label: String {
        switch self {
        case .idle: return "Chamo"
        case .thinking: return "Chamo: thinking"
        case .ready: return "Chamo: answer ready"
        case .problem: return "Chamo: no answer, open the menu for details"
        case .answer(let n): return "Chamo: option \(n)"
        case .text: return "Chamo: written answer, press Command Caps Lock to read it"
        case .pause: return "Chamo: answers repeat"
        }
    }

    private static func eye(alpha: CGFloat) {
        NSColor.black.withAlphaComponent(alpha).set()
        let ring = NSBezierPath(ovalIn: NSRect(x: 3.2, y: 3.2, width: 17.6, height: 17.6))
        ring.lineWidth = 2.1
        ring.stroke()
        NSBezierPath(ovalIn: NSRect(x: 11.1, y: 6.7, width: 7, height: 7)).fill()
    }

    private static func punch(_ s: String, _ ctx: NSGraphicsContext) {
        let a = NSAttributedString(string: s, attributes: [
            .font: NSFont.systemFont(ofSize: 17, weight: .bold), .foregroundColor: NSColor.black])
        let size = a.size()
        ctx.cgContext.setBlendMode(.destinationOut)
        a.draw(at: NSPoint(x: 12 - size.width / 2, y: 12 - size.height / 2))
        ctx.cgContext.setBlendMode(.normal)
    }
}
