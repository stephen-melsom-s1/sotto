import Foundation

public enum FillerWords {
    private static let fillers: Set = ["um", "umm", "uh", "uhh", "uhm", "er", "erm", "hmm", "mm", "mmm"]

    /// Drops "um", "uh" and the like, passing on a capital letter or sentence end they carried.
    public static func removed(from text: String) -> String {
        var result: [String] = []
        var capitalizeNext = false
        for word in text.split(whereSeparator: \.isWhitespace).map(String.init) {
            let bare = word.trimmingCharacters(in: .punctuationCharacters)
            // "ER" and "10mm" are not fillers.
            guard fillers.contains(bare.lowercased()), bare != bare.uppercased() else {
                result.append(capitalizeNext ? word.prefix(1).uppercased() + word.dropFirst() : word)
                capitalizeNext = false
                continue
            }
            let startsSentence = result.last.map { ".?!".contains($0.last!) } ?? true
            if startsSentence {
                capitalizeNext = true
            } else if let mark = word.last, ".?!".contains(mark) {
                let previous = result.removeLast()
                result.append((previous.last == "," ? String(previous.dropLast()) : previous) + String(mark))
            }
        }
        return result.joined(separator: " ")
    }
}
