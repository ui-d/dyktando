import Foundation

/// The dictation archive: a local JSONL file (one JSON object per line) that is only ever appended to.
public actor HistoryStore {
    public static var defaultURL: URL {
        AppPaths.supportDirectory.appendingPathComponent("history.jsonl")
    }

    private let url: URL

    public init(url: URL = HistoryStore.defaultURL) {
        self.url = url
    }

    private static let newline = UInt8(ascii: "\n")

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public func append(_ entry: HistoryEntry) throws {
        let line = try encoder.encode(entry) + Data([Self.newline])
        let manager = FileManager.default
        if !manager.fileExists(atPath: url.path) {
            try AppPaths.ensureDirectory(url.deletingLastPathComponent())
            // Dictations can be private: readable by the owner only.
            guard manager.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
            }
        }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        // An interrupted write can leave a line without its newline; never append onto it.
        if end > 0 {
            try handle.seek(toOffset: end - 1)
            let endsWithNewline = try handle.read(upToCount: 1) == Data([Self.newline])
            try handle.seekToEnd()
            if !endsWithNewline { try handle.write(contentsOf: Data([Self.newline])) }
        }
        try handle.write(contentsOf: line)
    }

    /// Entries oldest first. Lines that cannot be decoded are skipped.
    public func entries() -> [HistoryEntry] {
        // Split on bytes, not characters, so one damaged line cannot hide the rest of the file.
        guard let contents = try? Data(contentsOf: url) else { return [] }
        return contents
            .split(separator: Self.newline, omittingEmptySubsequences: true)
            .compactMap { try? decoder.decode(HistoryEntry.self, from: Data($0)) }
    }
}
