import Foundation

public enum CaptureError: LocalizedError {
    case coreAudio(String, OSStatus)
    case unsupportedFormat
    case noMicrophone
    case microphoneDenied

    public var errorDescription: String? {
        switch self {
        case .coreAudio(let step, let status): "Could not \(step) (Core Audio error \(status))"
        case .unsupportedFormat: "The audio device uses a format Sotto can't record"
        case .noMicrophone: "No microphone is available"
        case .microphoneDenied:
            "Sotto isn't allowed to use the microphone. Allow it in System Settings ▸ Privacy & Security ▸ Microphone."
        }
    }
}
