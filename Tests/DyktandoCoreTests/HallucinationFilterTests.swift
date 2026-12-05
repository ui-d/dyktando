import Foundation
import Testing
@testable import DyktandoCore

private func segment(_ text: String, noSpeech: Float = 0.01, logProb: Float = -0.2) -> TranscriptSegment {
    TranscriptSegment(text: text, noSpeechProbability: noSpeech, averageLogProbability: logProb)
}

@Suite struct HallucinationFilterTests {
    private let filter = HallucinationFilter(blocklist: DefaultBlocklist.phrases)

    @Test func keepsConfidentSegments() {
        let result = filter.filter([segment(" Sprawdź dashboard"), segment("w PostHog.")])
        #expect(result.text == "Sprawdź dashboard w PostHog.")
        #expect(result.dropped.isEmpty)
    }

    @Test func dropsSegmentWithHighNoSpeechProbability() {
        let result = filter.filter([segment("Napisz maila."), segment("Zaraz będę!", noSpeech: 0.9)])
        #expect(result.text == "Napisz maila.")
        #expect(result.dropped == [.init(text: "Zaraz będę!", reason: .noSpeech)])
    }

    @Test func dropsSegmentWithLowAverageLogProbability() {
        let result = filter.filter([segment("Zaraz będę!", logProb: -1.4), segment("Napisz maila.")])
        #expect(result.text == "Napisz maila.")
        #expect(result.dropped == [.init(text: "Zaraz będę!", reason: .lowConfidence)])
    }

    @Test func thresholdsAreExclusive() {
        let result = filter.filter([segment("Na granicy.", noSpeech: 0.6, logProb: -1.0)])
        #expect(result.text == "Na granicy.")
    }

    @Test(arguments: [
        "Dziękuję za uwagę.",
        "dziękuję za uwagę",
        "  Thanks for watching!  ",
        "Napisy stworzone przez społeczność Amara.org",
    ])
    func dropsBlocklistedSegmentIgnoringCaseAndPunctuation(text: String) {
        let result = filter.filter([segment("Napisz maila."), segment(text)])
        #expect(result.text == "Napisz maila.")
        #expect(result.dropped.map(\.reason) == [.blocklisted])
    }

    @Test func stripsBlocklistedSentenceInsideASegment() {
        let result = filter.filter([segment("Wyślij raport. Dziękuję za uwagę. Potem zadzwoń do Ani.")])
        #expect(result.text == "Wyślij raport. Potem zadzwoń do Ani.")
        #expect(result.dropped == [.init(text: "Dziękuję za uwagę.", reason: .blocklisted)])
    }

    @Test func doesNotStripPartialMatches() {
        let text = "Dziękuję za uwagę poświęconą temu projektowi."
        #expect(filter.filter([segment(text)]).text == text)
    }

    @Test func emptyBlocklistEntriesNeverMatch() {
        let filter = HallucinationFilter(blocklist: ["", "   ", "..."])
        #expect(filter.filter([segment("...")]).text == "...")
    }

    @Test func allSegmentsDroppedGivesEmptyText() {
        let result = filter.filter([segment("Thanks for watching."), segment("Hm", noSpeech: 0.95)])
        #expect(result.text.isEmpty)
        #expect(result.dropped.count == 2)
    }

    @Test func sentenceSplittingKeepsDomainsWhole() {
        #expect(HallucinationFilter.sentences(in: "Wejdź na letdawid.work. Potem napisz!") == ["Wejdź na letdawid.work.", "Potem napisz!"])
    }
}

@Suite struct SilenceGateTests {
    @Test func silenceIsBelowThreshold() {
        #expect(SilenceGate().isSilent([Float](repeating: 0.0005, count: 16_000)))
        #expect(SilenceGate().isSilent([]))
    }

    @Test func speechLevelPasses() {
        #expect(!SilenceGate().isSilent([Float](repeating: 0.05, count: 16_000)))
    }

    @Test func customThreshold() {
        #expect(SilenceGate(threshold: 0.1).isSilent([Float](repeating: 0.05, count: 100)))
    }
}

@Suite struct TermListFileTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("dyktando-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("list.txt")
    }

    @Test func parseSkipsBlanksCommentsAndDuplicates() {
        let parsed = TermListFile.parse("# header\nPostHog\n\n  Next.js  \nPostHog\n#x\nToruń\n")
        #expect(parsed == ["PostHog", "Next.js", "Toruń"])
    }

    @Test func createIfMissingSeedsTheFile() throws {
        let file = TermListFile(url: temporaryFile(), seed: ["Appsmith", "n8n"], header: "Line one\nLine two")
        try file.createIfMissing()
        #expect(file.read() == ["Appsmith", "n8n"])
        let contents = try String(contentsOf: file.url, encoding: .utf8)
        #expect(contents.hasPrefix("# Line one\n# Line two\n"))
    }

    @Test func createIfMissingKeepsExistingEdits() throws {
        let file = TermListFile(url: temporaryFile(), seed: ["Appsmith"], header: "h")
        try file.createIfMissing()
        try "Maruda\n".write(to: file.url, atomically: true, encoding: .utf8)
        try file.createIfMissing()
        #expect(file.read() == ["Maruda"])
    }

    @Test func readPicksUpEditsImmediately() throws {
        let file = TermListFile(url: temporaryFile(), seed: ["A"], header: "h")
        try file.createIfMissing()
        try "A\nB\n".write(to: file.url, atomically: true, encoding: .utf8)
        #expect(file.read() == ["A", "B"])
    }

    @Test func readFallsBackToSeedWhenFileIsMissing() {
        let file = TermListFile(url: temporaryFile(), seed: ["A"], header: "h")
        #expect(file.read() == ["A"])
    }

    @Test func dictionarySeedContainsTheSpecTerms() {
        #expect(DefaultDictionary.terms.count == 23)
        #expect(DefaultDictionary.terms.contains("letdawid.work"))
        #expect(DefaultDictionary.terms.contains("Toruń"))
    }
}
