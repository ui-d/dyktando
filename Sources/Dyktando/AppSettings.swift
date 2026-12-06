import Combine
import DyktandoCore
import Foundation

/// User preferences, persisted in UserDefaults. The API key is not here; it lives in Keychain.
@MainActor
final class AppSettings: ObservableObject {
    private enum Key {
        static let hotkey = "hotkeyKeyCode"
        static let language = "language"
        static let model = "model"
        static let cleanupEnabled = "cleanupEnabled"
        static let whisperHintEnabled = "whisperHintEnabled"
        static let inputDeviceUID = "inputDeviceUID"
        static let startSoundEnabled = "startSoundEnabled"
        static let historyEnabled = "historyEnabled"
        static let excludedApps = "excludedApps"
        static let dailyNoteEnabled = "dailyNoteEnabled"
        static let dailyNoteFolder = "dailyNoteFolder"
    }

    private let defaults: UserDefaults

    @Published var hotkey: ModifierKey { didSet { defaults.set(Int(hotkey.keyCode), forKey: Key.hotkey) } }
    @Published var language: DictationLanguage { didSet { defaults.set(language.rawValue, forKey: Key.language) } }
    @Published var model: String { didSet { defaults.set(model, forKey: Key.model) } }
    @Published var cleanupEnabled: Bool { didSet { defaults.set(cleanupEnabled, forKey: Key.cleanupEnabled) } }
    /// Feeds the dictionary to Whisper as a prompt. Off by default: it adds about a second.
    @Published var whisperHintEnabled: Bool { didSet { defaults.set(whisperHintEnabled, forKey: Key.whisperHintEnabled) } }
    /// Nil follows the system default input.
    @Published var inputDeviceUID: String? { didSet { defaults.set(inputDeviceUID, forKey: Key.inputDeviceUID) } }

    /// A short sound once the microphone is actually capturing.
    @Published var startSoundEnabled: Bool { didSet { defaults.set(startSoundEnabled, forKey: Key.startSoundEnabled) } }

    /// Append each dictation to history.jsonl.
    @Published var historyEnabled: Bool { didSet { defaults.set(historyEnabled, forKey: Key.historyEnabled) } }

    /// Apps whose dictations are never written to the archive.
    @Published var excludedApps: [ExcludedApp] {
        didSet { defaults.set(try? JSONEncoder().encode(excludedApps), forKey: Key.excludedApps) }
    }

    /// Also append each archived dictation to a plain Markdown note for that day. Off by default.
    @Published var dailyNoteEnabled: Bool { didSet { defaults.set(dailyNoteEnabled, forKey: Key.dailyNoteEnabled) } }
    /// Path of the folder that holds the daily notes; nil until the user picks one.
    @Published var dailyNoteFolder: String? { didSet { defaults.set(dailyNoteFolder, forKey: Key.dailyNoteFolder) } }

    /// Lets the dyktando-history tool (and AI agents through it) read the archive. Off by default.
    @Published var agentAccessEnabled: Bool { didSet { defaults.set(agentAccessEnabled, forKey: AgentAccess.defaultsKey) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedKeyCode = defaults.object(forKey: Key.hotkey) as? Int
        hotkey = storedKeyCode.flatMap { ModifierKey.key(forKeyCode: UInt16($0)) } ?? .defaultKey
        language = defaults.string(forKey: Key.language).flatMap(DictationLanguage.init(rawValue:)) ?? .auto
        let storedModel = defaults.string(forKey: Key.model)
        model = storedModel.flatMap { WhisperModel.all.contains($0) ? $0 : nil } ?? WhisperModel.primary
        cleanupEnabled = defaults.object(forKey: Key.cleanupEnabled) as? Bool ?? true
        whisperHintEnabled = defaults.object(forKey: Key.whisperHintEnabled) as? Bool ?? false
        inputDeviceUID = defaults.string(forKey: Key.inputDeviceUID)
        startSoundEnabled = defaults.object(forKey: Key.startSoundEnabled) as? Bool ?? true
        historyEnabled = defaults.object(forKey: Key.historyEnabled) as? Bool ?? true
        agentAccessEnabled = defaults.bool(forKey: AgentAccess.defaultsKey)
        dailyNoteEnabled = defaults.object(forKey: Key.dailyNoteEnabled) as? Bool ?? false
        dailyNoteFolder = defaults.string(forKey: Key.dailyNoteFolder)
        excludedApps = defaults.data(forKey: Key.excludedApps)
            .flatMap { try? JSONDecoder().decode([ExcludedApp].self, from: $0) } ?? ExcludedApp.defaults
    }
}
