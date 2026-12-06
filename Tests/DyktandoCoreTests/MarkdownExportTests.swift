import Foundation
import Testing
@testable import DyktandoCore

@Suite struct MarkdownExportTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }

    private func date(day: Int, hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func entry(
        _ raw: String,
        cleaned: String? = nil,
        day: Int = 6,
        hour: Int = 9,
        minute: Int = 5,
        app: String? = nil,
        window: String? = nil
    ) -> HistoryEntry {
        HistoryEntry(
            date: date(day: day, hour: hour, minute: minute),
            rawText: raw,
            cleanedText: cleaned,
            timings: StageTimings(audioStop: 0.01, transcription: 1.2, cleanup: nil, paste: 0.005),
            context: app == nil && window == nil ? nil : DictationContext(appName: app, bundleID: nil, windowTitle: window)
        )
    }

    @Test func entryBlockHasTimeAppWindowAndPastedText() {
        let block = MarkdownExport.block(
            for: entry("yyy raw", cleaned: "Cleaned text.", app: "Slack", window: "#general"),
            calendar: calendar
        )
        #expect(block == "### 09:05 · Slack · \\#general\n\nCleaned text.\n")
    }

    @Test func entryWithoutContextHasOnlyTheTime() {
        #expect(MarkdownExport.block(for: entry("just text"), calendar: calendar) == "### 09:05\n\njust text\n")
    }

    @Test func headingStaysOnOneLine() {
        let block = MarkdownExport.block(for: entry("x", app: "Mail", window: "Re: plan\nsecond line"), calendar: calendar)
        #expect(block.hasPrefix("### 09:05 · Mail · Re: plan second line\n"))
    }

    @Test func headingCannotCreateTagsOrLinks() {
        let block = MarkdownExport.block(for: entry("x", app: "Notes", window: "[[Plan]] #todo"), calendar: calendar)
        #expect(block.hasPrefix("### 09:05 · Notes · \\[\\[Plan\\]\\] \\#todo\n"))
    }

    @Test func dictatedLinesCannotBecomeHeadingsQuotesOrRules() {
        let text = "# not a heading\n  ## Dictations\n> not a quote\n---\n= = =\nplain - text # here\n- a list item"
        let block = MarkdownExport.block(for: entry(text), calendar: calendar)
        let expected = "### 09:05\n\n\\# not a heading\n  \\## Dictations\n\\> not a quote\n\\---\n\\= = =\nplain - text # here\n- a list item\n"
        #expect(block == expected)
    }

    @Test func dailyNoteNameIsTheLocalDate() {
        // 23:30 UTC on the 5th is already the 6th in Warsaw.
        let lateUTC = Date(timeIntervalSince1970: date(day: 6, hour: 0, minute: 30).timeIntervalSince1970)
        #expect(MarkdownExport.dayName(for: lateUTC, calendar: calendar) == "2026-12-06")
        #expect(MarkdownExport.dailyNoteFileName(for: lateUTC, calendar: calendar) == "2026-12-06.md")
    }

    @Test func documentHasFrontmatterAndGroupsByDayOldestFirst() {
        let entries = [
            entry("third", day: 6, hour: 14, minute: 0, app: "Mail"),
            entry("first", day: 5, hour: 8, minute: 30),
            entry("second", day: 6, hour: 9, minute: 5),
        ]
        let document = MarkdownExport.document(
            entries: entries,
            exported: date(day: 6, hour: 15, minute: 0),
            calendar: calendar
        )
        let expected = """
        ---
        title: "Dyktando dictations"
        exported: 2026-12-06
        entries: 3
        from: 2026-12-05
        to: 2026-12-06
        ---

        # Dyktando dictations

        ## 2026-12-05

        ### 08:30

        first

        ## 2026-12-06

        ### 09:05

        second

        ### 14:00 · Mail

        third

        """
        #expect(document == expected)
    }

    @Test func emptyDocumentStillHasFrontmatter() {
        let document = MarkdownExport.document(entries: [], exported: date(day: 6, hour: 15, minute: 0), calendar: calendar)
        #expect(document.contains("entries: 0\n"))
        #expect(!document.contains("from:"))
    }
}

