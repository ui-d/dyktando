import CryptoKit
import Foundation
import Testing
@testable import DyktandoCore

@Suite struct HistoryStoreTests {
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("dyktando-history-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("history.jsonl")

    private func entry(_ text: String, cleaned: String? = nil) -> HistoryEntry {
        HistoryEntry(
            date: Date(timeIntervalSince1970: 1_800_000_000),
            rawText: text,
            cleanedText: cleaned,
            timings: StageTimings(audioStop: 0.01, transcription: 1.2, cleanup: cleaned == nil ? nil : 0.6, paste: 0.005)
        )
    }

    @Test func appendedEntriesRoundTripInOrder() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("yyy pierwsze", cleaned: "Pierwsze."))
        try await store.append(entry("drugie"))
        let entries = await store.entries()
        #expect(entries == [entry("yyy pierwsze", cleaned: "Pierwsze."), entry("drugie")])
    }

    @Test func fileIsOneJSONObjectPerLine() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("line one\nwith a newline", cleaned: "x"))
        try await store.append(entry("two"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines.allSatisfy { $0.hasPrefix("{") && $0.hasSuffix("}") })
        #expect(lines[0].contains("\"rawText\""))
        #expect(lines[0].contains("\"timings\""))
    }

    @Test func keepsEveryEntry() async throws {
        let store = HistoryStore(url: url)
        for index in 1...250 {
            try await store.append(entry("entry \(index)"))
        }
        let entries = await store.entries()
        #expect(entries.count == 250)
        #expect(entries.last?.rawText == "entry 250")
    }

    @Test func contextRoundTrips() async throws {
        let store = HistoryStore(url: url)
        let context = DictationContext(appName: "Slack", bundleID: "com.tinyspeck.slackmacgap", windowTitle: "#general")
        let withContext = HistoryEntry(
            date: Date(timeIntervalSince1970: 1_800_000_000),
            rawText: "hello",
            cleanedText: nil,
            timings: StageTimings(audioStop: 0.01, transcription: 1.2, cleanup: nil, paste: 0.005),
            context: context
        )
        try await store.append(withContext)
        #expect(await store.entries() == [withContext])
    }

    @Test func entriesWrittenBeforeContextExistedStillLoad() async throws {
        let legacy = #"{"date":"2027-01-15T08:00:00Z","rawText":"old","timings":{"audioStop":0.01,"paste":0.005,"transcription":1.2}}"#
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (legacy + "\n").write(to: url, atomically: true, encoding: .utf8)
        let store = HistoryStore(url: url)
        try await store.append(entry("new"))
        let entries = await store.entries()
        #expect(entries.map(\.rawText) == ["old", "new"])
        #expect(entries.first?.context == nil)
    }

    @Test func appendDoesNotRewriteExistingLines() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("first"))
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("not json\n".utf8))
        try handle.close()
        try await store.append(entry("second"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines[1] == "not json")
    }

    @Test func invalidBytesLoseOnlyTheirOwnLine() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("before"))
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x7B, 0xFF, 0xFE, 0x0A]))
        try handle.close()
        try await store.append(entry("after"))
        #expect(await store.entries().map(\.rawText) == ["before", "after"])
    }

    @Test func appendAfterATornLineStartsOnANewLine() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("before"))
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"date":"2027-01-15T08:00:00Z","rawTe"#.utf8))
        try handle.close()
        try await store.append(entry("after"))
        #expect(await store.entries().map(\.rawText) == ["before", "after"])
    }

    @Test func corruptLinesAreSkipped() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("good"))
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("not json\n".utf8))
        try handle.close()
        #expect(await store.entries().map(\.rawText) == ["good"])
    }

    @Test func fileIsReadableByOwnerOnly() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("private"))
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }

    @Test func emptyStoreHasNoEntries() async {
        #expect(await HistoryStore(url: url).entries().isEmpty)
    }

    // MARK: Encryption

    private let cipher = HistoryCipher(key: SymmetricKey(size: .bits256))

    @Test func encryptedStoreRoundTripsWithoutPlaintextOnDisk() async throws {
        let store = HistoryStore(url: url, cipher: cipher)
        try await store.append(entry("sekret pierwszy", cleaned: "Sekret pierwszy."))
        try await store.append(entry("drugi"))
        #expect(await store.entries().map(\.rawText) == ["sekret pierwszy", "drugi"])
        let contents = try String(contentsOf: url, encoding: .utf8)
        #expect(!contents.contains("sekret"))
        #expect(contents.split(separator: "\n").allSatisfy { $0.hasPrefix("enc1:") })
    }

    @Test func encryptedStoreStillReadsOlderPlaintextLines() async throws {
        try await HistoryStore(url: url).append(entry("plain"))
        let store = HistoryStore(url: url, cipher: cipher)
        try await store.append(entry("sealed"))
        #expect(await store.entries().map(\.rawText) == ["plain", "sealed"])
    }

    @Test func linesSealedWithAnotherKeyAreSkipped() async throws {
        try await HistoryStore(url: url, cipher: HistoryCipher(key: SymmetricKey(size: .bits256))).append(entry("theirs"))
        let store = HistoryStore(url: url, cipher: cipher)
        try await store.append(entry("mine"))
        #expect(await store.entries().map(\.rawText) == ["mine"])
        #expect(await HistoryStore(url: url).entries().isEmpty)
    }

    @Test func sealingPlaintextLinesKeepsEntriesOrderAndPermissions() async throws {
        let plain = HistoryStore(url: url)
        try await plain.append(entry("one"))
        try await plain.append(entry("two"))
        let store = HistoryStore(url: url, cipher: cipher)
        try await store.append(entry("three"))

        #expect(try await store.sealPlaintextLines() == 2)
        #expect(try await store.sealPlaintextLines() == 0)
        #expect(await store.entries().map(\.rawText) == ["one", "two", "three"])
        let contents = try String(contentsOf: url, encoding: .utf8)
        #expect(!contents.contains("rawText"))
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }

    @Test func sealingKeepsFieldsThisVersionDoesNotKnow() async throws {
        let line = #"{"date":"2027-01-15T08:00:00Z","futureField":"keep me","rawText":"old","timings":{"audioStop":0.01,"paste":0.005,"transcription":1.2}}"#
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (line + "\n").write(to: url, atomically: true, encoding: .utf8)
        #expect(try await HistoryStore(url: url, cipher: cipher).sealPlaintextLines() == 1)
        let sealed = try #require(try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")).first)
        #expect(cipher.open(Data(sealed)) == Data(line.utf8))
    }

    @Test func knowsWhetherTheFileHoldsEncryptedLines() async throws {
        #expect(!HistoryStore.containsSealedLines(at: url))
        try await HistoryStore(url: url).append(entry("plain"))
        #expect(!HistoryStore.containsSealedLines(at: url))
        try await HistoryStore(url: url, cipher: cipher).append(entry("sealed"))
        #expect(HistoryStore.containsSealedLines(at: url))
    }

    @Test func leftoverTemporaryFilesAreRemoved() async throws {
        let store = HistoryStore(url: url, cipher: cipher)
        try await store.append(entry("one"))
        let leftover = url.deletingLastPathComponent().appendingPathComponent(".history.jsonl.ABC")
        try Data("old plaintext".utf8).write(to: leftover)
        _ = try await store.sealPlaintextLines()
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
        try Data("old plaintext".utf8).write(to: leftover)
        try await store.removeAll()
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
    }

    @Test func sealingLeavesUnreadableLinesAlone() async throws {
        try await HistoryStore(url: url).append(entry("good"))
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("not json\n".utf8))
        try handle.close()
        let store = HistoryStore(url: url, cipher: cipher)
        #expect(try await store.sealPlaintextLines() == 1)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("not json"))
    }

    @Test func sealingWithoutACipherDoesNothing() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("plain"))
        #expect(try await store.sealPlaintextLines() == 0)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("plain"))
    }

    // MARK: Deleting

    @Test func removingOneEntryKeepsTheOthers() async throws {
        let store = HistoryStore(url: url, cipher: cipher)
        for text in ["one", "two", "three"] { try await store.append(entry(text)) }
        let archived = await store.archived()
        #expect(archived.map(\.id) == [0, 1, 2])
        #expect(try await store.remove(archived[1]))
        #expect(await store.entries().map(\.rawText) == ["one", "three"])
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }

    @Test func removingAStaleEntryChangesNothing() async throws {
        let store = HistoryStore(url: url)
        for text in ["one", "two"] { try await store.append(entry(text)) }
        let stale = ArchivedEntry(id: 1, entry: entry("something else"))
        #expect(try await store.remove(stale) == false)
        #expect(try await store.remove(ArchivedEntry(id: 9, entry: entry("one"))) == false)
        #expect(await store.entries().count == 2)
    }

    @Test func removingAllDeletesTheFile() async throws {
        let store = HistoryStore(url: url)
        try await store.append(entry("one"))
        try await store.removeAll()
        #expect(await store.entries().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try await store.removeAll()
    }
}
