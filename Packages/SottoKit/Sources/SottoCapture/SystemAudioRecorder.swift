import AVFoundation
import CoreAudio

/// Records what every app plays, through a Core Audio process tap.
@MainActor
final class SystemAudioRecorder {
    private let writer: TrackWriter
    private var capture: TapCapture?
    private var deviceListener: AudioObjectPropertyListenerBlock?

    private static var defaultOutput = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    init(url: URL, start: UInt64) throws {
        writer = try TrackWriter(url: url, start: start)
        capture = try TapCapture(writer: writer)

        // The tap follows the output device it started on, so start over when the user switches, say to AirPods.
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.restart() }
        }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutput, .main, listener)
        deviceListener = listener
    }

    func stop() throws -> TrackSummary {
        if let deviceListener {
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutput, .main, deviceListener)
        }
        deviceListener = nil
        capture?.stop()
        capture = nil
        return try writer.finish()
    }

    private func restart() {
        guard deviceListener != nil else { return }
        capture?.stop()
        capture = try? TapCapture(writer: writer)
        guard capture == nil else { return }
        // The new device may need a moment. Until then this track is silent.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if let self, capture == nil { restart() }
        }
    }
}

/// One tap and the private aggregate device it is read through.
private final class TapCapture {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "sotto.system-audio", qos: .userInitiated)

    init(writer: TrackWriter) throws {
        do {
            try start(writer)
        } catch {
            stop()
            throw error
        }
    }

    deinit { stop() }

    private func start(_ writer: TrackWriter) throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "Sotto"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "tap the system audio")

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

        // Core Audio calls this on `queue`, so writing to disk here doesn't block the audio thread.
        let block: AudioDeviceIOBlock = { @Sendable _, input, time, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input) else { return }
            writer.append(buffer, hostTime: time.pointee.mHostTime)
        }
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, queue, block), "read from the recording device")
        try check(AudioDeviceStart(device, ioProc), "start recording system audio")
    }

    func stop() {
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
