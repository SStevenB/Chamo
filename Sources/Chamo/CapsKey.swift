import Foundation
import IOKit.hid

/// Reports the physical Caps Lock key going down and up. The event tap can't: macOS only tells it when Caps Lock
/// turns on or off, never that the key was let go. Reads that one key and nothing else, and doesn't block it.
final class CapsKey {
    var onChange: ((_ isDown: Bool) -> Void)?
    private var manager: IOHIDManager?

    var isRunning: Bool { manager != nil }
    static var isAllowed: Bool { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }

    @discardableResult
    func start() -> Bool {
        if manager != nil { return true }
        guard Self.isAllowed else { return false }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(m, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                                          kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard] as CFDictionary)
        IOHIDManagerSetInputValueMatching(m, [kIOHIDElementUsagePageKey: kHIDPage_KeyboardOrKeypad,
                                              kIOHIDElementUsageKey: kHIDUsage_KeyboardCapsLock] as CFDictionary)
        IOHIDManagerRegisterInputValueCallback(m, { context, _, _, value in
            guard let context else { return }
            Unmanaged<CapsKey>.fromOpaque(context).takeUnretainedValue().onChange?(IOHIDValueGetIntegerValue(value) != 0)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        guard IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            return false
        }
        manager = m
        return true
    }
}
