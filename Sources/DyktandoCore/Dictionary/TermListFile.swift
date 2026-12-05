import Foundation

/// A user-editable text file with one entry per line (the dictionary or the blocklist).
/// It is re-read on every use, so edits take effect on the next dictation.
public struct TermListFile: Sendable {
    public let url: URL
    public let seed: [String]
    public let header: String

    public init(url: URL, seed: [String], header: String) {
        self.url = url
        self.seed = seed
        self.header = header
    }

    /// Creates the file with the seed entries if it does not exist yet.
    public func createIfMissing() throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try AppPaths.ensureDirectory(url.deletingLastPathComponent())
        let lines = header.split(separator: "\n").map { "# \($0)" } + seed
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// Current entries; falls back to the seed when the file cannot be read.
    public func read() -> [String] {
        guard let contents = try? String(contentsOf: url, encoding: .utf8) else { return seed }
        return Self.parse(contents)
    }

    /// One entry per line; blank lines and `#` comments are ignored, duplicates dropped.
    public static func parse(_ contents: String) -> [String] {
        var seen = Set<String>()
        return contents
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .filter { seen.insert($0).inserted }
    }
}

public extension TermListFile {
    static var dictionary: TermListFile {
        TermListFile(
            url: AppPaths.supportDirectory.appendingPathComponent("dictionary.txt"),
            seed: DefaultDictionary.terms,
            header: "Dyktando dictionary: one term per line, spelled exactly as you want it written.\nChanges apply to the next dictation."
        )
    }

    static var blocklist: TermListFile {
        TermListFile(
            url: AppPaths.supportDirectory.appendingPathComponent("blocklist.txt"),
            seed: DefaultBlocklist.phrases,
            header: "Phrases Whisper tends to invent on silence: one per line.\nA sentence that exactly matches one (ignoring case and punctuation) is removed."
        )
    }
}

/// Phrases seeded into blocklist.txt on first run.
public enum DefaultBlocklist {
    public static let phrases: [String] = [
        "Dziękuję za uwagę",
        "Dziękuję za oglądanie",
        "Napisy stworzone przez społeczność Amara.org",
        "Thanks for watching",
        "Thank you for watching",
        "Subtitles by the Amara.org community",
    ]
}
