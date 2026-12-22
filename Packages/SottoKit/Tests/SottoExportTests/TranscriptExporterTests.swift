import SottoTranscript
import Testing

@testable import SottoExport

struct TranscriptExporterTests {
    private let segments = [
        Segment(speaker: "Ana", words: [Word(text: "Hello", start: 0.5, end: 0.9), Word(text: "you.", start: 1, end: 1.4)]),
        Segment(speaker: nil, words: [Word(text: "A<B&C", start: 3661.25, end: 3661.5)]),
    ]

    @Test func srt() {
        #expect(TranscriptExporter.export(title: "T", segments: segments, as: .srt) == """
            1
            00:00:00,500 --> 00:00:01,900
            Hello you.

            2
            01:01:01,250 --> 01:01:02,000
            A<B&C

            """)
    }

    @Test func vttEscapesMarkup() {
        let vtt = TranscriptExporter.export(title: "T", segments: segments, as: .vtt)
        #expect(vtt.hasPrefix("WEBVTT\n\n00:00:00.500 --> 00:00:01.900\nHello you.\n"))
        #expect(vtt.contains("A&lt;B&amp;C"))
    }

    @Test func textAndMarkdown() {
        #expect(TranscriptExporter.export(title: "T", segments: segments, as: .txt) == "Ana: Hello you.\n\nA<B&C\n")
        #expect(TranscriptExporter.export(title: "T", segments: segments, as: .md).hasPrefix("# T\n\n**Ana** `0:00`\n\nHello you.\n"))
        #expect(TranscriptExporter.prompt(segments: segments) == "[0:00] Ana: Hello you.\n[1:01:01] A<B&C")
    }

    @Test func longSegmentsSplitIntoReadableCuesThatDoNotOverlap() {
        let words = (0..<100).map { Word(text: "word\($0)", start: Double($0) * 0.3, end: Double($0) * 0.3 + 0.1) }
        let cues = TranscriptExporter.cues([Segment(speaker: nil, words: words)])
        #expect(cues.count > 5)
        #expect(cues.allSatisfy { $0.text.count <= 84 && $0.end - $0.start <= 7 })
        #expect(zip(cues, cues.dropFirst()).allSatisfy { $0.end <= $1.start })
        #expect(cues.map(\.text).joined(separator: " ").split(separator: " ").count == 100)
    }
}
