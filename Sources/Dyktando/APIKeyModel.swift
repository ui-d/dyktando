import DyktandoCore
import Foundation

/// Holds the Anthropic API key in memory after reading it from Keychain once, so each
/// dictation does not hit Keychain. The key is only ever entered in the Settings window.
@MainActor
final class APIKeyModel: ObservableObject {
    @Published private(set) var hasKey = false
    @Published private(set) var lastError: String?

    private let store: any SecretStore
    private(set) var key: String?

    init(store: any SecretStore = KeychainStore.apiKey) {
        self.store = store
        key = store.read()
        hasKey = key != nil
    }

    func save(_ newKey: String) {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try store.save(trimmed)
            key = trimmed
            hasKey = true
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func remove() {
        do {
            try store.delete()
            key = nil
            hasKey = false
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }
}
