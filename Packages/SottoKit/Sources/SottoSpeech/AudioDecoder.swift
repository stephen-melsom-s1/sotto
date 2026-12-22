import FluidAudio
import Foundation

public enum AudioDecodingError: LocalizedError {
    case unreadable(String)
    case ffmpegMissing(String)
    case ffmpegFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let path): "There is no readable file at \(path)"
        case .ffmpegMissing(let file): "\(file) needs ffmpeg to open. Install it with: brew install ffmpeg"
        case .ffmpegFailed(let message): "ffmpeg could not read the file: \(message)"
        }
    }
}

/// Reads any audio or video file as the 16 kHz mono samples the models expect.
public enum AudioDecoder {
    public static let sampleRate = 16_000

    public static func samples(of url: URL) throws -> [Float] {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw AudioDecodingError.unreadable(url.path)
        }
        do {
            return try AudioConverter().resampleAudioFile(url)
        } catch {
            // Not a format Core Audio opens (mkv, some ogg/opus).
            return try ffmpegSamples(of: url)
        }
    }

    static func ffmpegSamples(of url: URL) throws -> [Float] {
        // Apps launched from Finder don't inherit the shell's PATH.
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        guard let ffmpeg = candidates.first(where: FileManager.default.isExecutableFile) else {
            throw AudioDecodingError.ffmpegMissing(url.lastPathComponent)
        }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("sotto-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: output) }

        let process = Process()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = [
            "-nostdin", "-v", "error", "-i", url.path, "-vn", "-ac", "1", "-ar", String(sampleRate), output.path,
        ]
        process.standardError = errors
        try process.run()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw AudioDecodingError.ffmpegFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return try AudioConverter().resampleAudioFile(output)
    }
}
