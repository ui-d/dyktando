import DyktandoCore
import Foundation

/// Opens the encrypted archive. Without the Keychain key there is no store at all, so the app
/// never falls back to writing dictations in plaintext.
struct HistoryAccess {
    let store: HistoryStore?
    /// Why the archive could not be opened.
    let error: String?

    static func open() -> HistoryAccess {
        do {
            let key = try HistoryKey.loadOrCreate(
                in: KeychainStore.historyKey,
                archiveIsEncrypted: HistoryStore.containsSealedLines()
            )
            return HistoryAccess(store: HistoryStore(cipher: HistoryCipher(key: key)), error: nil)
        } catch {
            Log.pipeline.error("History is off: \(error.localizedDescription, privacy: .public)")
            return HistoryAccess(store: nil, error: error.localizedDescription)
        }
    }

    /// Encrypts entries written by versions that stored plaintext.
    func sealOlderEntries() {
        guard let store else { return }
        Task {
            do {
                let count = try await store.sealPlaintextLines()
                if count > 0 { Log.pipeline.notice("Encrypted \(count) older history entries") }
            } catch {
                Log.pipeline.error("Could not encrypt older history entries: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
