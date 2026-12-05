import AVFoundation
import DyktandoCore
import Foundation

// Milestone 1 spike: record N seconds, transcribe, print text and latency.
// Usage: dyktando-spike [--seconds 5] [--language auto|pl|en] [--no-hint] [--model NAME]
//        [--file clip.wav] [--repeat N] [--encoder ane|gpu] [--decoder ane|gpu]

struct SpikeOptions {
    var seconds: Double = 5
    var language: DictationLanguage = .auto
    var useHint = true
    var model = WhisperModel.primary
    /// Transcribe a 16 kHz mono audio file instead of recording from the microphone.
    var file: String?
    /// Transcribe the same audio this many times to show warm latency.
    var repeatCount = 1
    var encoder = ComputePlan.Unit.neuralEngine
    var decoder = ComputePlan.Unit.neuralEngine
}

/// Reads a 16 kHz mono audio file into Float32 samples.
func loadSamples(path: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let format = file.processingFormat
    guard format.sampleRate == AudioRecorder.sampleRate, format.channelCount == 1 else {
        fail("\(path) must be 16 kHz mono (got \(format.sampleRate) Hz, \(format.channelCount) ch).")
    }
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
        fail("Could not allocate a buffer for \(path).")
    }
    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0] else { fail("No audio data in \(path).") }
    return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
}

func parseOptions() -> SpikeOptions {
    var options = SpikeOptions()
    var arguments = Array(CommandLine.arguments.dropFirst())
    while !arguments.isEmpty {
        let flag = arguments.removeFirst()
        switch flag {
        case "--seconds":
            if let value = arguments.first.flatMap(Double.init), value > 0 {
                options.seconds = value
                arguments.removeFirst()
            }
        case "--language":
            if let value = arguments.first.flatMap(DictationLanguage.init(rawValue:)) {
                options.language = value
                arguments.removeFirst()
            }
        case "--model":
            if let value = arguments.first {
                options.model = value
                arguments.removeFirst()
            }
        case "--file":
            if let value = arguments.first {
                options.file = value
                arguments.removeFirst()
            }
        case "--repeat":
            if let value = arguments.first.flatMap(Int.init), value > 0 {
                options.repeatCount = value
                arguments.removeFirst()
            }
        case "--encoder":
            if let value = arguments.first.flatMap(ComputePlan.Unit.init(rawValue:)) {
                options.encoder = value
                arguments.removeFirst()
            }
        case "--decoder":
            if let value = arguments.first.flatMap(ComputePlan.Unit.init(rawValue:)) {
                options.decoder = value
                arguments.removeFirst()
            }
        case "--no-hint":
            options.useHint = false
        default:
            FileHandle.standardError.write(Data("Unknown argument: \(flag)\n".utf8))
            exit(2)
        }
    }
    return options
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func ms(_ seconds: TimeInterval) -> String {
    String(format: "%.0f ms", seconds * 1000)
}

let options = parseOptions()

if options.file == nil {
    guard await AVCaptureDevice.requestAccess(for: .audio) else {
        fail("Microphone access denied. Allow it for your terminal in System Settings → Privacy & Security → Microphone.")
    }
}

let transcriber = Transcriber()
print("Loading model \(options.model) (first run downloads it)…")
let loadStarted = Date()
do {
    try await transcriber.load(
        preferred: options.model,
        compute: ComputePlan(encoder: options.encoder, decoder: options.decoder)
    ) { model, fraction in
        let line = String(format: "\r  downloading %@: %3.0f%%", model, fraction * 100)
        FileHandle.standardOutput.write(Data(line.utf8))
    }
} catch {
    fail("Could not load the model: \(error.localizedDescription)")
}
let loadedModel = await transcriber.loadedModel ?? "?"
print("\nModel ready: \(loadedModel) in \(ms(Date().timeIntervalSince(loadStarted)))")

let warmStarted = Date()
await transcriber.warmUp()
print("Warm-up: \(ms(Date().timeIntervalSince(warmStarted)))")

let samples: [Float]
let stopSeconds: TimeInterval
if let path = options.file {
    do {
        samples = try loadSamples(path: path)
    } catch {
        fail("Could not read \(path): \(error.localizedDescription)")
    }
    stopSeconds = 0
} else {
    let recorder = AudioRecorder()
    do {
        try recorder.start()
    } catch {
        fail("Could not start recording: \(error.localizedDescription)")
    }
    print("Recording \(options.seconds) s — speak now…")
    try? await Task.sleep(nanoseconds: UInt64(options.seconds * 1_000_000_000))

    let stopStarted = Date()
    samples = recorder.stop()
    stopSeconds = Date().timeIntervalSince(stopStarted)
}
let rms = AudioLevel.rms(samples)
print(String(
    format: "Captured %.2f s of audio, RMS %.4f (%.1f dBFS)",
    Double(samples.count) / AudioRecorder.sampleRate, rms, AudioLevel.decibels(rms)
))

let hint = options.useHint ? DefaultDictionary.joined() : nil
for run in 1...options.repeatCount {
do {
    let output = try await transcriber.transcribe(samples: samples, language: options.language, promptHint: hint)
    print("\n--- run \(run): transcript (\(output.detectedLanguage ?? "?"), hint \(options.useHint ? "on" : "off")) ---")
    print(output.text.isEmpty ? "(empty)" : output.text)
    print("--- segments ---")
    for segment in output.segments {
        print(String(
            format: "  noSpeech %.2f  avgLogProb %.2f  %@",
            segment.noSpeechProbability, segment.averageLogProbability, segment.text
        ))
    }
    print("--- latency ---")
    print("  audio stop:    \(ms(stopSeconds))")
    print("  transcription: \(ms(output.seconds)) (encoder \(ms(output.encodingSeconds)), \(output.decodedTokens) decoder steps)")
    print("  total:         \(ms(stopSeconds + output.seconds))")
} catch {
    fail("Transcription failed: \(error.localizedDescription)")
}
}
