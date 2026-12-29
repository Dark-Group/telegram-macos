public enum ArchiveDiff {
    public struct Part: Equatable {
        public var text: String
        public var isChanged: Bool

        public init(_ text: String, isChanged: Bool) {
            self.text = text
            self.isChanged = isChanged
        }
    }

    private static let mostComparisons = 250_000

    public static func compare(_ before: String, _ after: String) -> (before: [Part], after: [Part]) {
        let old = tokens(before)
        let new = tokens(after)
        let head = zip(old, new).prefix { $0 == $1 }.count
        let tail = zip(old.dropFirst(head).reversed(), new.dropFirst(head).reversed()).prefix { $0 == $1 }.count
        let oldMiddle = head ..< old.count - tail
        let newMiddle = head ..< new.count - tail
        var removed = Set(oldMiddle)
        var inserted = Set(newMiddle)
        if #available(macOS 10.15, *), oldMiddle.count * newMiddle.count <= mostComparisons {
            let changes = Array(new[newMiddle]).difference(from: Array(old[oldMiddle]))
            removed = Set(changes.removals.map { $0.position + head })
            inserted = Set(changes.insertions.map { $0.position + head })
        }
        return (parts(old, removed), parts(new, inserted))
    }

    private static func tokens(_ text: String) -> [Substring] {
        var tokens = [Substring]()
        var start = text.startIndex
        while start < text.endIndex {
            let isWord = isWordCharacter(text[start])
            let isSpace = text[start].isWhitespace
            let next = text.index(after: start)
            let end = isWord || isSpace ? text[next...].firstIndex { isWord ? !isWordCharacter($0) : !$0.isWhitespace } ?? text.endIndex : next
            tokens.append(text[start ..< end])
            start = end
        }
        return tokens
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        return character.isLetter || character.isNumber
    }

    private static func parts(_ tokens: [Substring], _ changed: Set<Int>) -> [Part] {
        var parts = [Part]()
        for (index, token) in tokens.enumerated() {
            let joinsChanges = token.allSatisfy(\.isWhitespace) && changed.contains(index - 1) && changed.contains(index + 1)
            let isChanged = changed.contains(index) || joinsChanges
            if parts.last?.isChanged == isChanged {
                parts[parts.count - 1].text += token
            } else {
                parts.append(Part(String(token), isChanged: isChanged))
            }
        }
        return parts
    }
}

@available(macOS 10.15, *)
private extension CollectionDifference.Change {
    var position: Int {
        switch self {
        case let .insert(offset, _, _), let .remove(offset, _, _): return offset
        }
    }
}
