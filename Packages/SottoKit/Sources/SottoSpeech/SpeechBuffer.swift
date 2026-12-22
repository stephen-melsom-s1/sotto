import AVFoundation
import FluidAudio
import Synchronization

/// Collects microphone audio in memory, for transcribing while it is still coming in.
public final class SpeechBuffer: Sendable {
    /// Audio at one sample rate; a new run starts if the microphone changes.
    private struct Run {
        var rate: Double
        var samples: [Float]
    }

    private let runs = Mutex<[Run]>([])

    public init() {}

    public func append(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        // The first channel. Interleaved audio has the others in between.
        let samples = (0..<Int(buffer.frameLength)).map { channels[0][$0 * buffer.stride] }
        let rate = buffer.format.sampleRate
        runs.withLock { runs in
            if runs.last?.rate == rate {
                runs[runs.count - 1].samples += samples
            } else {
                runs.append(Run(rate: rate, samples: samples))
            }
        }
    }

    /// Everything so far, as 16 kHz mono.
    public func samples() throws -> [Float] {
        try runs.withLock { $0 }.flatMap { try AudioConverter().resample($0.samples, from: $0.rate) }
    }
}
