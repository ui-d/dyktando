import AppKit
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var permissions: PermissionsModel
    @ObservedObject var settings: AppSettings
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Dyktando needs two permissions")
                .font(.title2.bold())

            PermissionRow(
                title: "Microphone",
                detail: "To record what you say. Audio never leaves this Mac.",
                granted: permissions.microphone == .authorized,
                buttonTitle: permissions.microphone == .notDetermined ? "Allow" : "Open Settings",
                action: permissions.requestMicrophone
            )
            PermissionRow(
                title: "Accessibility",
                detail: "To notice the dictation key and paste text into the focused app.",
                granted: permissions.accessibility,
                buttonTitle: "Open Settings",
                action: permissions.requestAccessibility
            )

            HStack {
                Text(permissions.allGranted ? "All set. Hold \(settings.hotkey.name) to dictate." : "Waiting for permissions…")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!permissions.allGranted)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(granted ? Color.green : Color.secondary)
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Granted").foregroundStyle(.secondary)
            } else {
                Button(buttonTitle, action: action)
            }
        }
    }
}

@MainActor
final class OnboardingWindowController {
    private let window: NSWindow

    init(permissions: PermissionsModel, settings: AppSettings) {
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Dyktando"
        window.isReleasedWhenClosed = false
        self.window = window
        window.contentViewController = NSHostingController(
            rootView: OnboardingView(permissions: permissions, settings: settings, onDone: { [weak window] in window?.close() })
        )
    }

    func show() {
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
