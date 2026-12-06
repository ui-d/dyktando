import Foundation
import Testing
@testable import DyktandoCore

@Suite struct HistoryQueryTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func entry(
        _ raw: String,
        cleaned: String? = nil,
        app: String? = nil,
        bundleID: String? = nil,
        window: String? = nil,
        minutes: Double = 0
    ) -> HistoryEntry {
        let context = app == nil && bundleID == nil && window == nil
            ? nil
            : DictationContext(appName: app, bundleID: bundleID, windowTitle: window)
        return HistoryEntry(
            date: Self.base.addingTimeInterval(minutes * 60),
            rawText: raw,
            cleanedText: cleaned,
            timings: StageTimings(audioStop: 0.01, transcription: 1.2, cleanup: nil, paste: 0.005),
            context: context
        )
    }

    @Test func emptyQueryMatchesEverythingNewestFirst() {
        let entries = [entry("one", minutes: 0), entry("two", minutes: 1), entry("three", minutes: 2)]
        #expect(HistoryQuery().filter(entries).map(\.rawText) == ["three", "two", "one"])
    }

    @Test func textMatchesRawCleanedAndWindowTitle() {
        let entries = [
            entry("yyy deploy na produkcję", minutes: 0),
            entry("raw", cleaned: "Deploy is done.", minutes: 1),
            entry("unrelated", window: "deploy.yml — dyktando", minutes: 2),
            entry("nothing here", minutes: 3),
        ]
        #expect(HistoryQuery(text: "deploy").filter(entries).count == 3)
    }

    @Test func textIgnoresCaseAndDiacritics() {
        let entries = [entry("Zażółć gęślą jaźń")]
        #expect(HistoryQuery(text: "ZAZOLC GESLA").filter(entries).count == 1)
    }

    @Test func everyTermMustMatch() {
        let entries = [entry("fix the login bug"), entry("fix the build")]
        #expect(HistoryQuery(text: "fix  login").filter(entries).map(\.rawText) == ["fix the login bug"])
    }

    @Test func whitespaceOnlyTextMatchesEverything() {
        #expect(HistoryQuery(text: "   ").filter([entry("a"), entry("b")]).count == 2)
    }

    @Test func appMatchesNameOrBundleIDIgnoringCase() {
        let entries = [
            entry("in slack", app: "Slack", bundleID: "com.tinyspeck.slackmacgap"),
            entry("in mail", app: "Mail", bundleID: "com.apple.mail"),
            entry("no context"),
        ]
        #expect(HistoryQuery(app: "slack").filter(entries).map(\.rawText) == ["in slack"])
        #expect(HistoryQuery(app: "com.apple.mail").filter(entries).map(\.rawText) == ["in mail"])
    }

    @Test func dateRangeIsInclusiveOfStartAndExclusiveOfEnd() {
        let entries = [entry("early", minutes: 0), entry("middle", minutes: 10), entry("late", minutes: 20)]
        let query = HistoryQuery(
            from: Self.base.addingTimeInterval(600),
            to: Self.base.addingTimeInterval(1200)
        )
        #expect(query.filter(entries).map(\.rawText) == ["middle"])
    }

    @Test func filtersCombine() {
        let entries = [
            entry("release notes", app: "Slack", minutes: 0),
            entry("release notes", app: "Mail", minutes: 5),
            entry("lunch", app: "Slack", minutes: 6),
        ]
        let query = HistoryQuery(text: "release", app: "Slack", from: Self.base)
        #expect(query.filter(entries).map(\.context?.appName) == ["Slack"])
    }

    @Test func appNamesAreDistinctAndSorted() {
        let entries = [entry("a", app: "Slack"), entry("b", app: "Mail"), entry("c", app: "Slack"), entry("d")]
        #expect(HistoryQuery.appNames(in: entries) == ["Mail", "Slack"])
    }
}
