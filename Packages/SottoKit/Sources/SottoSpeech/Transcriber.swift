import FluidAudio
import Foundation

/// Speech to text with Parakeet Unified (English). Models download on first use.
public actor Transcriber {
    private let manager = UnifiedAsrManager()

    public init() {}

    public func prepare() async throws {
        try await manager.loadModels()
    }

    /// `samples` are 16 kHz mono.
    public func words(in samples: [Float]) async throws -> [Word] {
        let result = try await manager.transcribeWithTimings(samples)
        return buildWordTimings(from: result.tokenTimings).map {
            Word(text: $0.word, start: $0.startTime, end: $0.endTime)
        }
    }
}

/// Works out who speaks when. Models download on first use.
public actor Diarizer {
    private var models: OfflineDiarizerModels?

    public init() {}

    public func prepare() async throws {
        _ = try await loadedModels()
    }

    /// `samples` are 16 kHz mono.
    public func turns(in samples: [Float]) async throws -> [SpeakerTurn] {
        // The manager isn't Sendable, so each run gets its own. The models it shares are.
        let manager = OfflineDiarizerManager()
        manager.initialize(models: try await loadedModels())
        return try await manager.process(audio: samples).segments.map {
            SpeakerTurn(speaker: $0.speakerId, start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
        }
    }

    private func loadedModels() async throws -> OfflineDiarizerModels {
        if let models { return models }
        let loaded = try await OfflineDiarizerModels.load()
        models = loaded
        return loaded
    }
}
