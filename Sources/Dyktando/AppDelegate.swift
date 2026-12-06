import AppKit
import Combine
import DyktandoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permissions = PermissionsModel()
    private let settings = AppSettings()
    private let apiKey = APIKeyModel()
    private let loginItem = LoginItem()
    private let historyAccess = HistoryAccess.open()
    private lazy var dictation = DictationController(settings: settings, apiKey: apiKey, history: historyAccess.store)
    private var settingsWindow: SettingsWindowController?
    private var historyWindow: HistoryWindowController?
    private var subscriptions = Set<AnyCancellable>()
    private let hotkeys = HotkeyMonitor()
    private let pill = RecordingPill()
    private var statusItem: StatusItemController?
    private var onboarding: OnboardingWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainMenu.install()
        let statusItem = StatusItemController(
            hotkeyName: settings.hotkey.name,
            onCopyLast: { [weak self] in self?.dictation.copyLastDictation() },
            onShowHistory: { [weak self] in self?.showHistory() },
            onOffTheRecordChange: { [weak self] isOn in self?.dictation.offTheRecord = isOn },
            onShowSettings: { [weak self] in self?.showSettings() },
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

        hotkeys.key = settings.hotkey
        hotkeys.onEvent = { [weak self] event in self?.dictation.handle(event) }
        hotkeys.start()

        settings.$hotkey.dropFirst().sink { [weak self, weak statusItem] key in
            self?.hotkeys.key = key
            self?.hotkeys.start()
            statusItem?.update(hotkeyName: key.name)
        }.store(in: &subscriptions)
        settings.$inputDeviceUID.dropFirst().removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in
            self?.dictation.prepareMicrophone()
        }.store(in: &subscriptions)
        // `$model` fires before the property is set, so reload on the next main-loop turn.
        settings.$model.dropFirst().removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in
            self?.dictation.loadModel()
        }.store(in: &subscriptions)

        // Global key monitors only deliver events once Accessibility is granted, so re-arm then.
        permissions.onAccessibilityGranted = { [weak self] in self?.hotkeys.start() }
        permissions.startPolling()

        dictation.loadModel()
        historyAccess.sealOlderEntries()
        if historyAccess.store == nil, settings.historyEnabled {
            showHistoryUnavailable()
        }

        if !permissions.allGranted {
            showOnboarding()
        }
    }

    private func showSettings() {
        let controller = settingsWindow ?? SettingsWindowController(settings: settings, apiKey: apiKey, loginItem: loginItem)
        settingsWindow = controller
        controller.show()
    }

    private func showHistory() {
        guard let store = historyAccess.store else {
            showHistoryUnavailable()
            return
        }
        let controller = historyWindow ?? HistoryWindowController(store: store)
        historyWindow = controller
        controller.show()
    }

    private func showHistoryUnavailable() {
        let alert = NSAlert()
        alert.messageText = "History is unavailable"
        alert.informativeText = "Dictation works, but nothing is being saved to History. " + (historyAccess.error ?? "")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showOnboarding() {
        let controller = onboarding ?? OnboardingWindowController(permissions: permissions, settings: settings)
        onboarding = controller
        controller.show()
    }
}
