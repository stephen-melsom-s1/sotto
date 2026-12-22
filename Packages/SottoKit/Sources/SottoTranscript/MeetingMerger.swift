import Foundation

/// Combines the two tracks of a recorded meeting: the user's microphone and everyone else.
public enum MeetingMerger {
    public static let me = "Me"

    public static func segments(microphone: [Word], system: [Word], turns: [SpeakerTurn]) -> [Segment] {
        let mine = removingEcho(from: microphone, of: system)
        // Built per track, so someone talking over a sentence doesn't chop it into pieces.
        let ownSegments = SegmentBuilder.segments(words: mine).map { Segment(speaker: me, words: $0.words) }
        return (ownSegments + SegmentBuilder.segments(words: system, turns: turns)).sorted { $0.start < $1.start }
    }

    /// Without headphones the microphone also hears the other people. Drops what it repeats from the system track.
    static func removingEcho(from microphone: [Word], of system: [Word]) -> [Word] {
        guard !system.isEmpty else { return microphone }
        return utterances(in: microphone).flatMap { utterance -> [Word] in
            let from = utterance[0].start - tolerance, to = utterance[utterance.count - 1].end + tolerance
            let nearby = system.filter { $0.end >= from && $0.start <= to }
            let echoed = matches(of: utterance, in: nearby)
            // The echo is quieter, so some of its words come out wrong; mostly-echo means all echo.
            if Double(echoed.count) >= 0.6 * Double(utterance.count) { return [] }
            // Someone talking right before or after an echo: drop only the echoed run.
            return utterance.indices.filter { !isInRun($0, of: echoed) }.map { utterance[$0] }
        }
    }

    /// How far apart the same word can be on the two tracks.
    private static let tolerance = 0.75

    private static func utterances(in words: [Word]) -> [[Word]] {
        words.reduce(into: [[Word]]()) { result, word in
            if let previous = result.last?.last, word.start - previous.end < 0.6 {
                result[result.count - 1].append(word)
            } else {
                result.append([word])
            }
        }
    }

    /// Indices of words that also occur in `other`, in the same order and at about the same time.
    private static func matches(of words: [Word], in other: [Word]) -> Set<Int> {
        var found = Set<Int>()
        var next = 0
        for (index, word) in words.enumerated() {
            let key = normalized(word.text)
            let match = other[next...].firstIndex {
                abs($0.start - word.start) <= tolerance && normalized($0.text) == key
            }
            if let match {
                found.insert(index)
                next = match + 1
            }
        }
        return found
    }

    /// Single shared words like "the" are chance; three in a row are an echo.
    private static func isInRun(_ index: Int, of matches: Set<Int>) -> Bool {
        (index - 2...index).contains { start in (start...start + 2).allSatisfy(matches.contains) }
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
