import AppKit
import ApplicationServices
import DyktandoCore

/// Reads which app and window have focus, so each dictation can be archived with where it went.
enum FocusContext {
    /// How long to wait for an app to answer an Accessibility query before giving up on the title.
    private static let messagingTimeout: Float = 0.2

    /// Window titles can be long (whole email subjects or paths); keep the archive lines bounded.
    private static let maxTitleLength = 300

    /// The frontmost app and the title of its focused window. Usually takes a few milliseconds,
    /// but can block for up to twice `messagingTimeout` when the app is unresponsive, so call it
    /// after the paste, never before.
    @MainActor
    static func capture() -> DictationContext? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return DictationContext(
            appName: app.localizedName,
            bundleID: app.bundleIdentifier,
            windowTitle: windowTitle(of: app.processIdentifier)
        )
    }

    private static func windowTitle(of processID: pid_t) -> String? {
        let application = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID()
        else { return nil }
        var title: CFTypeRef?
        // Checked above: the value is an AXUIElement.
        let element = window as! AXUIElement // swiftlint:disable:this force_cast
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title) == .success,
              let text = (title as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return nil }
        return String(text.prefix(maxTitleLength))
    }
}
