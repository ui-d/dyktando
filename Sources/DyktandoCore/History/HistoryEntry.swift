import Foundation

/// Where a dictation was pasted.
public struct DictationContext: Equatable, Codable, Sendable {
    public let appName: String?
    public let bundleID: String?
    /// Title of the focused window, when the app exposes one.
    public let windowTitle: String?

    public init(appName: String?, bundleID: String?, windowTitle: String?) {
        self.appName = appName
        self.bundleID = bundleID
        self.windowTitle = windowTitle
    }
}

/// One dictation as stored in history.jsonl.
public struct HistoryEntry: Equatable, Codable, Sendable {
    public let date: Date
    public let rawText: String
    /// Nil when cleanup was off or fell back to the raw transcript.
    public let cleanedText: String?
    public let timings: StageTimings
    /// Nil for entries written before context was recorded, or when it could not be read.
    public let context: DictationContext?

    public init(
        date: Date,
        rawText: String,
        cleanedText: String?,
        timings: StageTimings,
        context: DictationContext? = nil
    ) {
        self.date = date
        self.rawText = rawText
        self.cleanedText = cleanedText
        self.timings = timings
        self.context = context
    }

    /// The text that was pasted.
    public var text: String { cleanedText ?? rawText }
}
