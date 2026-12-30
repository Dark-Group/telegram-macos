import Foundation

public struct ArchiveEvent: Equatable {
    public struct Position: Comparable {
        public var noticedAt: Int64
        public var version: Int64

        public static func < (lhs: Position, rhs: Position) -> Bool {
            return (lhs.noticedAt, lhs.version) < (rhs.noticedAt, rhs.version)
        }
    }

    public struct Content: Equatable {
        public var text: String
        public var media: [ArchivedMedia]

        public init(text: String, media: [ArchivedMedia]) {
            self.text = text
            self.media = media
        }

        public func isSame(as other: Content) -> Bool {
            return text == other.text && media.count == other.media.count && zip(media, other.media).allSatisfy { $0.isSame(as: $1) }
        }
    }

    public enum Outcome: Equatable {
        case deleted
        case missing
        case edited(Content)
        case gone
    }

    public var position: Position
    public var message: ArchivedMessage
    public var next: Content?
    public var deletion: ArchiveStore.Deletion?
    public var isImportant: Bool

    public func outcome(stored: Content?) -> Outcome? {
        if let next { return .edited(next) }
        if let stored {
            let cameBack = deletion != nil && stored.isSame(as: Content(text: message.text, media: message.media))
            return cameBack ? nil : .edited(stored)
        }
        guard let deletion else { return .gone }
        return deletion.wasFoundMissing ? .missing : .deleted
    }
}

public struct ArchiveEntry: Equatable {
    public var event: ArchiveEvent
    public var outcome: ArchiveEvent.Outcome

    public init(event: ArchiveEvent, outcome: ArchiveEvent.Outcome) {
        self.event = event
        self.outcome = outcome
    }

    public var isDeletion: Bool {
        return outcome == .deleted || outcome == .missing
    }
}

public struct ArchiveSearch {
    private static let apostrophes: Set<Character> = ["'", "\u{2bb}", "\u{2bc}", "\u{2018}", "\u{2019}", "`", "\u{b4}"]
    private let words: [String]

    public init(_ query: String) {
        words = Self.simplified(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    public func matches(_ event: ArchiveEvent) -> Bool {
        guard !words.isEmpty else { return true }
        let message = event.message
        let names = (message.media + (event.next?.media ?? [])).compactMap(\.name)
        let text = Self.simplified(([message.chatTitle, message.authorName, message.text, event.next?.text ?? ""] + names).joined(separator: "\n"))
        return words.allSatisfy { text.contains($0) }
    }

    private static func simplified(_ text: String) -> String {
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { !apostrophes.contains($0) }
    }
}

public struct ArchiveRequest: Equatable {
    public enum Kind: String {
        case all, deleted, edited
    }

    public var chat: Int64?
    public var kind: Kind
    public var query: String
    public var after: ArchiveEvent.Position?
    public var count: Int

    public init(chat: Int64? = nil, kind: Kind = .all, query: String = "", after: ArchiveEvent.Position? = nil, count: Int = 100) {
        self.chat = chat
        self.kind = kind
        self.query = query
        self.after = after
        self.count = count
    }

    public func includes(_ entry: ArchiveEntry) -> Bool {
        switch kind {
        case .all: return true
        case .deleted: return entry.isDeletion
        case .edited: return !entry.isDeletion
        }
    }
}

public struct ArchivePage: Equatable {
    public var entries: [ArchiveEntry]
    public var next: ArchiveEvent.Position?

    public init(entries: [ArchiveEntry] = [], next: ArchiveEvent.Position? = nil) {
        self.entries = entries
        self.next = next
    }

    public mutating func renew(with newest: ArchivePage) -> [Int] {
        guard let end = newest.next, let first = entries.first, first.event.position >= end else {
            self = newest
            return []
        }
        let known = Set(newest.entries.map(\.event.position.version))
        let kept = entries.indices.filter { entries[$0].event.position < end && !known.contains(entries[$0].event.position.version) }
        self = ArchivePage(entries: newest.entries + kept.map { entries[$0] }, next: kept.isEmpty ? end : next)
        return kept
    }
}
