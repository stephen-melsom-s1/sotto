import AVFoundation
import Synchronization

/// Writes one track of a recording to a CAF file, which stays readable if the app dies while recording.
///
/// Every buffer goes where its host time says, counted from `start`. Tracks with the same `start` therefore stay
/// aligned, even when a device change interrupts one of them.
final class TrackWriter: Sendable {
    private struct State {
        var file: AVAudioFile?
        var converter: AVAudioConverter?
        var frames: AVAudioFramePosition = 0
        var peak: Float = 0
        var error: (any Error)?
    }

    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)!
    /// Buffers normally arrive with a little jitter; only a longer hole is a real gap.
    private static let gapTolerance = 0.1

    private let start: UInt64
    private let state: Mutex<State>

    init(url: URL, start: UInt64) throws {
        self.start = start
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Self.format.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        state = Mutex(State(file: file))
    }

    func append(_ buffer: AVAudioPCMBuffer, hostTime: UInt64) {
        nonisolated(unsafe) let buffer = buffer  // Only used inside this call.
        state.withLock { state in
            guard state.file != nil, state.error == nil, buffer.frameLength > 0 else { return }
            do {
                let elapsed = hostTime > start ? AVAudioTime.seconds(forHostTime: hostTime - start) : 0
                let gap = elapsed - Double(state.frames) / Self.format.sampleRate
                if gap > Self.gapTolerance { try Self.writeSilence(gap, to: &state) }
                try Self.write(try Self.converted(buffer, with: &state), to: &state)
            } catch {
                state.error = error
            }
        }
    }

    /// Closes the file and reports what it holds, or throws the first write error.
    func finish() throws -> TrackSummary {
        try state.withLock { state in
            state.file = nil
            if let error = state.error { throw error }
            return TrackSummary(duration: Double(state.frames) / Self.format.sampleRate, peak: state.peak)
        }
    }

    private static func converted(_ buffer: AVAudioPCMBuffer, with state: inout State) throws -> AVAudioPCMBuffer {
        if buffer.format == format { return buffer }
        if state.converter?.inputFormat != buffer.format {
            guard let converter = AVAudioConverter(from: buffer.format, to: format) else { throw CaptureError.unsupportedFormat }
            // Audio interfaces with many inputs have no standard way down to mono; use the first input.
            if buffer.format.channelCount > 2 { converter.channelMap = [0] }
            state.converter = converter
        }
        let ratio = format.sampleRate / buffer.format.sampleRate
        guard let converter = state.converter,
            let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
        else { throw CaptureError.unsupportedFormat }

        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        if let error { throw error }
        return output
    }

    private static func writeSilence(_ seconds: Double, to state: inout State) throws {
        var remaining = AVAudioFrameCount(seconds * format.sampleRate)
        while remaining > 0 {
            let count = min(remaining, 48_000)
            guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
            silence.frameLength = count
            silence.floatChannelData![0].update(repeating: 0, count: Int(count))
            try write(silence, to: &state)
            remaining -= count
        }
    }

    private static func write(_ buffer: AVAudioPCMBuffer, to state: inout State) throws {
        guard buffer.frameLength > 0 else { return }
        try state.file?.write(from: buffer)
        state.frames += AVAudioFramePosition(buffer.frameLength)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        state.peak = samples.reduce(state.peak) { max($0, abs($1)) }
    }
}

public struct TrackSummary: Sendable {
    public let duration: Double
    /// Loudest sample, 0...1. Exactly 0 usually means macOS withheld the audio because permission is missing.
    public let peak: Float
}
