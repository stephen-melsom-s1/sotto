import Foundation

/// Carries word timings over to edited text.
public enum Retiming {
    /// Unchanged words keep their times. New ones share the gap between their neighbours.
    public static func words(for text: String, from old: [Word]) -> [Word] {
        let texts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = old.first, let last = old.last else {
            return texts.map { Word(text: $0, start: 0, end: 0) }
        }

        var removed = Set<Int>(), inserted = Set<Int>()
        for change in texts.difference(from: old.map(\.text)) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var kept = old.indices.filter { !removed.contains($0) }.makeIterator()
        let matches: [Word?] = texts.indices.map { inserted.contains($0) ? nil : kept.next().map { old[$0] } }

        var result: [Word] = []
        var index = 0
        while index < texts.count {
            if let match = matches[index] {
                result.append(match)
                index += 1
                continue
            }
            let runEnd = matches[index...].firstIndex { $0 != nil } ?? texts.count
            let start = result.last?.end ?? first.start
            let end = max(start, runEnd < texts.count ? matches[runEnd]!.start : last.end)
            let step = (end - start) / Double(runEnd - index)
            for offset in 0..<(runEnd - index) {
                let wordStart = start + step * Double(offset)
                result.append(Word(text: texts[index + offset], start: wordStart, end: wordStart + step))
            }
            index = runEnd
        }
        return result
    }
}
