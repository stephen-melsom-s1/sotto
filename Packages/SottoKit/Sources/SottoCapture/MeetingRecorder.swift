import AVFoundation

/// Records the microphone and the system audio as two aligned tracks.
@MainActor
public final class MeetingRecorder {
    public struct Summary: Sendable {
        public let microphone: TrackSummary
        public let system: TrackSummary
    }

    private let microphoneWriter: TrackWriter
    private let microphone: Microphone
    private let system: SystemAudioRecorder

    /// Starts recording. Ask for microphone access first.
    public init(microphoneURL: URL, systemURL: URL) throws {
        let start = mach_absolute_time()
        let writer = try TrackWriter(url: microphoneURL, start: start)
        microphoneWriter = writer
        system = try SystemAudioRecorder(url: systemURL, start: start)
        do {
            microphone = try Microphone { writer.append($0, hostTime: $1) }
        } catch {
            _ = try? system.stop()
            throw error
        }
    }

    public func stop() throws -> Summary {
        microphone.stop()
        let system = Result { try self.system.stop() }
        return Summary(microphone: try microphoneWriter.finish(), system: try system.get())
    }
}
