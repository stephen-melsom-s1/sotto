import Foundation
import SottoTranscript
import Testing

@testable import SottoStore

struct TranscriptStoreTests {
    private let store: TranscriptStore

    init() throws {
        store = try TranscriptStore(path: URL.temporaryDirectory.appending(path: "sotto-tests/\(UUID()).db").path)
    }

    private func words(_ text: String, at start: Double = 0) -> [Word] {
        text.split(separator: " ").enumerated().map {
            Word(text: String($1), start: start + Double($0), end: start + Double($0) + 0.5)
        }
    }

    private func finished(_ title: String, _ segments: [Segment]) throws -> Int64 {
        let id = try #require(try store.add(Transcript(title: title, source: .file, audioPath: "/a.wav")).id)
        try store.finish(id, duration: 60, segments: segments)
        return id
    }

    @Test func namesSpeakersInOrderOfAppearance() throws {
        let id = try finished("Call", [
            Segment(speaker: "S2", words: words("hello")), Segment(speaker: "Me", words: words("hi", at: 2)),
            Segment(speaker: "S1", words: words("hey", at: 4)), Segment(speaker: "S2", words: words("so", at: 6)),
        ])
        let detail = try #require(try store.fetchDetail(of: id))
        #expect(detail.exportSegments.map(\.speaker) == ["Speaker 1", "Me", "Speaker 2", "Speaker 1"])
        #expect(detail.transcript.status == .done)
    }

    @Test func searchesTitlesAndTextAndFollowsEdits() throws {
        let id = try finished("Standup", [Segment(speaker: nil, words: words("the quarterly budget"))])
        _ = try finished("100% plan", [])
        #expect(try store.fetchTranscripts(matching: "budg").map(\.id) == [id])
        #expect(try store.fetchTranscripts(matching: "stand").map(\.id) == [id])
        #expect(try store.fetchTranscripts(matching: "0%").map(\.title) == ["100% plan"])
        #expect(try store.fetchTranscripts(matching: "\"' (").isEmpty)
        #expect(try store.fetchTranscripts(matching: " ").count == 2)

        let segment = try #require(try store.fetchDetail(of: id)?.segments.first?.id)
        try store.setText("the quarterly forecast", ofSegment: segment)
        #expect(try store.fetchTranscripts(matching: "budget").isEmpty)
        #expect(try store.fetchTranscripts(matching: "forecast").count == 1)
        try store.delete(id)
        #expect(try store.fetchTranscripts(matching: "forecast").isEmpty)
    }

    @Test func removingTheFirstWordsMovesTheStart() throws {
        let id = try finished("A", [Segment(speaker: nil, words: words("so well hello there", at: 10))])
        let segment = try #require(try store.fetchDetail(of: id)?.segments.first?.id)
        try store.setText("hello there", ofSegment: segment)
        #expect(try store.fetchDetail(of: id)?.segments.first?.start == 12)
    }

    @Test func emptyTextDeletesTheSegment() throws {
        let id = try finished("A", [Segment(speaker: nil, words: words("noise"))])
        let segment = try #require(try store.fetchDetail(of: id)?.segments.first?.id)
        try store.setText("  ", ofSegment: segment)
        #expect(try store.fetchDetail(of: id)?.segments.isEmpty == true)
    }

    @Test func worksThroughTheQueueInOrder() throws {
        let first = try store.add(Transcript(title: "1", source: .file, audioPath: "/1"))
        let second = try store.add(Transcript(title: "2", source: .file, audioPath: "/2"))
        #expect(try store.startNext()?.id == first.id)
        try store.fail(first.id!, error: "broken")
        #expect(try store.startNext()?.id == second.id)
        #expect(try store.startNext() == nil)
        try store.enqueue(first.id!)
        let retried = try store.startNext()
        #expect(retried?.id == first.id && retried?.error == nil)
    }

    @Test func recoversInterruptedWork() throws {
        try store.add(Transcript(title: "call", source: .meeting, status: .recording, audioPath: "/s", microphonePath: "/m"))
        #expect(try store.startNext() == nil)
        try store.recoverInterrupted()
        #expect(try store.startNext()?.title == "call")
    }

    @Test func retranscribingReplacesTheOldResult() throws {
        let id = try finished("A", [Segment(speaker: "S1", words: words("old"))])
        try store.finish(id, duration: 5, segments: [Segment(speaker: "S9", words: words("new"))])
        let detail = try #require(try store.fetchDetail(of: id))
        #expect(detail.segments.map(\.text) == ["new"] && detail.speakers.map(\.name) == ["Speaker 1"])
    }

    @Test func finishingADeletedTranscriptDoesNothing() throws {
        let id = try finished("A", [])
        try store.delete(id)
        try store.finish(id, duration: 1, segments: [Segment(speaker: nil, words: words("x"))])
        #expect(try store.fetchDetail(of: id) == nil)
    }
}
