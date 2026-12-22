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
    case toggleAnswer
    case showDetails
    case hideDetails
}

/// Pure state machine for the shortcuts, fed from the global event tap.
///  - Command + Shift + S  -> .newQuestion (hidden from the app in front, so it doesn't open "Save As")
///  - Command + Shift pressed and released with nothing in between -> .toggleAnswer
///    (on release, so Command+Shift+S, Command+Shift+4 and the like don't trigger it)
///  - Command + Caps Lock held -> .showDetails, then .hideDetails as soon as either is let go
public final class HotkeyLogic {
    public static let sKeyCode = 1

    /// Longest time Command+Shift may be held and still count as a tap.
    public var tapWindow = 1.0

    private var armedAt: Double?      // Command+Shift are down, nothing else happened yet
    private var spoiled = false       // something else was pressed; wait until all modifiers are up
    private var swallowingS = false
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
            guard code == Self.sKeyCode else { return (nil, false) }
            if isRepeat { return (nil, swallowingS) }
            swallowingS = mods == [.cmd, .shift]
            return swallowingS ? (.newQuestion, true) : (nil, false)

        case let .keyUp(code):
            guard code == Self.sKeyCode, swallowingS else { return (nil, false) }
            swallowingS = false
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
