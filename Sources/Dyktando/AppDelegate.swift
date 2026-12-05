import AppKit
import DyktandoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permissions = PermissionsModel()
    private let dictation = DictationController()
    private let hotkeys = HotkeyMonitor()
    private let pill = RecordingPill()
    private var statusItem: StatusItemController?
    private var onboarding: OnboardingWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let statusItem = StatusItemController(
            onCopyLast: { [weak self] in self?.dictation.copyLastDictation() },
            onShowPermissions: { [weak self] in self?.showOnboarding() }
        )
        self.statusItem = statusItem

        dictation.onPhaseChange = { [weak statusItem, pill] phase in
            statusItem?.update(phase: phase)
            pill.update(phase: phase)
        }
        dictation.onLevel = { [pill] level in pill.push(level: level) }
        dictation.onLastDictationChange = { [weak statusItem] text in statusItem?.update(hasLastDictation: text != nil) }
        statusItem.update(phase: dictation.phase)

        hotkeys.onEvent = { [weak self] event in self?.dictation.handle(event) }
        hotkeys.start()

        // Global key monitors only deliver events once Accessibility is granted, so re-arm then.
        permissions.onAccessibilityGranted = { [weak self] in self?.hotkeys.start() }
        permissions.startPolling()

        dictation.loadModel()

        if !permissions.allGranted {
            showOnboarding()
        }
    }

    private func showOnboarding() {
        let controller = onboarding ?? OnboardingWindowController(permissions: permissions)
        onboarding = controller
        controller.show()
    }
}
