import AppKit
import DyktandoCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var apiKey: APIKeyModel
    @ObservedObject var loginItem: LoginItem
    @State private var keyDraft = ""
    @State private var microphones: [AudioInputDevice] = []

    var body: some View {
        Form {
            Section("Dictation") {
                Picker("Dictation key", selection: $settings.hotkey) {
                    ForEach(ModifierKey.all) { key in Text(key.name).tag(key) }
                }
                Picker("Language", selection: $settings.language) {
                    Text("Auto-detect").tag(DictationLanguage.auto)
                    Text("Polish").tag(DictationLanguage.pl)
                    Text("English").tag(DictationLanguage.en)
                }
                Picker("Microphone", selection: $settings.inputDeviceUID) {
                    Text("System default").tag(String?.none)
                    ForEach(microphones) { device in Text(device.name).tag(String?.some(device.uid)) }
                    if let uid = settings.inputDeviceUID, !microphones.contains(where: { $0.uid == uid }) {
                        Text("Not connected (using system default)").tag(String?.some(uid))
                    }
                }
                Toggle("Play a sound when recording starts", isOn: $settings.startSoundEnabled)
            }

            Section("Speech model") {
                Picker("Model", selection: $settings.model) {
                    Text("Large v3 turbo, 626 MB (faster)").tag(WhisperModel.compact)
                    Text("Large v3 turbo, full size").tag(WhisperModel.turbo)
                }
                Toggle("Give Whisper the dictionary as a hint (about 1 s slower)", isOn: $settings.whisperHintEnabled)
            }

            Section("Cleanup") {
                Toggle("Clean up text with Claude Haiku", isOn: $settings.cleanupEnabled)
                LabeledContent("Anthropic API key") {
                    if apiKey.hasKey {
                        HStack {
                            Text("Saved in Keychain").foregroundStyle(.secondary)
                            Button("Remove", action: apiKey.remove)
                        }
                    } else {
                        HStack {
                            SecureField("sk-ant-…", text: $keyDraft)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 220)
                                .onSubmit(saveKey)
                            Button("Save", action: saveKey)
                                .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
                if let error = apiKey.lastError {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
                if settings.cleanupEnabled && !apiKey.hasKey {
                    Text("Without a key, the raw transcript is pasted.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Word lists") {
                HStack {
                    Button("Open Dictionary") { open(.dictionary) }
                    Button("Open Hallucination Blocklist") { open(.blocklist) }
                }
                Text("One entry per line. Changes apply to the next dictation.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("History") {
                Toggle("Keep a history of dictations", isOn: $settings.historyEnabled)
                Text("Each dictation is saved with the app and window title it went to. Stored only on this Mac, encrypted with a key in your Keychain.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                LabeledContent("Never save dictations in") {
                    VStack(alignment: .trailing, spacing: 6) {
                        ForEach(settings.excludedApps) { app in
                            HStack {
                                Text(app.name)
                                Button("Remove") {
                                    settings.excludedApps = ExcludedApp.removing(app, from: settings.excludedApps)
                                }
                                .controlSize(.small)
                            }
                        }
                        Button("Add App…", action: addExcludedApp)
                    }
                }
                Toggle("Also add each dictation to a daily note", isOn: $settings.dailyNoteEnabled)
                    .disabled(settings.dailyNoteFolder == nil)
                LabeledContent("Daily notes folder") {
                    HStack {
                        Text(dailyNoteFolderName).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        Button("Choose…", action: chooseDailyNoteFolder)
                    }
                }
                Text("Writes a Markdown file per day (2026-12-06.md), for example into an Obsidian vault. These notes are plain text, not encrypted. Excluded apps and Off the Record apply.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("AI agents") {
                Toggle("Let AI agents search History", isOn: $settings.agentAccessEnabled)
                Text("Allows the \(AgentAccess.toolName) tool inside Dyktando to read your history when an agent you connected asks. It can only read. What an agent reads is sent to that agent's provider. Every search is logged.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Copy Command for Claude Code") {
                        _ = SystemPasteboard().write(string: "claude mcp add dyktando -- \"\(agentToolPath)\" mcp")
                    }
                    Button("Open Access Log") { NSWorkspace.shared.open(AgentAccessLog.defaultURL) }
                        .disabled(!FileManager.default.fileExists(atPath: AgentAccessLog.defaultURL.path))
                }
            }

            Section("General") {
                Toggle("Launch at login", isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.setEnabled))
                if let error = loginItem.lastError {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { microphones = AudioInputDevices.all() }
    }

    private func saveKey() {
        apiKey.save(keyDraft)
        keyDraft = ""
    }

    /// The tool ships next to the app's own executable.
    private var agentToolPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/\(AgentAccess.toolName)").path
    }

    private var dailyNoteFolderName: String {
        settings.dailyNoteFolder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "Not chosen"
    }

    private func chooseDailyNoteFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.dailyNoteFolder = url.path
    }

    private func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.prompt = "Exclude"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else {
            let alert = NSAlert()
            alert.messageText = "This app has no bundle identifier, so it cannot be excluded."
            alert.runModal()
            return
        }
        let name = url.deletingPathExtension().lastPathComponent
        settings.excludedApps = ExcludedApp.adding(ExcludedApp(bundleID: bundleID, name: name), to: settings.excludedApps)
    }

    private func open(_ file: TermListFile) {
        do {
            try file.createIfMissing()
            NSWorkspace.shared.open(file.url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

@MainActor
final class SettingsWindowController {
    private let window: NSWindow

    init(settings: AppSettings, apiKey: APIKeyModel, loginItem: LoginItem) {
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Dyktando Settings"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(settings: settings, apiKey: apiKey, loginItem: loginItem))
        self.window = window
    }

    func show() {
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
