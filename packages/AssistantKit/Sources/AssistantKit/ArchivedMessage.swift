import Foundation

public struct ArchivedMedia: Codable, Equatable {
    public enum Kind: String, Codable {
        case photo, video, roundVideo, voice, music, gif, sticker, file, contact, location, poll, checklist, story, other
    }

    public var kind: Kind
    public var name: String?

    public init(kind: Kind, name: String? = nil) {
        self.kind = kind
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case kind = "k"
        case name = "n"
    }
}

public struct ArchivedMessage: Equatable {
    public struct ID: Hashable {
        public var account: Int64
        public var chat: Int64
        public var message: Int32

        public init(account: Int64, chat: Int64, message: Int32) {
            self.account = account
            self.chat = chat
            self.message = message
        }
    }

    public var id: ID
    public var thread: Int64?
    public var album: Int64?
    public var author: Int64?
    public var authorName: String
    public var chatTitle: String
    public var isIncoming: Bool
    public var sentAt: Int32
    public var editedAt: Int32?
    public var text: String
    public var media: [ArchivedMedia]

    public init(id: ID, thread: Int64? = nil, album: Int64? = nil, author: Int64? = nil, authorName: String = "", chatTitle: String = "", isIncoming: Bool, sentAt: Int32, editedAt: Int32? = nil, text: String, media: [ArchivedMedia] = []) {
        self.id = id
        self.thread = thread
        self.album = album
        self.author = author
        self.authorName = authorName
        self.chatTitle = chatTitle
        self.isIncoming = isIncoming
        self.sentAt = sentAt
        self.editedAt = editedAt
        self.text = text
        self.media = media
    }
}

public enum ArchiveChange: Equatable {
    case edited
    case deleted
    case missing
}
