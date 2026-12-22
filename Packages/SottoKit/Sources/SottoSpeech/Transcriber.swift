import FluidAudio
import Foundation
import SottoTranscript

/// Speech to text with Parakeet Unified (English). Models download on first use.
public actor Transcriber {
    private let manager = UnifiedAsrManager()

    public init() {}

    private var isLoaded = false

    /// The model writes a word down only once it has heard enough of it.
    private static let delay = 0.24

    public func prepare(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard !isLoaded else { return }
        try await manager.loadModels(progressHandler: { progress($0.fractionCompleted) })
        isLoaded = true
    }

    /// `samples` are 16 kHz mono.
    public func words(in samples: [Float]) async throws -> [Word] {
        guard samples.count >= Self.minimumSamples else { return [] }
        try await prepare()
        let result = try await manager.transcribeWithTimings(samples)
        return buildWordTimings(from: result.tokenTimings).map {
            Word(text: $0.word, start: max(0, $0.startTime - Self.delay), end: max(0, $0.endTime - Self.delay))
        }
    }

    /// Too short to hold a word.
    private static let minimumSamples = AudioDecoder.sampleRate / 10
}

/// Works out who speaks when. Models download on first use.
public actor Diarizer {
    private var models: OfflineDiarizerModels?

    public init() {}

    public func prepare(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        _ = try await loadedModels(progress: progress)
    }

    /// `samples` are 16 kHz mono.
    public func turns(in samples: [Float]) async throws -> [SpeakerTurn] {
        // The manager isn't Sendable, so each run gets its own. The models it shares are.
        let manager = OfflineDiarizerManager()
        manager.initialize(models: try await loadedModels())
        do {
            return try await manager.process(audio: samples).segments.map {
                SpeakerTurn(speaker: $0.speakerId, start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
            }
        } catch OfflineDiarizationError.noSpeechDetected {
            return []
        }
    }

    private func loadedModels(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> OfflineDiarizerModels {
        if let models { return models }
        let loaded = try await OfflineDiarizerModels.load(progressHandler: { progress($0.fractionCompleted) })
        models = loaded
        return loaded
    }
}
