import Foundation

/// Mac keyboards ignore very short Caps Lock taps (75 ms by default). While Chamo runs that delay is off, so a quick
/// Command+Caps Lock always counts; quitting puts it back. macOS also resets it at every restart.
enum CapsLockDelay {
    private static let property = "CapsLockDelayOverride"
    private static let keyboards = "{\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}"
    private static let systemDefault = 75
    private static let savedKey = "capsLockDelayToRestore"

    static func turnOff() {
        let now = current()
        if UserDefaults.standard.object(forKey: savedKey) == nil {
            if now == 0 { return }      // someone else already turned it off: not ours to change or restore
            // Saved on disk, so it can still be put back if Chamo crashes before it quits.
            UserDefaults.standard.set(now ?? systemDefault, forKey: savedKey)
        }
        set(0)
    }

    static func restore() {
        guard let saved = UserDefaults.standard.object(forKey: savedKey) as? Int else { return }
        set(saved)
        UserDefaults.standard.removeObject(forKey: savedKey)
    }

    private static func current() -> Int? {
        // Last column of each row; "(null)" when it was never set.
        hidutil(["property", "--matching", keyboards, "--get", property])
            .split(separator: "\n").dropFirst().compactMap { $0.split(separator: " ").last.flatMap { Int($0) } }.first
    }

    private static func set(_ ms: Int) {
        _ = hidutil(["property", "--matching", keyboards, "--set", "{\"\(property)\":\(ms)}"])
    }

    private static func hidutil(_ arguments: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}
