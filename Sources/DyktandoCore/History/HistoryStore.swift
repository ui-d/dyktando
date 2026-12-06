import Foundation

/// An archive entry with its position in the file, which identifies it until the file is rewritten.
public struct ArchivedEntry: Identifiable, Equatable, Sendable {
    public let id: Int
    public let entry: HistoryEntry

    public init(id: Int, entry: HistoryEntry) {
        self.id = id
        self.entry = entry
    }
}

/// The dictation archive: a local file with one entry per line. New entries are appended; the
/// file is rewritten only to delete an entry or to encrypt older plaintext lines.
/// With a cipher, every line written is encrypted; plaintext lines from older versions still load.
public actor HistoryStore {
    public static var defaultURL: URL {
        AppPaths.supportDirectory.appendingPathComponent("history.jsonl")
    }

    private static let newline = UInt8(ascii: "\n")
    /// Dictations can be private: readable by the owner only.
    private static let ownerOnly: [FileAttributeKey: Any] = [.posixPermissions: 0o600]

    private let url: URL
    private let cipher: HistoryCipher?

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

    public init(url: URL = HistoryStore.defaultURL, cipher: HistoryCipher? = nil) {
        self.url = url
        self.cipher = cipher
    }

    // MARK: Writing

    public func append(_ entry: HistoryEntry) throws {
        let line = try encodedLine(entry) + Data([Self.newline])
        let manager = FileManager.default
        if !manager.fileExists(atPath: url.path) {
            try AppPaths.ensureDirectory(url.deletingLastPathComponent())
            guard manager.createFile(atPath: url.path, contents: nil, attributes: Self.ownerOnly) else {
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

    /// Deletes one entry. Returns false, changing nothing, when the file no longer holds that
    /// entry at that position (for example after another deletion).
    public func remove(_ archived: ArchivedEntry) throws -> Bool {
        let lines = lines()
        guard lines.indices.contains(archived.id), decode(lines[archived.id]) == archived.entry else {
            return false
        }
        try rewrite(lines.enumerated().filter { $0.offset != archived.id }.map(\.element))
        return true
    }

    public func removeAll() throws {
        removeLeftoverTemporaryFiles()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    /// True when the file at `url` has at least one encrypted line, which only its key can read.
    public static func containsSealedLines(at url: URL = HistoryStore.defaultURL) -> Bool {
        guard let contents = try? Data(contentsOf: url) else { return false }
        return contents.split(separator: newline, omittingEmptySubsequences: true).contains { HistoryCipher.isSealed(Data($0)) }
    }

    /// Encrypts plaintext lines left by versions that did not encrypt. Lines that cannot be read
    /// are kept as they are. Returns how many lines were encrypted.
    public func sealPlaintextLines() throws -> Int {
        removeLeftoverTemporaryFiles()
        guard let cipher else { return 0 }
        var sealedCount = 0
        let updated = try lines().map { line -> Data in
            guard !HistoryCipher.isSealed(line), decode(line) != nil else { return line }
            sealedCount += 1
            // Seal the line's own bytes, so nothing in it is lost by decoding and encoding again.
            return try cipher.seal(line)
        }
        if sealedCount > 0 { try rewrite(updated) }
        return sealedCount
    }

    // MARK: Reading

    /// Entries oldest first. Lines that cannot be decoded are skipped.
    public func entries() -> [HistoryEntry] {
        archived().map(\.entry)
    }

    /// Entries oldest first, each with its line number in the file.
    public func archived() -> [ArchivedEntry] {
        lines().enumerated().compactMap { index, line in
            decode(line).map { ArchivedEntry(id: index, entry: $0) }
        }
    }

    // MARK: Lines

    private func encodedLine(_ entry: HistoryEntry) throws -> Data {
        let json = try encoder.encode(entry)
        return try cipher?.seal(json) ?? json
    }

    private func decode(_ line: Data) -> HistoryEntry? {
        let json = HistoryCipher.isSealed(line) ? cipher?.open(line) : line
        return json.flatMap { try? decoder.decode(HistoryEntry.self, from: $0) }
    }

    /// Split on bytes, not characters, so one damaged line cannot hide the rest of the file.
    private func lines() -> [Data] {
        guard let contents = try? Data(contentsOf: url) else { return [] }
        return contents.split(separator: Self.newline, omittingEmptySubsequences: true).map { Data($0) }
    }

    private var temporaryPrefix: String { ".\(url.lastPathComponent)." }

    /// A crash in the middle of a rewrite can leave its temporary copy behind.
    private func removeLeftoverTemporaryFiles() {
        let directory = url.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix(temporaryPrefix) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// Replaces the file in one step, so a crash leaves either the old or the new version.
    private func rewrite(_ lines: [Data]) throws {
        let directory = url.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(temporaryPrefix + UUID().uuidString)
        let contents = lines.reduce(into: Data()) { $0.append($1); $0.append(Self.newline) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: contents, attributes: Self.ownerOnly) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: temporary.path])
        }
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
            try FileManager.default.setAttributes(Self.ownerOnly, ofItemAtPath: url.path)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}
