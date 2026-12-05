import AppKit
import DyktandoCore

/// The menu bar icon (idle / recording / processing) and its menu.
@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let copyLastItem = NSMenuItem(title: "Copy Last Dictation", action: nil, keyEquivalent: "c")
    private let onCopyLast: () -> Void
    private let onShowPermissions: () -> Void

    init(onCopyLast: @escaping () -> Void, onShowPermissions: @escaping () -> Void) {
        self.onCopyLast = onCopyLast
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

        let permissions = NSMenuItem(title: "Permissions…", action: #selector(showPermissions), keyEquivalent: "")
        permissions.target = self
        menu.addItem(permissions)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Dyktando", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    func update(phase: DictationPhase) {
        let symbol: String
        let tint: NSColor?
        let text: String
        switch phase {
        case .loadingModel(let detail):
            (symbol, tint, text) = ("arrow.down.circle", nil, detail)
        case .modelFailed(let reason):
            (symbol, tint, text) = ("exclamationmark.triangle", nil, "Model failed: \(reason)")
        case .idle:
            (symbol, tint, text) = ("mic", nil, "Ready — hold \(ModifierKey.defaultKey.name) to dictate")
        case .recording:
            (symbol, tint, text) = ("mic.fill", .systemRed, "Recording…")
        case .processing:
            (symbol, tint, text) = ("ellipsis.circle", nil, "Transcribing…")
        }
        statusLine.title = text
        guard let button = item.button else { return }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        // Template images follow the menu bar colour; the recording state is tinted red instead.
        image?.isTemplate = tint == nil
        button.image = image
        button.contentTintColor = tint
    }

    func update(hasLastDictation: Bool) {
        copyLastItem.isEnabled = hasLastDictation
    }

    @objc private func copyLast() { onCopyLast() }
    @objc private func showPermissions() { onShowPermissions() }
}
