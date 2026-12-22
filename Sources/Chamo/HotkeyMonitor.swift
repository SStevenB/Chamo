import AppKit
import IOKit
import IOKit.hidsystem
import ChamoCore

/// Global event tap at the HID level (sees keys before system shortcuts consume them).
/// Needs Accessibility permission. It only blocks Command+Shift+S, Command+Shift+R,
/// Command+` and, while you draw a circle, Escape; every other event passes through unchanged.
final class HotkeyMonitor {
    var onAction: ((HotkeyAction) -> Void)?
    private let logic = HotkeyLogic()
    private let capsKey = CapsKey()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var circling: Bool { get { logic.circling } set { logic.circling = newValue } }
    var isRunning: Bool { tap != nil && capsKey.isRunning }

    @discardableResult
    func start() -> Bool {
        capsKey.onChange = { [weak self] down in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if let action = self.logic.handle(.capsKey(isDown: down), at: now).action { self.onAction?(action) }
        }
        capsKey.start()
        guard tap == nil else { return capsKey.isRunning }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                if let refcon, Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue().handle(type, event) {
                    return nil   // ours: the app in front never sees it
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon) else { return false }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return capsKey.isRunning
    }

    /// Returns true if the event should be swallowed.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        var mods: Mods = []
        if event.flags.contains(.maskCommand) { mods.insert(.cmd) }
        if event.flags.contains(.maskShift) { mods.insert(.shift) }
        if event.flags.contains(.maskControl) { mods.insert(.ctrl) }
        if event.flags.contains(.maskAlternate) { mods.insert(.alt) }

        let input: HotkeyEvent
        switch type {
        case .flagsChanged where code == CapsLock.keyCode:
            input = .capsLockChanged
            // Holding Command+Caps Lock also turned Caps Lock on; switch it back off.
            if mods == .cmd, event.flags.contains(.maskAlphaShift) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { CapsLock.turnOff() }
            }
        case .flagsChanged: input = .flagsChanged(keyCode: code, mods: mods)
        case .keyDown: input = .keyDown(keyCode: code, mods: mods, isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .keyUp: input = .keyUp(keyCode: code)
        default: input = .mouseDown
        }
        let (action, swallow) = logic.handle(input, at: ProcessInfo.processInfo.systemUptime)
        if let action {
            DispatchQueue.main.async { self.onAction?(action) }
        }
        return swallow
    }
}

enum CapsLock {
    static let keyCode = 57

    /// Opened once and kept, so each press only costs the state change itself.
    private static let connection: io_connect_t = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }
        var c: io_connect_t = 0
        return IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &c) == KERN_SUCCESS ? c : 0
    }()

    static func turnOff() {
        guard connection != 0 else { return }
        IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), false)
    }
}
