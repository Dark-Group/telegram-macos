public struct ArchiveCandidate {
    public enum Chat {
        case person, group, supergroup, channel, secret, savedMessages, unknown
    }

    public struct Content: Equatable {
        public var text: String
        public var mediaIds: [String]

        public init(text: String, mediaIds: [String]) {
            self.text = text
            self.mediaIds = mediaIds
        }
    }

    public var message: ArchivedMessage
    public var chat: Chat
    public var isRegular = true
    public var isService = false
    public var isExpiring = false
    public var isInAutoDeleteChat = false
    public var isCopyProtected = false
    public var isInHiddenChat = false
    public var areChatSettingsUnknown = false
    public var isChatNotChosen = false
    public var content: Content
    public var replacement: Content?

    public init(message: ArchivedMessage, chat: Chat, content: Content, replacement: Content? = nil) {
        self.message = message
        self.chat = chat
        self.content = content
        self.replacement = replacement
    }
}

public enum ArchiveSkip: String, CaseIterable {
    case notRegular, service, secretChat, channel, savedMessages, unknownChat, expiring, autoDeleteChat, copyProtected, hiddenChat, notChosen, unknownSettings, ownEdit, sameContent
}

extension ArchiveCandidate {
    public var skip: ArchiveSkip? {
        switch chat {
        case .secret: return .secretChat
        case .channel: return .channel
        case .savedMessages: return .savedMessages
        case .unknown: return .unknownChat
        case .person, .group, .supergroup: break
        }
        if !isRegular { return .notRegular }
        if isService { return .service }
        if isExpiring { return .expiring }
        if isInAutoDeleteChat { return .autoDeleteChat }
        if isCopyProtected { return .copyProtected }
        if isInHiddenChat { return .hiddenChat }
        if isChatNotChosen { return .notChosen }
        if let replacement {
            if !message.isIncoming { return .ownEdit }
            if replacement == content { return .sameContent }
        }
        if areChatSettingsUnknown { return .unknownSettings }
        return nil
    }
}
