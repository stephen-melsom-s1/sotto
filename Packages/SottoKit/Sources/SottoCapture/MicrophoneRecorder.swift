import AVFoundation

/// Records the default microphone.
public final class MicrophoneRecorder {
    private let engine = AVAudioEngine()
    private var writer: TrackWriter?
    private var sampleRate = 0.0

    public init() {}

    /// Asks for permission the first time.
    public static func requestAccess() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw CaptureError.microphoneDenied }
    }

    public func start(writingTo url: URL) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noMicrophone }
        let writer = try TrackWriter(url: url, format: format)
        self.writer = writer
        sampleRate = format.sampleRate
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in writer.append(buffer) }
        try engine.start()
    }

    public func stop() throws -> TrackSummary? {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        defer { writer = nil }
        return try writer?.finish(sampleRate: sampleRate)
    }
}
