import Testing

@testable import SottoTranscript

struct SegmentBuilderTests {
    private func words(_ texts: String..., from start: Double = 0) -> [Word] {
        texts.enumerated().map { Word(text: $1, start: start + Double($0), end: start + Double($0) + 0.5) }
    }

    @Test func splitsWhenTheSpeakerChanges() {
        let result = SegmentBuilder.segments(
            words: words("Hello", "there.", "Hi", "back."),
            turns: [SpeakerTurn(speaker: "A", start: 0, end: 1.8), SpeakerTurn(speaker: "B", start: 1.9, end: 4)])
        #expect(result.map(\.speaker) == ["A", "B"])
        #expect(result.map(\.text) == ["Hello there.", "Hi back."])
    }

    @Test func splitsAtAPause() {
        #expect(SegmentBuilder.segments(words: words("One") + words("two", from: 5)).count == 2)
    }

    @Test func splitsLongSpeechOnlyAtASentenceEnd() {
        var long = (0..<30).map { Word(text: "w", start: Double($0), end: Double($0) + 0.5) }
        long[10].text = "early."
        long[24].text = "late."
        #expect(SegmentBuilder.segments(words: long).map(\.words.count) == [25, 5])
    }

    @Test func noTurnsMeansNoSpeaker() {
        #expect(SegmentBuilder.segments(words: words("Hi")).first?.speaker == nil)
        #expect(SegmentBuilder.segments(words: []).isEmpty)
    }

    @Test func overlappingTurnsPickTheLargestOverlap() {
        let turns = [SpeakerTurn(speaker: "A", start: 0, end: 1.1), SpeakerTurn(speaker: "B", start: 1, end: 3)]
        #expect(SegmentBuilder.speaker(for: Word(text: "x", start: 1, end: 1.5), in: turns) == "B")
    }

    @Test func aWordOutsideEveryTurnGoesToTheNearest() {
        let turns = [SpeakerTurn(speaker: "A", start: 0, end: 1), SpeakerTurn(speaker: "B", start: 5, end: 6)]
        #expect(SegmentBuilder.speaker(for: Word(text: "x", start: 4, end: 4.5), in: turns) == "B")
        #expect(SegmentBuilder.speaker(for: Word(text: "x", start: 1.2, end: 1.5), in: turns) == "A")
    }
}
