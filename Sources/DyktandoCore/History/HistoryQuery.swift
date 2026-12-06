import Foundation

/// A search over the dictation archive. Every set field must match.
public struct HistoryQuery: Equatable, Sendable {
    /// Whitespace-separated terms; each must appear in the raw text, cleaned text, or window title.
    public let text: String?
    /// An app name or bundle identifier.
    public let app: String?
    /// Inclusive lower bound.
    public let from: Date?
    /// Exclusive upper bound.
    public let to: Date?

    public init(text: String? = nil, app: String? = nil, from: Date? = nil, to: Date? = nil) {
        self.text = text
        self.app = app
        self.from = from
        self.to = to
    }

    /// Lowercased with diacritics removed, so "zolc" finds "Żółć".
    private static func folded(_ string: some StringProtocol) -> String {
        string
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            // The Polish ł is a letter of its own, not an l with a diacritic, so folding keeps it.
            .replacingOccurrences(of: "ł", with: "l")
    }

    public func matches(_ entry: HistoryEntry) -> Bool {
        if let from, entry.date < from { return false }
        if let to, entry.date >= to { return false }
        if let app, !Self.matches(app: app, context: entry.context) { return false }
        let terms = (text ?? "").split(whereSeparator: \.isWhitespace).map(Self.folded)
        guard !terms.isEmpty else { return true }
        let haystacks = [entry.rawText, entry.cleanedText, entry.context?.windowTitle]
            .compactMap { $0 }
            .map(Self.folded)
        return terms.allSatisfy { term in haystacks.contains { $0.contains(term) } }
    }

    /// Matching entries, newest first.
    public func filter(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        entries.filter(matches).sorted { $0.date > $1.date }
    }

    /// The distinct app names in the archive, sorted, for a filter menu.
    public static func appNames(in entries: [HistoryEntry]) -> [String] {
        Set(entries.compactMap { $0.context?.appName })
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private static func matches(app: String, context: DictationContext?) -> Bool {
        [context?.appName, context?.bundleID]
            .compactMap { $0 }
            .contains { $0.compare(app, options: .caseInsensitive) == .orderedSame }
    }
}
