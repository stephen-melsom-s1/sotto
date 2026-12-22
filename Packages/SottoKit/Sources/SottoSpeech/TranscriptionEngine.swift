import FluidAudio
import Foundation
import SottoTranscript

/// Turns recordings into segments. The models download on first use.
public struct TranscriptionEngine: Sendable {
    public struct Result: Sendable {
        public var duration: Double
        public var segments: [Segment]
    }

    private let transcriber = Transcriber()
    private let diarizer = Diarizer()

    public init() {}

    /// Loads the models. `progress` goes from 0 to 1 while they download.
    public func prepare(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        // The speech model is most of the download.
        try await transcriber.prepare { progress($0 * 0.9) }
        try await diarizer.prepare { progress(0.9 + $0 * 0.1) }
    }

    @concurrent public func transcribe(file: URL) async throws -> Result {
        let samples = try AudioDecoder.samples(of: file)
        async let words = transcriber.words(in: samples)
        async let turns = diarizer.turns(in: samples)
        return Result(duration: duration(samples), segments: SegmentBuilder.segments(words: try await words, turns: try await turns))
    }

    @concurrent public func transcribeMeeting(microphone: URL, system: URL) async throws -> Result {
        let mine = try AudioDecoder.samples(of: microphone)
        let others = try AudioDecoder.samples(of: system)
        async let turns = diarizer.turns(in: others)
        let myWords = try await transcriber.words(in: mine)
        let otherWords = try await transcriber.words(in: others)
        return Result(
            duration: max(duration(mine), duration(others)),
            segments: MeetingMerger.segments(microphone: myWords, system: otherWords, turns: try await turns))
    }

    private func duration(_ samples: [Float]) -> Double { Double(samples.count) / Double(AudioDecoder.sampleRate) }
}