@Suite struct DailyNoteWriterTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("dyktando-notes-\(UUID().uuidString)", isDirectory: true)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }

    private func entry(_ text: String, day: Int = 6, hour: Int = 9) -> HistoryEntry {
        HistoryEntry(
            date: calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: 5))!,
            rawText: text,
            cleanedText: nil,
            timings: StageTimings(audioStop: 0.01, transcription: 1.2, cleanup: nil, paste: 0.005),
            context: DictationContext(appName: "Slack", bundleID: nil, windowTitle: nil)
        )
    }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func note(_ name: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }

    @Test func createsTheDailyNoteWithFrontmatterAndSection() async throws {
        try makeFolder()
        let writer = DailyNoteWriter(calendar: calendar)
        try await writer.append(entry("first"), toFolder: folder)
        let expected = """
        ---
        date: 2026-12-06
        tags:
          - dictation
        ---

        ## Dictations

        ### 09:05 · Slack

        first


        """
        #expect(try note("2026-12-06.md") == expected)
    }

    @Test func laterDictationsAreAppendedToTheSameNote() async throws {
        try makeFolder()
        let writer = DailyNoteWriter(calendar: calendar)
        try await writer.append(entry("first"), toFolder: folder)
        try await writer.append(entry("second", hour: 11), toFolder: folder)
        let contents = try note("2026-12-06.md")
        #expect(contents.components(separatedBy: "## Dictations").count == 2)
        #expect(contents.hasSuffix("### 11:05 · Slack\n\nsecond\n\n"))
        #expect(contents.contains("first"))
    }

    @Test func anExistingNoteKeepsItsContentAndGainsASection() async throws {
        try makeFolder()
        let url = folder.appendingPathComponent("2026-12-06.md")
        try "# My day\n\nSome notes".write(to: url, atomically: true, encoding: .utf8)
        try await DailyNoteWriter(calendar: calendar).append(entry("dictated"), toFolder: folder)
        #expect(try note("2026-12-06.md") == "# My day\n\nSome notes\n\n## Dictations\n\n### 09:05 · Slack\n\ndictated\n\n")
    }

    @Test func aNoteThatIsNotUTF8IsAppendedToNeverReplaced() async throws {
        try makeFolder()
        let url = folder.appendingPathComponent("2026-12-06.md")
        let original = Data([0xFF, 0xFE, 0x41, 0x00, 0x0A])
        try original.write(to: url)
        try await DailyNoteWriter(calendar: calendar).append(entry("dictated"), toFolder: folder)
        let contents = try Data(contentsOf: url)
        #expect(contents.starts(with: original))
        #expect(String(decoding: contents, as: UTF8.self).hasSuffix("## Dictations\n\n### 09:05 · Slack\n\ndictated\n\n"))
    }

    @Test func aSectionHeadingWithTrailingSpacesIsRecognised() async throws {
        try makeFolder()
        let url = folder.appendingPathComponent("2026-12-06.md")
        try "## Dictations  \n\nearlier\n".write(to: url, atomically: true, encoding: .utf8)
        try await DailyNoteWriter(calendar: calendar).append(entry("dictated"), toFolder: folder)
        #expect(try note("2026-12-06.md").components(separatedBy: "## Dictations").count == 2)
    }

    @Test func aDictatedSectionHeadingDoesNotCountAsTheSection() async throws {
        try makeFolder()
        let writer = DailyNoteWriter(calendar: calendar)
        try await writer.append(entry("## Dictations"), toFolder: folder)
        try await writer.append(entry("second", hour: 11), toFolder: folder)
        let contents = try note("2026-12-06.md")
        #expect(contents.contains("\\## Dictations"))
        #expect(contents.components(separatedBy: "\n## Dictations\n").count == 2)
    }

    @Test func aNoteStillInICloudIsAnErrorNotASecondFile() async throws {
        try makeFolder()
        try Data().write(to: folder.appendingPathComponent(".2026-12-06.md.icloud"))
        let writer = DailyNoteWriter(calendar: calendar)
        await #expect(throws: DailyNoteError.notDownloaded) {
            try await writer.append(entry("dictated"), toFolder: folder)
        }
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("2026-12-06.md").path))
    }

    @Test func eachDayGetsItsOwnNote() async throws {
        try makeFolder()
        let writer = DailyNoteWriter(calendar: calendar)
        try await writer.append(entry("friday", day: 4), toFolder: folder)
        try await writer.append(entry("sunday", day: 6), toFolder: folder)
        #expect(try note("2026-12-04.md").contains("friday"))
        #expect(try note("2026-12-06.md").contains("sunday"))
    }

    @Test func aMissingFolderIsAnErrorNotANewFolder() async {
        let writer = DailyNoteWriter(calendar: calendar)
        await #expect(throws: DailyNoteError.folderMissing) {
            try await writer.append(entry("lost"), toFolder: folder)
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
