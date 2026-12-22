import Foundation

public struct Mods: OptionSet, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let cmd = Mods(rawValue: 1)
    public static let shift = Mods(rawValue: 2)
    public static let ctrl = Mods(rawValue: 4)
    public static let alt = Mods(rawValue: 8)
}

public enum HotkeyEvent {
    case flagsChanged(keyCode: Int, mods: Mods)   // mods held after the change (Caps Lock excluded)
    case keyDown(keyCode: Int, mods: Mods, isRepeat: Bool)
    case capsKey(isDown: Bool)                    // the physical Caps Lock key
    case capsLockChanged                          // Caps Lock turned on or off
    case keyUp(keyCode: Int)
    case mouseDown
}

public enum HotkeyAction: Equatable {
    case prepare        // Command+Shift went down: a question may follow in a moment
    case newQuestion
    case toggleContext  // start collecting context pictures, or send the ones collected
    case circle         // circle a context picture with the mouse, or finish the circle
    case cancelCircle
    case toggleAnswer
    case showDetails
    case hideDetails
}

/// Pure state machine for the shortcuts, fed from the global event tap.
///  - Command + Shift + S  -> .newQuestion (hidden from the app in front, so it doesn't open "Save As")
///  - Command + `          -> .toggleContext (also hidden from the app in front)
///  - Command + Shift + R  -> .circle (hidden too, so the browser doesn't reload the page)
///  - Escape while circling -> .cancelCircle
///  - Command + Shift pressed and released with nothing in between -> .toggleAnswer
///    (on release, so Command+Shift+S, Command+Shift+4 and the like don't trigger it)
///  - Command + Caps Lock held -> .showDetails, then .hideDetails as soon as either is let go
public final class HotkeyLogic {
    public static let sKeyCode = 1
    public static let rKeyCode = 15
    public static let backtickKeyCode = 50
    public static let escapeKeyCode = 53

    /// Escape is only ours while a circle is being drawn.
    public var circling = false

    /// Longest time Command+Shift may be held and still count as a tap.
    public var tapWindow = 1.0

    private var armedAt: Double?      // Command+Shift are down, nothing else happened yet
    private var spoiled = false       // something else was pressed; wait until all modifiers are up
    private var swallowing: Int?      // our own key that is still down: its repeats and release are hidden too
    private var held: Mods = []
    private var showing = false

    public init() {}

    public func handle(_ event: HotkeyEvent, at t: Double) -> (action: HotkeyAction?, swallow: Bool) {
        switch event {
        case .mouseDown:
            spoiled = true
            return (nil, false)

        case let .keyDown(code, mods, isRepeat):
            spoiled = true
            if isRepeat { return (nil, swallowing == code) }
            let action: HotkeyAction?
            switch (code, mods) {
            case (Self.sKeyCode, [.cmd, .shift]): action = .newQuestion
            case (Self.rKeyCode, [.cmd, .shift]): action = .circle
            case (Self.backtickKeyCode, .cmd): action = .toggleContext
            case (Self.escapeKeyCode, _) where circling: action = .cancelCircle
            default: action = nil
            }
            if action != nil { swallowing = code } else if swallowing == code { swallowing = nil }
            return (action, action != nil)

        case let .keyUp(code):
            guard swallowing == code else { return (nil, false) }
            swallowing = nil
            return (nil, true)

        case .capsLockChanged:
            spoiled = true
            return (nil, false)

        case let .capsKey(isDown):
            spoiled = true
            if isDown, held == .cmd, !showing {
                showing = true
                return (.showDetails, false)
            }
            if !isDown, showing {
                showing = false
                return (.hideDetails, false)
            }
            return (nil, false)

        case let .flagsChanged(_, mods):
            held = mods
            if showing, !mods.contains(.cmd) {
                showing = false
                spoiled = !mods.isEmpty
                armedAt = nil
                return (.hideDetails, false)
            }
            if mods.isEmpty {
                defer { armedAt = nil; spoiled = false }
                if let armedAt, !spoiled, t - armedAt <= tapWindow { return (.toggleAnswer, false) }
                return (nil, false)
            }
            if !mods.isSubset(of: [.cmd, .shift]) { spoiled = true }
            if mods == [.cmd, .shift], armedAt == nil {
                armedAt = t
                return (.prepare, false)
            }
            return (nil, false)
        }
    }
}
