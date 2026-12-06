import Foundation

public enum AgentAccessError: Error, LocalizedError, Equatable {
    case disabled
    case undecryptable

    public var errorDescription: String? {
        switch self {
        case .disabled:
            "Agent access to the dictation history is off. The user can turn it on in Dyktando: "
                + "Settings → AI agents → \"Let AI agents search History\"."
        case .undecryptable:
            "The dictation history exists but could not be decrypted with the key in Keychain."
        }
    }
}

/// The user's switch that lets the command-line tool and MCP server read the archive.
/// The app writes it; the tool, a separate program, reads it from the app's preferences.
public enum AgentAccess {
    public static let defaultsKey = "agentAccessEnabled"
    public static let appDomain = "work.letdawid.dyktando"
    public static let toolName = "dyktando-history"

    /// Off unless the user turned it on.
    public static func isEnabled() -> Bool {
        // Inside the app bundle the tool shares the app's own preferences domain, which cannot
        // also be opened as a named suite.
        let defaults = Bundle.main.bundleIdentifier == appDomain ? UserDefaults.standard : UserDefaults(suiteName: appDomain)
        return defaults?.bool(forKey: defaultsKey) ?? false
    }

    /// Loads the archive for a tool call, or throws when the user has not allowed it.
    public static func entries() async throws -> [HistoryEntry] {
        guard isEnabled() else { throw AgentAccessError.disabled }
        let key = try HistoryKey.existing(in: KeychainStore.historyKey)
        let entries = await HistoryStore(cipher: HistoryCipher(key: key)).entries()
        // An archive nobody can read must not look like an empty one.
        if entries.isEmpty, HistoryStore.containsSealedLines() { throw AgentAccessError.undecryptable }
        return entries
    }
}
