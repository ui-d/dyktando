import Foundation

/// One dictation as stored in history.jsonl.
public struct HistoryEntry: Equatable, Codable, Sendable {
    public let date: Date
    public let rawText: String
    /// Nil when cleanup was off or fell back to the raw transcript.
    public let cleanedText: String?
    public let timings: StageTimings

    public init(date: Date, rawText: String, cleanedText: String?, timings: StageTimings) {
        self.date = date
        self.rawText = rawText
        self.cleanedText = cleanedText
        self.timings = timings
    }
}

/// Appends dictations to a local JSONL file (one JSON object per line), keeping the newest `limit`.
public actor HistoryStore {
    public static let defaultLimit = 200

    public static var defaultURL: URL {
        AppPaths.supportDirectory.appendingPathComponent("history.jsonl")
    }

    private let url: URL
    private let limit: Int

    public init(url: URL = HistoryStore.defaultURL, limit: Int = HistoryStore.defaultLimit) {
        self.url = url
        self.limit = limit
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func append(_ entry: HistoryEntry) throws {
        let line = String(decoding: try Self.encoder.encode(entry), as: UTF8.self)
        let kept = (existingLines() + [line]).suffix(limit)
        try AppPaths.ensureDirectory(url.deletingLastPathComponent())
        try (kept.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        // Dictations can be private: readable by the owner only.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Entries oldest first. Lines that cannot be decoded are skipped.
    public func entries() -> [HistoryEntry] {
        existingLines().compactMap { try? Self.decoder.decode(HistoryEntry.self, from: Data($0.utf8)) }
    }

    private func existingLines() -> [String] {
        guard let contents = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return contents.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }
}
