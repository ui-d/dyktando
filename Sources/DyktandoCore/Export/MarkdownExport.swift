import Foundation

/// Renders archive entries as Markdown: a full export document, and the block appended to a
/// daily note for each dictation.
public enum MarkdownExport {
    public static let title = "Dyktando dictations"

    /// `2026-12-06`, in the calendar's time zone.
    public static func dayName(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The name Obsidian gives daily notes by default.
    public static func dailyNoteFileName(for date: Date, calendar: Calendar = .current) -> String {
        dayName(for: date, calendar: calendar) + ".md"
    }

    /// A heading with the time, app and window, then the text that was pasted.
    public static func block(for entry: HistoryEntry, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: entry.date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        let heading = ([time, entry.context?.appName, entry.context?.windowTitle] as [String?])
            .compactMap { $0 }
            .map(singleLine)
            .filter { !$0.isEmpty }
            .map(escapedInline)
            .joined(separator: " · ")
        return "### \(heading)\n\n\(escapedBody(entry.text))\n"
    }

    /// One document with YAML frontmatter, entries grouped by day, oldest first.
    public static func document(entries: [HistoryEntry], exported: Date = Date(), calendar: Calendar = .current) -> String {
        let sorted = entries.sorted { $0.date < $1.date }
        var frontmatter = [
            "title: \"\(title)\"",
            "exported: \(dayName(for: exported, calendar: calendar))",
            "entries: \(sorted.count)",
        ]
        if let first = sorted.first, let last = sorted.last {
            frontmatter.append("from: \(dayName(for: first.date, calendar: calendar))")
            frontmatter.append("to: \(dayName(for: last.date, calendar: calendar))")
        }
        let days = Dictionary(grouping: sorted) { dayName(for: $0.date, calendar: calendar) }
        let sections = days.keys.sorted().map { day in
            let blocks = (days[day] ?? []).map { block(for: $0, calendar: calendar) }
            return "## \(day)\n\n" + blocks.joined(separator: "\n")
        }
        let head = "---\n" + frontmatter.joined(separator: "\n") + "\n---\n\n# \(title)\n"
        return ([head] + sections).joined(separator: "\n")
    }

    /// App names and window titles go into a heading, where `#word` would become a tag and
    /// `[[x]]` a link in Obsidian.
    private static func escapedInline(_ text: String) -> String {
        text.reduce(into: "") { result, character in
            if "#[]".contains(character) { result.append("\\") }
            result.append(character)
        }
    }

    /// Dictated text is content, never structure: a line that Markdown would read as a heading,
    /// a quote or a rule gets a backslash so it is shown as it was spoken.
    private static func escapedBody(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                let indent = line.prefix { $0 == " " }
                let rest = line.dropFirst(indent.count)
                return isStructural(rest) ? indent + "\\" + rest : String(line)
            }
            .joined(separator: "\n")
    }

    private static func isStructural(_ line: Substring) -> Bool {
        guard let first = line.first else { return false }
        if first == "#" || first == ">" { return true }
        // Three or more of one rule character, with nothing else but spaces: `---`, `= = =`.
        let marks = line.filter { $0 != " " }
        return "-=_*".contains(first) && marks.count >= 3 && marks.allSatisfy { $0 == first }
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}
