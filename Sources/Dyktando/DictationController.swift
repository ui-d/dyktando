import AppKit
import AVFoundation
import DyktandoCore

/// What the app is doing right now; drives the menu bar icon.
enum DictationPhase: Equatable {
    case loadingModel(String)
    case modelFailed(String)
    case idle
    case recording
    case processing
}

/// The core loop: hotkey → record → transcribe → paste.
@MainActor
final class DictationController {
    private(set) var phase: DictationPhase = .loadingModel("Loading model…") {
        didSet { if phase != oldValue { onPhaseChange?(phase) } }
    }
    private(set) var lastDictation: String? {
        didSet { onLastDictationChange?(lastDictation) }
    }

    var onPhaseChange: ((DictationPhase) -> Void)?
    var onLastDictationChange: ((String?) -> Void)?
    /// Input level (0...1) while recording, delivered on the main actor.
    var onLevel: ((Float) -> Void)?

    var language: DictationLanguage = .auto
    var model: String = WhisperModel.primary

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let inserter = PasteboardInserter(pasteboard: SystemPasteboard(), keystroke: SystemPasteKeystroke())
    private var hotkeyState: HotkeyStateMachine.State = .idle
    private var isCapturing = false

    init() {
        recorder.onLevel = { [weak self] rms in
            let level = AudioLevel.meterLevel(rms)
            Task { @MainActor in self?.onLevel?(level) }
        }
    }

    // MARK: Model

    func loadModel() {
        phase = .loadingModel("Loading model…")
        let model = model
        let reportDownload: @Sendable (Double) -> Void = { [weak self] fraction in
            guard fraction < 1 else { return }
            let text = String(format: "Downloading model %.0f%%", fraction * 100)
            Task { @MainActor in self?.reportDownload(text) }
        }
        Task {
            do {
                try await transcriber.load(preferred: model) { _, fraction in reportDownload(fraction) }
                phase = .loadingModel("Warming up…")
                await transcriber.warmUp()
                let loaded = await transcriber.loadedModel ?? model
                Log.pipeline.notice("Model ready: \(loaded, privacy: .public)")
                phase = .idle
            } catch {
                Log.pipeline.error("Model load failed: \(error.localizedDescription, privacy: .public)")
                phase = .modelFailed(error.localizedDescription)
            }
        }
    }

    private func reportDownload(_ text: String) {
        if case .loadingModel = phase { phase = .loadingModel(text) }
    }

    // MARK: Hotkey

    func handle(_ event: HotkeyStateMachine.Event) {
        let transition = HotkeyStateMachine.transition(from: hotkeyState, on: event)
        hotkeyState = transition.state
        switch transition.effect {
        case .startRecording: startRecording()
        case .finishRecording: finishRecording()
        case .cancelRecording: cancelRecording()
        case nil: break
        }
    }

    private func startRecording() {
        guard phase == .idle else {
            // Still loading or busy with the previous dictation.
            NSSound.beep()
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            Log.audio.error("Microphone permission missing")
            NSSound.beep()
            return
        }
        do {
            try recorder.start()
            isCapturing = true
            phase = .recording
        } catch {
            Log.audio.error("Could not start recording: \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
        }
    }

    private func cancelRecording() {
        guard isCapturing else { return }
        isCapturing = false
        recorder.stop()
        phase = .idle
    }

    private func finishRecording() {
        guard isCapturing else { return }
        isCapturing = false

        let stopStarted = Date()
        let samples = recorder.stop()
        let audioStop = Date().timeIntervalSince(stopStarted)
        phase = .processing

        let language = language
        Task {
            await process(samples: samples, language: language, audioStop: audioStop)
            phase = .idle
        }
    }

    // MARK: Pipeline

    private func process(samples: [Float], language: DictationLanguage, audioStop: TimeInterval) async {
        let output: TranscriptionOutput
        do {
            output = try await transcriber.transcribe(samples: samples, language: language, promptHint: nil)
        } catch {
            Log.pipeline.error("Transcription failed: \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
            return
        }

        let text = output.text
        guard !text.isEmpty else {
            Log.pipeline.notice("Empty transcript; nothing pasted")
            return
        }
        lastDictation = text

        let pasteStarted = Date()
        let outcome = inserter.paste(text)
        let timings = StageTimings(
            audioStop: audioStop,
            transcription: output.seconds,
            cleanup: nil,
            paste: Date().timeIntervalSince(pasteStarted)
        )
        Log.pipeline.notice("Dictation: \(timings.summary, privacy: .public)")

        switch outcome {
        case .pasted(let token):
            // Restore in the background so the next dictation is not held up.
            Task { await inserter.restore(token) }
        case .leftOnPasteboard:
            Log.pipeline.error("Could not post Cmd+V; text left on the pasteboard")
            NSSound.beep()
        case .nothingToInsert:
            break
        }
    }

    func copyLastDictation() {
        guard let lastDictation else { return }
        _ = SystemPasteboard().write(string: lastDictation)
    }
}
