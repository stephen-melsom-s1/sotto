import Testing

@testable import SottoTranscript

struct RetimingTests {
    private let old = [
        Word(text: "The", start: 1, end: 1.2), Word(text: "quik", start: 2, end: 2.2), Word(text: "fox", start: 3, end: 3.2),
    ]

    @Test func unchangedTextKeepsItsTimes() {
        #expect(Retiming.words(for: " The quik\nfox ", from: old) == old)
    }

    @Test func aCorrectedWordFillsTheGapBetweenItsNeighbours() {
        let new = Retiming.words(for: "The very quick fox", from: old)
        #expect(new.map(\.text) == ["The", "very", "quick", "fox"])
        #expect(new[0] == old[0] && new[3] == old[2])
        #expect(abs(new[1].start - 1.2) < 0.001 && abs(new[2].end - 3) < 0.001)
        #expect(new[1].end == new[2].start)
    }

    @Test func deletingAndReplacingEverythingStaysInRange() {
        #expect(Retiming.words(for: "The fox", from: old) == [old[0], old[2]])
        #expect(Retiming.words(for: "  ", from: old).isEmpty)
        let new = Retiming.words(for: "Something else entirely now", from: old)
        #expect(new.first?.start == 1 && new.last!.end <= 3.2001)
        #expect(zip(new, new.dropFirst()).allSatisfy { $0.start <= $1.start })
    }
}
