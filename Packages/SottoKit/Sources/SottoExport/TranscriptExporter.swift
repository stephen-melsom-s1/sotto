import Foundation
import SottoTranscript

public enum ExportFormat: String, CaseIterable, Sendable, Identifiable {
    case txt, md, srt, vtt

    public var id: Self { self }

    public var name: String {
        switch self {
        case .txt: "Plain Text"
        case .md: "Markdown"
        case .srt: "SubRip Subtitles"
        case .vtt: "WebVTT Subtitles"
        }
    }
}

public enum TranscriptExporter {
    public static func export(title: String, segments: [Segment], as format: ExportFormat) -> String {
        switch format {
        case .txt:
            segments.map { ($0.speaker.map { "\($0): " } ?? "") + $0.text }.joined(separator: "\n\n") + "\n"
        case .md:
            "# \(title)\n\n"
                + segments.map { segment in
                    let speaker = segment.speaker.map { "**\($0)** " } ?? ""
                    return "\(speaker)`\(clock(segment.start))`\n\n\(segment.text)\n"
                }.joined(separator: "\n")
        case .srt:
            cues(segments).enumerated().map { index, cue in
                "\(index + 1)\n\(time(cue.start, ",")) --> \(time(cue.end, ","))\n\(cue.text)\n"
            }.joined(separator: "\n")
        case .vtt:
            "WEBVTT\n\n"
                + cues(segments).map { cue in
                    // "&" and "<" start markup in WebVTT.
                    let text = cue.text.replacing("&", with: "&amp;").replacing("<", with: "&lt;")
                    return "\(time(cue.start, ".")) --> \(time(cue.end, "."))\n\(text)\n"
                }.joined(separator: "\n")
        }
    }

    /// What an AI model reads: one line per segment, with times and speakers.
    public static func prompt(segments: [Segment]) -> String {
        segments.map { "[\(clock($0.start))] " + ($0.speaker.map { "\($0): " } ?? "") + $0.text }.joined(separator: "\n")
    }

    /// h:mm:ss, or m:ss under an hour.
    public static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    struct Cue: Equatable {
        var start: Double
        var end: Double
        var text: String
    }

    /// Two lines of 42 characters is the usual subtitle limit.
    private static let cueLength = 84
    private static let cueDuration = 6.0

    static func cues(_ segments: [Segment]) -> [Cue] {
        var cues: [Cue] = []
        for segment in segments {
            var words: [Word] = []
            func flush() {
                guard let first = words.first, let last = words.last else { return }
                // Word times mark the start of a word, so leave a little time to finish saying and reading it.
                cues.append(Cue(start: first.start, end: max(last.end, first.start) + 0.5, text: words.map(\.text).joined(separator: " ")))
                words = []
            }
            for word in segment.words {
                if let first = words.first, let last = words.last {
                    let length = words.reduce(0) { $0 + $1.text.count + 1 } + word.text.count
                    let sentenceEnded = ".?!".contains(last.text.last ?? " ")
                    if length > cueLength || word.end - first.start > cueDuration || (sentenceEnded && length > cueLength / 2) {
                        flush()
                    }
                }
                words.append(word)
            }
            flush()
        }
        // Players show overlapping cues on top of each other.
        for index in cues.indices.dropLast() where cues[index].end > cues[index + 1].start {
            cues[index].end = max(cues[index].start + 0.1, cues[index + 1].start)
        }
        return cues
    }

    private static func time(_ seconds: Double, _ separator: String) -> String {
        let ms = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%02d:%02d:%02d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60) + separator
            + String(format: "%03d", ms % 1000)
    }
}
