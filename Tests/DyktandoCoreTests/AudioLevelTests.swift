import Testing
@testable import DyktandoCore

@Suite struct AudioLevelTests {
    @Test func rmsOfEmptyBufferIsZero() {
        #expect(AudioLevel.rms([]) == 0)
    }

    @Test func rmsOfConstantSignalIsItsMagnitude() {
        #expect(abs(AudioLevel.rms([0.5, -0.5, 0.5, -0.5]) - 0.5) < 0.0001)
    }

    @Test func decibelsFloorsSilence() {
        #expect(AudioLevel.decibels(0) == -100)
    }

    @Test func fullScaleIsZeroDecibels() {
        #expect(abs(AudioLevel.decibels(1)) < 0.0001)
    }
}

@Suite struct TranscriptionOutputTests {
    @Test func textJoinsTrimmedNonEmptySegments() {
        let output = TranscriptionOutput(
            segments: [
                TranscriptSegment(text: " Cześć ", noSpeechProbability: 0, averageLogProbability: 0),
                TranscriptSegment(text: "   ", noSpeechProbability: 0, averageLogProbability: 0),
                TranscriptSegment(text: "hello", noSpeechProbability: 0, averageLogProbability: 0),
            ],
            detectedLanguage: "pl",
            seconds: 0.1
        )
        #expect(output.text == "Cześć hello")
    }

    @Test func autoLanguageHasNoWhisperCode() {
        #expect(DictationLanguage.auto.whisperCode == nil)
        #expect(DictationLanguage.pl.whisperCode == "pl")
    }
}
