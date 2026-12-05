import AppKit

// Menu bar only: no Dock icon (LSUIElement in Info.plist, mirrored here for `swift run`).
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // `app.delegate` is weak; `run()` never returns, so `delegate` stays alive in this scope.
    app.run()
}
