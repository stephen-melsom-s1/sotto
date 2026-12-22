import AVFoundation
import Synchronization

/// Appends audio to a CAF file, which stays readable if the app dies while recording.
final class TrackWriter: Sendable {
    private struct State: ~Copyable {
        var file: AVAudioFile?
        var frames: AVAudioFramePosition = 0
        var peak: Float = 0
        var error: (any Error)?
    }

    private let state: Mutex<State>

    init(url: URL, format: AVAudioFormat) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
        ]
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        state = Mutex(State(file: file))
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let peak = Self.peak(of: buffer)
        let frames = AVAudioFramePosition(buffer.frameLength)
        nonisolated(unsafe) let buffer = buffer  // Only used inside this call.
        state.withLock { state in
            guard let file = state.file, state.error == nil else { return }
            do {
                try file.write(from: buffer)
                state.frames += frames
                state.peak = max(state.peak, peak)
            } catch {
                state.error = error
            }
        }
    }

    /// Closes the file and reports what it holds, or throws the first write error.
    func finish(sampleRate: Double) throws -> TrackSummary {
        try state.withLock { state in
            state.file = nil
            if let error = state.error { throw error }
            return TrackSummary(duration: Double(state.frames) / sampleRate, peak: state.peak)
        }
    }

    private static func peak(of buffer: AVAudioPCMBuffer) -> Float {
        guard let channels = buffer.floatChannelData else { return 0 }
        let samplesPerPlane = Int(buffer.frameLength) * buffer.stride
        let planes = buffer.format.isInterleaved ? 1 : Int(buffer.format.channelCount)
        return (0..<planes).reduce(0) { peak, plane in
            UnsafeBufferPointer(start: channels[plane], count: samplesPerPlane).reduce(peak) { max($0, abs($1)) }
        }
    }
}

public struct TrackSummary: Sendable {
    public let duration: Double
    /// Loudest sample, 0...1. Exactly 0 usually means macOS withheld the audio because permission is missing.
    public let peak: Float
}
