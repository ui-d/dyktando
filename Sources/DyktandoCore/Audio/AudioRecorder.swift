import AVFoundation
import CoreAudio
import Foundation

public enum AudioRecorderError: Error, LocalizedError {
    case noInputDevice
    case converterUnavailable
    case alreadyRecording

    public var errorDescription: String? {
        switch self {
        case .noInputDevice: return "No microphone input is available."
        case .converterUnavailable: return "Could not convert microphone audio to 16 kHz mono."
        case .alreadyRecording: return "A recording is already in progress."
        }
    }
}

/// Records the default input with AVAudioEngine and converts it to 16 kHz mono Float32.
/// Audio is held in memory only and never written to disk.
public final class AudioRecorder: @unchecked Sendable {
    public static let sampleRate: Double = 16_000

    /// The device an engine was built for. The engine is reused while this still holds,
    /// because building a new one on every key press makes recording start noticeably late.
    private struct Route: Equatable {
        let preferredUID: String?
        let deviceID: AudioDeviceID?
    }

    private var engine = AVAudioEngine()
    private var engineRoute: Route?
    private var configurationObserver: NSObjectProtocol?
    private var configurationChanged = false
    private let lock = NSLock()
    private var samples: [Float] = []
    private var isRecording = false
    /// False between `stopCapturing()` and the next `start()`; late buffers are discarded.
    private var isCollecting = false

    /// UID of the microphone to record from; nil follows the system default input.
    /// If that microphone is not connected, the system default is used instead.
    public var preferredDeviceUID: String?

    /// Called on the audio thread with the RMS of each converted buffer.
    public var onLevel: (@Sendable (Float) -> Void)?

    public init() {}

    public func start() throws {
        lock.lock()
        let wasRecording = isRecording
        lock.unlock()
        guard !wasRecording else { throw AudioRecorderError.alreadyRecording }

        let engine = engineForCurrentRoute()
        let input = engine.inputNode
        // The engine can fall back to the system default input after a route change
        // (for example Bluetooth headphones connecting), so the choice is re-applied
        // on every start rather than trusted from when the engine was built.
        if let preferred = preferredDeviceUID.flatMap(AudioInputDevices.device(uid:)),
           Self.currentDevice(of: input) != preferred.deviceID {
            Self.select(device: preferred, on: input)
        }
        // The hardware format, not the node's cached output format: a tap whose format
        // differs from the hardware raises an Objective-C exception.
        let inputFormat = input.inputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioRecorderError.noInputDevice
        }
        guard
            let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Self.sampleRate,
                channels: 1,
                interleaved: false
            ),
            let converter = AVAudioConverter(from: inputFormat, to: targetFormat)
        else {
            throw AudioRecorderError.converterUnavailable
        }

        lock.lock()
        samples = []
        samples.reserveCapacity(Int(Self.sampleRate) * 30)
        isCollecting = true
        lock.unlock()

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.handle(buffer: buffer, converter: converter, targetFormat: targetFormat)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }

        lock.lock()
        isRecording = true
        lock.unlock()
    }

    /// Builds the engine for the current microphone ahead of time, so the first
    /// recording does not pay for it. Does not open the microphone.
    public func prepare() {
        engineForCurrentRoute().prepare()
    }

    /// Stops collecting audio and returns everything captured since `start()`.
    /// Fast: it only takes the buffer. Removing the tap and stopping the engine wait on
    /// the audio thread (150-200 ms measured), so they happen later in `shutDown()`.
    public func stopCapturing() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        isCollecting = false
        let captured = samples
        samples = []
        return captured
    }

    /// Stops the engine and releases the microphone.
    public func shutDown() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.lock()
        isRecording = false
        lock.unlock()
    }

    /// Stops recording and returns everything captured since `start()`.
    @discardableResult
    public func stop() -> [Float] {
        let captured = stopCapturing()
        shutDown()
        return captured
    }

    /// Returns the existing engine, or a new one if the microphone changed since it was built.
    private func engineForCurrentRoute() -> AVAudioEngine {
        let preferred = preferredDeviceUID.flatMap(AudioInputDevices.device(uid:))
        let route = Route(
            preferredUID: preferredDeviceUID,
            deviceID: preferred?.deviceID ?? AudioInputDevices.defaultInputDeviceID()
        )
        lock.lock()
        let changed = configurationChanged
        configurationChanged = false
        lock.unlock()
        if route == engineRoute, !changed { return engine }

        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        let engine = AVAudioEngine()
        if let preferred {
            Self.select(device: preferred, on: engine.inputNode)
        }
        // Posted when a device is plugged in or removed, or its format changes.
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            self.configurationChanged = true
            self.lock.unlock()
        }
        self.engine = engine
        engineRoute = route
        return engine
    }

    private static func currentDevice(of input: AVAudioInputNode) -> AudioDeviceID? {
        guard let unit = input.audioUnit else { return nil }
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &deviceID, &size)
        return status == noErr ? deviceID : nil
    }

    private static func select(device: AudioInputDevice, on input: AVAudioInputNode) {
        guard let unit = input.audioUnit else { return }
        var deviceID = device.deviceID
        let status = AudioUnitSetProperty(
            unit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        if status != noErr {
            Log.audio.error("Could not select microphone \(device.name, privacy: .public) (status \(status)); using the system default")
        }
    }

    private func handle(buffer: AVAudioPCMBuffer, converter: AVAudioConverter, targetFormat: AVAudioFormat) {
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, conversionError == nil,
              let channel = output.floatChannelData?[0], output.frameLength > 0
        else { return }

        let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        lock.lock()
        let collecting = isCollecting
        if collecting { samples.append(contentsOf: chunk) }
        lock.unlock()
        if collecting { onLevel?(AudioLevel.rms(chunk)) }
    }
}
