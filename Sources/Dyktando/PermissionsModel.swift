import AppKit
import ApplicationServices
import AVFoundation

/// Tracks the two permissions the app needs and opens the matching System Settings panes.
@MainActor
final class PermissionsModel: ObservableObject {
    @Published private(set) var microphone: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @Published private(set) var accessibility: Bool = AXIsProcessTrusted()

    var onAccessibilityGranted: (() -> Void)?
    private var timer: Timer?

    var allGranted: Bool { microphone == .authorized && accessibility }

    /// Permissions change outside the app, so poll while it runs.
    func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let newMicrophone = AVCaptureDevice.authorizationStatus(for: .audio)
        if newMicrophone != microphone { microphone = newMicrophone }

        let trusted = AXIsProcessTrusted()
        if trusted != accessibility {
            accessibility = trusted
            if trusted { onAccessibilityGranted?() }
        }
    }

    func requestMicrophone() {
        if microphone == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        } else {
            open(pane: "Privacy_Microphone")
        }
    }

    func requestAccessibility() {
        // Adds Dyktando to the Accessibility list and shows the system prompt.
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        open(pane: "Privacy_Accessibility")
    }

    private func open(pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
