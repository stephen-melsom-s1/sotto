import Foundation
import SottoSpeech
import SottoTranscript

let usage = "usage: sotto-cli transcribe <file> [--no-speakers] [--sequential] [--json]\n"

func log(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }

func timed<T: Sendable>(_ label: String, _ work: @Sendable () async throws -> T) async rethrows -> T {
    let start = ContinuousClock.now
    let result = try await work()
    log("\(label): \((ContinuousClock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 2))))")
    return result
}

func timestamp(_ seconds: Double) -> String {
    let s = Int(seconds)
    return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}

let arguments = Array(CommandLine.arguments.dropFirst())
let flags = Set(arguments.filter { $0.hasPrefix("--") })
let positional = arguments.filter { !$0.hasPrefix("--") }
guard positional.count == 2, positional[0] == "transcribe", flags.isSubset(of: ["--no-speakers", "--sequential", "--json"]) else {
    log(usage)
    exit(64)
}

do {
    let url = URL(fileURLWithPath: positional[1])
    let samples = try await timed("decode") { try AudioDecoder.samples(of: url) }
    log("audio: \(timestamp(Double(samples.count) / Double(AudioDecoder.sampleRate)))")

    let transcriber = Transcriber()
    let diarizer = Diarizer()
    let wantsSpeakers = !flags.contains("--no-speakers")
    try await timed("load speech model") { try await transcriber.prepare() }
    if wantsSpeakers { try await timed("load speaker models") { try await diarizer.prepare() } }

    @Sendable func transcribe() async throws -> [Word] {
        try await timed("transcribe") { try await transcriber.words(in: samples) }
    }
    @Sendable func diarize() async throws -> [SpeakerTurn] {
        guard wantsSpeakers else { return [] }
        return try await timed("diarize") { try await diarizer.turns(in: samples) }
    }

    let words: [Word]
    let turns: [SpeakerTurn]
    if flags.contains("--sequential") {
        words = try await transcribe()
        turns = try await diarize()
    } else {
        async let pendingWords = transcribe()
        async let pendingTurns = diarize()
        (words, turns) = try await (pendingWords, pendingTurns)
    }
    let segments = SegmentBuilder.segments(words: words, turns: turns)
    if flags.contains("--json") {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        print(String(decoding: try encoder.encode(segments), as: UTF8.self))
    } else {
        for segment in segments {
            let speaker = segment.speaker.map { "\($0): " } ?? ""
            print("[\(timestamp(segment.start))] \(speaker)\(segment.text)")
        }
    }
} catch {
    log("error: \(error.localizedDescription)")
    exit(1)
}
