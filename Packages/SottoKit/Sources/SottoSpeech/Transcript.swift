import Foundation

/// A transcribed word. Times are seconds from the start of the audio.
public struct Word: Codable, Sendable, Equatable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

/// A stretch of audio in which one speaker talks. Turns of different speakers may overlap.
public struct SpeakerTurn: Sendable, Equatable {
    public var speaker: String
    public var start: Double
    public var end: Double

    public init(speaker: String, start: Double, end: Double) {
        self.speaker = speaker
        self.start = start
        self.end = end
    }
}

/// Consecutive words by one speaker, short enough to show as a paragraph.
public struct Segment: Codable, Sendable, Equatable {
    public var speaker: String?
    public var words: [Word]

    public init(speaker: String?, words: [Word]) {
        self.speaker = speaker
        self.words = words
    }

    public var start: Double { words.first?.start ?? 0 }
    public var end: Double { words.last?.end ?? 0 }
    public var text: String { words.map(\.text).joined(separator: " ") }
}
