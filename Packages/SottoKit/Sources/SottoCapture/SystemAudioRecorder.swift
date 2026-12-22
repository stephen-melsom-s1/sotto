import AVFoundation
import CoreAudio

public enum CaptureError: LocalizedError {
    case coreAudio(String, OSStatus)
    case unsupportedFormat
    case noMicrophone
    case microphoneDenied

    public var errorDescription: String? {
        switch self {
        case .coreAudio(let step, let status): "Could not \(step) (Core Audio error \(status))"
        case .unsupportedFormat: "The audio device uses a format Sotto can't record"
        case .noMicrophone: "No microphone is available"
        case .microphoneDenied: "Sotto isn't allowed to use the microphone"
        }
    }
}

/// Records what every other app plays, through a Core Audio process tap.
public final class SystemAudioRecorder {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private var writer: TrackWriter?
    private var sampleRate = 0.0
    private let queue = DispatchQueue(label: "sotto.system-audio", qos: .userInitiated)

    public init() {}

    deinit { tearDown() }

    public func start(writingTo url: URL) throws {
        do {
            try startCapture(writingTo: url)
        } catch {
            tearDown()
            throw error
        }
    }

    public func stop() throws -> TrackSummary? {
        tearDown()
        defer { writer = nil }
        return try writer?.finish(sampleRate: sampleRate)
    }

    private func startCapture(writingTo url: URL) throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "Sotto"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "tap the system audio")

        // A tap can only be read through an aggregate device.
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Sotto",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]
            ],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device), "create the recording device")

        var stream = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &stream), "read the audio format")
        guard let format = AVAudioFormat(streamDescription: &stream) else { throw CaptureError.unsupportedFormat }

        let writer = try TrackWriter(url: url, format: format)
        self.writer = writer
        sampleRate = format.sampleRate
        // Core Audio calls this on `queue`, so writing to disk here doesn't block the audio thread.
        let block: AudioDeviceIOBlock = { @Sendable _, input, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input) else { return }
            writer.append(buffer)
        }
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, queue, block), "read from the recording device")
        try check(AudioDeviceStart(device, ioProc), "start recording system audio")
    }

    private func tearDown() {
        if let ioProc {
            AudioDeviceStop(device, ioProc)
            AudioDeviceDestroyIOProcID(device, ioProc)
        }
        ioProc = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        device = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
        queue.sync {}  // Let the last buffers reach the file.
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw CaptureError.coreAudio(step, status) }
    }
}
