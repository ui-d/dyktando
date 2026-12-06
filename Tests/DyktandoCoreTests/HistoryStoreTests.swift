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
}
