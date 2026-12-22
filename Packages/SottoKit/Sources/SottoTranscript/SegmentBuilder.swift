import Foundation

/// Combines words with speaker turns into segments.
public enum SegmentBuilder {
    /// A silence at least this long starts a new segment.
    static let pause = 1.5
    /// After this long, a segment ends at the next sentence end.
    static let targetDuration = 20.0

    public static func segments(words: [Word], turns: [SpeakerTurn] = []) -> [Segment] {
        let turns = turns.sorted { $0.start < $1.start }
        var segments: [Segment] = []
        for word in words {
            let speaker = speaker(for: word, in: turns)
            if let current = segments.last, let previous = current.words.last,
                current.speaker == speaker,
                word.start - previous.end < pause,
                !(previous.end - current.start >= targetDuration && endsSentence(previous.text))
            {
                segments[segments.count - 1].words.append(word)
            } else {
                segments.append(Segment(speaker: speaker, words: [word]))
            }
        }
        return segments
    }

    /// The speaker whose turn overlaps the word most, else the one whose turn is nearest. Nil without turns.
    static func speaker(for word: Word, in turns: [SpeakerTurn]) -> String? {
        var best: (speaker: String, overlap: Double)?
        for turn in turns {
            if turn.start > word.end, let best, best.overlap >= 0 { break }
            // Negative when they don't touch: the distance between them.
            let overlap = min(turn.end, word.end) - max(turn.start, word.start)
            if best == nil || overlap > best!.overlap { best = (turn.speaker, overlap) }
        }
        return best?.speaker
    }

    private static func endsSentence(_ text: String) -> Bool {
        text.last.map { ".?!".contains($0) } ?? false
    }
}
