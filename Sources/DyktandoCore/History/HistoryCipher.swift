import CryptoKit
import Foundation

/// Encrypts archive lines with AES-256-GCM. A sealed line is `enc1:` followed by the base64 of
/// nonce, ciphertext and tag, so the file stays one entry per line.
public struct HistoryCipher: Sendable {
    private static let prefix = Data("enc1:".utf8)

    private let key: SymmetricKey

    public init(key: SymmetricKey) {
        self.key = key
    }

    public static func isSealed(_ line: Data) -> Bool {
        line.starts(with: prefix)
    }

    public func seal(_ plaintext: Data) throws -> Data {
        // A random nonce is always set, so `combined` is never nil for AES-GCM's default nonce size.
        guard let combined = try AES.GCM.seal(plaintext, using: key).combined else {
            throw CocoaError(.coderInvalidValue)
        }
        return Self.prefix + combined.base64EncodedData()
    }

    /// The plaintext, or nil when the line is not sealed, is damaged, or was sealed with another key.
    public func open(_ line: Data) -> Data? {
        guard Self.isSealed(line),
              let combined = Data(base64Encoded: line.dropFirst(Self.prefix.count)),
              let box = try? AES.GCM.SealedBox(combined: combined)
        else { return nil }
        return try? AES.GCM.open(box, using: key)
    }
}

public enum HistoryKeyError: Error, LocalizedError, Equatable {
    case malformed
    case missing
    case missingForExistingArchive

    public var errorDescription: String? {
        switch self {
        case .malformed:
            "The history key in Keychain is not a valid key."
        case .missing:
            "There is no history key in Keychain yet. Open Dyktando once to create it."
        case .missingForExistingArchive:
            "The history key is missing from Keychain, so the existing history cannot be read. "
                + "Restore the key, or move history.jsonl away to start a new history."
        }
    }
}

/// The archive's encryption key, kept in Keychain.
public enum HistoryKey {
    private static let byteCount = 32

    /// The key that already exists. Never creates one: only the app does that.
    public static func existing(in store: any SecretStore) throws -> SymmetricKey {
        guard let stored = try store.load() else { throw HistoryKeyError.missing }
        guard let data = Data(base64Encoded: stored), data.count == byteCount else {
            throw HistoryKeyError.malformed
        }
        return SymmetricKey(data: data)
    }

    /// Returns the stored key, creating one only when Keychain confirms none exists and no
    /// encrypted archive depends on a lost one. Any other Keychain failure is thrown: replacing
    /// the key would make the existing archive unreadable.
    public static func loadOrCreate(in store: any SecretStore, archiveIsEncrypted: Bool = false) throws -> SymmetricKey {
        if let stored = try store.load() {
            guard let data = Data(base64Encoded: stored), data.count == byteCount else {
                throw HistoryKeyError.malformed
            }
            return SymmetricKey(data: data)
        }
        guard !archiveIsEncrypted else { throw HistoryKeyError.missingForExistingArchive }
        let key = SymmetricKey(size: .bits256)
        try store.save(key.withUnsafeBytes { Data($0) }.base64EncodedString())
        return key
    }
}
