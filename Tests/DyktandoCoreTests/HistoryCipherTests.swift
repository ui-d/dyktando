import CryptoKit
import Foundation
import Testing
@testable import DyktandoCore

@Suite struct HistoryCipherTests {
    private let cipher = HistoryCipher(key: SymmetricKey(size: .bits256))
    private let plaintext = Data(#"{"rawText":"tajne hasło do banku"}"#.utf8)

    @Test func sealedLineOpensToTheSamePlaintext() throws {
        let line = try cipher.seal(plaintext)
        #expect(cipher.open(line) == plaintext)
    }

    @Test func sealedLineIsOneLineOfTextWithoutThePlaintext() throws {
        let line = try cipher.seal(plaintext)
        let text = try #require(String(data: line, encoding: .utf8))
        #expect(text.hasPrefix("enc1:"))
        #expect(!text.contains("\n"))
        #expect(!text.contains("tajne"))
        #expect(HistoryCipher.isSealed(line))
    }

    @Test func sealingTwiceGivesDifferentLines() throws {
        #expect(try cipher.seal(plaintext) != cipher.seal(plaintext))
    }

    @Test func anotherKeyCannotOpenTheLine() throws {
        let line = try cipher.seal(plaintext)
        #expect(HistoryCipher(key: SymmetricKey(size: .bits256)).open(line) == nil)
    }

    @Test func plaintextAndDamagedLinesDoNotOpen() throws {
        #expect(!HistoryCipher.isSealed(plaintext))
        #expect(cipher.open(plaintext) == nil)
        #expect(cipher.open(Data("enc1:not base64!".utf8)) == nil)
        #expect(cipher.open(Data("enc1:AAAA".utf8)) == nil)
    }
}

private final class MemorySecretStore: SecretStore, @unchecked Sendable {
    var secret: String?
    var loadError: Error?
    private(set) var saveCount = 0

    init(secret: String? = nil) { self.secret = secret }

    func read() -> String? { secret }
    func load() throws -> String? {
        if let loadError { throw loadError }
        return secret
    }
    func save(_ secret: String) throws {
        self.secret = secret
        saveCount += 1
    }
    func delete() throws { secret = nil }
}

@Suite struct HistoryKeyTests {
    @Test func createsAndSavesAKeyWhenNoneExists() throws {
        let store = MemorySecretStore()
        let key = try HistoryKey.loadOrCreate(in: store)
        #expect(key.bitCount == 256)
        #expect(store.saveCount == 1)
        #expect(store.secret != nil)
    }

    @Test func reusesTheStoredKey() throws {
        let store = MemorySecretStore()
        let first = try HistoryKey.loadOrCreate(in: store)
        let second = try HistoryKey.loadOrCreate(in: store)
        #expect(first == second)
        #expect(store.saveCount == 1)
    }

    @Test func refusesToCreateAKeyWhenAnEncryptedArchiveExists() {
        let store = MemorySecretStore()
        #expect(throws: HistoryKeyError.missingForExistingArchive) {
            try HistoryKey.loadOrCreate(in: store, archiveIsEncrypted: true)
        }
        #expect(store.saveCount == 0)
    }

    @Test func readingAnExistingKeyNeverCreatesOne() throws {
        let empty = MemorySecretStore()
        #expect(throws: HistoryKeyError.missing) { try HistoryKey.existing(in: empty) }
        #expect(empty.saveCount == 0)
        let store = MemorySecretStore()
        let created = try HistoryKey.loadOrCreate(in: store)
        #expect(try HistoryKey.existing(in: store) == created)
    }

    @Test func refusesToReplaceAMalformedKey() {
        let store = MemorySecretStore(secret: "not a key")
        #expect(throws: HistoryKeyError.malformed) { try HistoryKey.loadOrCreate(in: store) }
        #expect(store.secret == "not a key")
        #expect(store.saveCount == 0)
    }

    @Test func aKeychainFailureNeverCreatesANewKey() {
        let store = MemorySecretStore(secret: nil)
        store.loadError = KeychainError(status: -25308)
        #expect(throws: KeychainError.self) { try HistoryKey.loadOrCreate(in: store) }
        #expect(store.saveCount == 0)
    }
}
