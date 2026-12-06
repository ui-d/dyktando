import Foundation

public enum DailyNoteError: Error, LocalizedError, Equatable {
    case folderMissing
    case notDownloaded

    public var errorDescription: String? {
        switch self {
        case .folderMissing: "The daily notes folder no longer exists. Choose it again in Settings."
        case .notDownloaded: "Today's daily note is in iCloud and has not been downloaded to this Mac."
        }
    }
}

/// Appends each dictation to that day's Markdown note (`2026-12-06.md`) in a folder the user
/// chose, such as an Obsidian vault's daily notes folder. These notes are plain text.
///
/// The note may be the user's own, so it is only ever appended to: an existing file is never
/// replaced, whatever its encoding or contents.
public actor DailyNoteWriter {
    private static let sectionHeading = "## Dictations"

    private let calendar: Calendar

    /// The default calendar follows time zone changes while the app keeps running.
    public init(calendar: Calendar = .autoupdatingCurrent) {
        self.calendar = calendar
    }

    public func append(_ entry: HistoryEntry, toFolder folder: URL) throws {
        var isDirectory: ObjCBool = false
        // A vault that was moved or renamed should be noticed, not silently recreated.
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw DailyNoteError.folderMissing
        }
        let name = MarkdownExport.dailyNoteFileName(for: entry.date, calendar: calendar)
        // iCloud replaces a file it has evicted with a hidden placeholder; writing a new file
        // beside it would create a conflicting copy.
        guard !FileManager.default.fileExists(atPath: folder.appendingPathComponent(".\(name).icloud").path) else {
            throw DailyNoteError.notDownloaded
        }
        let day = MarkdownExport.dayName(for: entry.date, calendar: calendar)
        let block = MarkdownExport.block(for: entry, calendar: calendar) + "\n"

        // Coordinate with other writers of the same file, such as iCloud sync.
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(
            writingItemAt: folder.appendingPathComponent(name), options: .forMerging, error: &coordinationError
        ) { url in
            do {
                try Self.write(block: block, day: day, to: url)
            } catch {
                writeError = error
            }
        }
        if let error = coordinationError ?? writeError { throw error }
    }

    private static func write(block: String, day: String, to url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            let head = "---\ndate: \(day)\ntags:\n  - dictation\n---\n\n\(sectionHeading)\n\n"
            // Fails instead of replacing a file that appeared in the meantime.
            try Data((head + block).utf8).write(to: url, options: .withoutOverwriting)
            return
        }

        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let existing = try handle.readToEnd() ?? Data()
        // Decoded leniently and only to look for the heading; the file's bytes are left as they are.
        let text = String(decoding: existing, as: UTF8.self)
        var addition = existing.isEmpty || existing.last == UInt8(ascii: "\n") ? "" : "\n"
        let hasSection = text.split(whereSeparator: \.isNewline)
            .contains { $0.trimmingCharacters(in: .whitespaces) == sectionHeading }
        if !hasSection { addition += "\n\(sectionHeading)\n\n" }
        addition += block

        try handle.seekToEnd()
        try handle.write(contentsOf: Data(addition.utf8))
    }
}
