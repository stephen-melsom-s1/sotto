import AVFoundation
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
        case .ffmpegFailed(let message):
            // The last line is the summary; the rest is for people debugging ffmpeg.
            "This file has no audio Sotto can read. (\(message.split(separator: "\n").last ?? "ffmpeg failed"))"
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
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("sotto-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: output) }
        try ffmpeg(url, to: output, options: ["-ac", "1", "-ar", String(sampleRate)])
        return try AudioConverter().resampleAudioFile(output)
    }

    /// Whether macOS can play the file itself.
    public static func isPlayable(_ url: URL) async throws -> Bool {
        let asset = AVURLAsset(url: url)
        guard let playable = try? await asset.load(.isPlayable), playable else { return false }
        return try await !asset.loadTracks(withMediaType: .audio).isEmpty
    }

    /// Makes a playable .m4a of the file's audio.
    @concurrent public static func convert(_ url: URL, to output: URL) async throws {
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ffmpeg(url, to: output, options: ["-c:a", "aac"])
    }

    private static func ffmpeg(_ input: URL, to output: URL, options: [String]) throws {
        // Apps launched from Finder don't inherit the shell's PATH.
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        guard let executable = candidates.first(where: FileManager.default.isExecutableFile) else {
            throw AudioDecodingError.ffmpegMissing(input.lastPathComponent)
        }
        let process = Process()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-nostdin", "-v", "error", "-y", "-i", input.path, "-vn"] + options + [output.path]
        process.standardError = errors
        try process.run()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw AudioDecodingError.ffmpegFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
