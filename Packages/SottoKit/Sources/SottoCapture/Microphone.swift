import AVFoundation

/// The default microphone. Keeps going when the user switches to another one.
@MainActor
public final class Microphone {
    public typealias Handler = @Sendable (_ buffer: AVAudioPCMBuffer, _ hostTime: UInt64) -> Void

    private var engine = AVAudioEngine()
    private let handler: Handler
    private var observer: (any NSObjectProtocol)?

    /// Asks for permission the first time.
    public static func requestAccess() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw CaptureError.microphoneDenied }
    }

    /// Starts listening. `handler` runs on an audio thread.
    public init(handler: @escaping Handler) throws {
        self.handler = handler
        try start()
    }

    public func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func start() throws {
        // A new engine each time: one that lost its device can keep the old format.
        engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noMicrophone }
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable [handler] buffer, time in
            handler(buffer, time.hostTime)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        }
        try engine.start()
    }

    private func restart(attempts: Int = 5) {
        guard observer != nil else { return }
        stop()
        do {
            try start()
        } catch {
            // The new device may need a moment. Until then this track is silent.
            stop()
            guard attempts > 1 else { return }
            observer = NSObject()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.restart(attempts: attempts - 1)
            }
        }
    }
}
