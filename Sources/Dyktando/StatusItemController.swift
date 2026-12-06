import AppKit

/// The menu bar icon (idle / recording / processing) and its menu.
@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let copyLastItem = NSMenuItem(title: "Copy Last Dictation", action: nil, keyEquivalent: "c")
    private let onCopyLast: () -> Void
    private let onShowHistory: () -> Void
    private let onOffTheRecordChange: (Bool) -> Void
    private let offTheRecordItem = NSMenuItem(title: "Off the Record", action: nil, keyEquivalent: "")
    private var offTheRecord = false
    private let onShowSettings: () -> Void
    private let onShowPermissions: () -> Void
    private var hotkeyName: String
    private var phase: DictationPhase = .idle

    init(
        hotkeyName: String,
        onCopyLast: @escaping () -> Void,
        onShowHistory: @escaping () -> Void,
        onOffTheRecordChange: @escaping (Bool) -> Void,
        onShowSettings: @escaping () -> Void,
        onShowPermissions: @escaping () -> Void
    ) {
        self.hotkeyName = hotkeyName
        self.onCopyLast = onCopyLast
        self.onShowHistory = onShowHistory
        self.onOffTheRecordChange = onOffTheRecordChange
        self.onShowSettings = onShowSettings
        self.onShowPermissions = onShowPermissions
        super.init()
        item.menu = makeMenu()
        update(hasLastDictation: false)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        copyLastItem.target = self
        copyLastItem.action = #selector(copyLast)
        menu.addItem(copyLastItem)

        let history = NSMenuItem(title: "History…", action: #selector(showHistory), keyEquivalent: "y")
        history.target = self
        menu.addItem(history)

        offTheRecordItem.target = self
        offTheRecordItem.action = #selector(toggleOffTheRecord)
        offTheRecordItem.toolTip = "Dictate without saving to History. Turns off when Dyktando restarts."
        menu.addItem(offTheRecordItem)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let permissions = NSMenuItem(title: "Permissions…", action: #selector(showPermissions), keyEquivalent: "")
        permissions.target = self
        menu.addItem(permissions)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Dyktando", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    func update(hotkeyName: String) {
        self.hotkeyName = hotkeyName
        update(phase: phase)
    }

    func update(phase: DictationPhase) {
        self.phase = phase
        let style: StatusIcon.Style?
        let text: String
        switch phase {
        case .loadingModel(let detail):
            (style, text) = (.busy, detail)
        case .modelFailed(let reason):
            (style, text) = (nil, "Model failed: \(reason)")
        case .idle:
            let suffix = offTheRecord ? " (off the record)" : ""
            (style, text) = (.idle, "Ready — hold \(hotkeyName) to dictate\(suffix)")
        case .recording:
            (style, text) = (.recording, "Recording…")
        case .processing:
            (style, text) = (.busy, "Transcribing…")
        }
        statusLine.title = text
        guard let button = item.button else { return }
        if let style {
            button.image = StatusIcon.image(style, description: text)
        } else {
            let warning = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: text)
            warning?.isTemplate = true
            button.image = warning
        }
    }

    func update(hasLastDictation: Bool) {
        copyLastItem.isEnabled = hasLastDictation
    }

    @objc private func copyLast() { onCopyLast() }
    @objc private func toggleOffTheRecord() {
        offTheRecord.toggle()
        offTheRecordItem.state = offTheRecord ? .on : .off
        onOffTheRecordChange(offTheRecord)
        update(phase: phase)
    }

    @objc private func showHistory() { onShowHistory() }
    @objc private func showSettings() { onShowSettings() }
    @objc private func showPermissions() { onShowPermissions() }
}
