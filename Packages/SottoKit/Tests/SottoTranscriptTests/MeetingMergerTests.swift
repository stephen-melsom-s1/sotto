import Testing

@testable import SottoTranscript

struct MeetingMergerTests {
    private func words(_ text: String, at start: Double) -> [Word] {
        text.split(separator: " ").enumerated().map {
            Word(text: String($1), start: start + Double($0) * 0.3, end: start + Double($0) * 0.3 + 0.2)
        }
    }

    @Test func dropsAnEchoEvenWhenSomeWordsDiffer() {
        let system = words("So the release is planned for next Tuesday.", at: 10)
        let echo = words("so the release was planned for next Tuesday", at: 10.2)
        #expect(MeetingMerger.removingEcho(from: echo, of: system).isEmpty)
    }

    @Test func keepsWhatTheUserSaysOverSomeoneElse() {
        let system = words("So the release is planned for next Tuesday.", at: 10)
        let mine = words("Wait the date is wrong I think", at: 10.5)
        #expect(MeetingMerger.removingEcho(from: mine, of: system) == mine)
    }

    @Test func keepsTheSameWordsSaidLater() {
        let mine = words("planned for next Tuesday", at: 20)
        #expect(MeetingMerger.removingEcho(from: mine, of: words("planned for next Tuesday", at: 10)) == mine)
    }

    @Test func dropsOnlyTheEchoedPartOfAnUtterance() {
        let system = words("is that right", at: 10)
        let mine = words("is that right yes I believe so and I checked", at: 10)
        #expect(MeetingMerger.removingEcho(from: mine, of: system).map(\.text).joined(separator: " ") == "yes I believe so and I checked")
    }

    @Test func interleavesTracksInOrder() {
        let result = MeetingMerger.segments(
            microphone: words("Hello everyone", at: 0) + words("Great", at: 20), system: words("Hi there", at: 5),
            turns: [SpeakerTurn(speaker: "S1", start: 5, end: 6)])
        #expect(result.map(\.speaker) == ["Me", "S1", "Me"])
    }
}

@Test(arguments: [
    ("Um, so I think uh we should go.", "So I think we should go."),
    ("I was, um.", "I was."),
    ("Done. Uh, next one", "Done. Next one"),
    ("The umbrella is here", "The umbrella is here"),
    ("Um", ""),
    ("Go to the ER with 10mm bolts", "Go to the ER with 10mm bolts"),
])
func removesFillerWords(input: String, expected: String) {
    #expect(FillerWords.removed(from: input) == expected)
}
