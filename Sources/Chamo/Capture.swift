import AppKit
import ScreenCaptureKit

enum CaptureError: LocalizedError {
    case noPermission, noDisplay
    var errorDescription: String? {
        switch self {
        case .noPermission: return "Screen Recording permission needed (see the Chamo menu)"
        case .noDisplay: return "No screen to capture"
        }
    }
}

/// Screenshot kept in memory only (never written to disk). Crops to the front window of the
/// app you're using, so other windows, the menu bar and the Dock never reach OCR.
enum Capture {
    @MainActor private static var pending: (at: Date, task: Task<SCShareableContent, Error>)?

    private static func windowList() -> Task<SCShareableContent, Error> {
        Task.detached(priority: .userInitiated) {
            try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        }
    }

    /// Called when Command+Shift go down: gets the window list while your finger is still on its way to S.
    @MainActor static func prefetch() {
        guard CGPreflightScreenCaptureAccess() else { return }
        pending = (Date(), windowList())
    }

    @MainActor private static func content() async throws -> SCShareableContent {
        let ready = pending.flatMap { Date().timeIntervalSince($0.at) < 1 ? $0.task : nil }
        pending = nil
        do { return try await (ready ?? windowList()).value } catch { throw CaptureError.noPermission }
    }

    /// The whole screen, for circling a part of it. Only that part is kept.
    @MainActor static func screenshot(of screen: NSScreen?) async throws -> CGImage {
        try await take(displayFilter(try await content(), screen))
    }

    @MainActor static func frontWindowScreenshot() async throws -> CGImage {
        let content = try await content()
        let myPID = ProcessInfo.processInfo.processIdentifier
        let filter: SCContentFilter

        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != myPID,
           let wid = frontWindowID(pid: front.processIdentifier),
           let window = content.windows.first(where: { $0.windowID == wid }) {
            filter = SCContentFilter(desktopIndependentWindow: window)
        } else {
            filter = try displayFilter(content, screenUnderMouse())
        }
        return try await take(filter)
    }

    private static func displayFilter(_ content: SCShareableContent, _ screen: NSScreen?) throws -> SCContentFilter {
        let id = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        guard let display = content.displays.first(where: { $0.displayID == id }) ?? content.displays.first else {
            throw CaptureError.noDisplay
        }
        let mine = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        return SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
    }

    private static func take(_ filter: SCContentFilter) async throws -> CGImage {
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = max(1, Int(filter.contentRect.width * scale))
        config.height = max(1, Int(filter.contentRect.height * scale))
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Front-most normal window of an app (CGWindowList is ordered front to back).
    private static func frontWindowID(pid: pid_t) -> CGWindowID? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  (b["Width"] ?? 0) > 200, (b["Height"] ?? 0) > 150,
                  let n = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            return n
        }
        return nil
    }

    static func screenUnderMouse() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    }
}
