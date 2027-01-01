import Postbox
import TelegramCore

extension LockedChats {
    private static let coveredNamespace: MessageId.Namespace = 1003
    private static let coveredVersion: UInt32 = 1 << 29
    public static let coveredText = "xxxxx xxxxxxxx xxx xxxxxx"

    static func owner(of message: Message, _ chats: Set<PeerId>) -> PeerId? {
        let source = message.id.peerId.isReplies ? message.sourceReference?.messageId.peerId : nil
        return [message.id.peerId, source].compactMap { $0 }.first(where: chats.contains)
    }

    public static func chats(of message: Message) -> Set<PeerId> {
        let source = message.id.peerId.isReplies ? message.sourceReference?.messageId.peerId : nil
        return Set([message.id.peerId, source].compactMap { $0 })
    }

    public static func holds(_ message: Message, _ chats: Set<PeerId>) -> Bool {
        return owner(of: message, chats) != nil
    }

    public static func isCovered(_ message: Message) -> Bool {
        return message.id.namespace == coveredNamespace
    }

    public static func covered(_ message: Message) -> Message {
        return covered(chat: message.id.peerId, timestamp: message.timestamp, peer: message.peers[message.id.peerId])
    }

    public static func covered(chat: PeerId, timestamp: Int32, peer: Peer?) -> Message {
        return madeUp(chat: chat, timestamp: timestamp, peer: peer, namespace: coveredNamespace, text: coveredText, attributes: [TextEntitiesMessageAttribute(entities: [spoiler])])
    }

    static func madeUp(chat: PeerId, timestamp: Int32, peer: Peer?, namespace: MessageId.Namespace, text: String, attributes: [MessageAttribute] = []) -> Message {
        var peers = SimpleDictionary<PeerId, Peer>()
        if let peer { peers[chat] = peer }
        return Message(
            stableId: 0,
            stableVersion: 0,
            id: MessageId(peerId: chat, namespace: namespace, id: 1),
            globallyUniqueId: nil,
            groupingKey: nil,
            groupInfo: nil,
            threadId: nil,
            timestamp: timestamp,
            flags: [.Incoming],
            tags: [],
            globalTags: [],
            localTags: [],
            customTags: [],
            forwardInfo: nil,
            author: nil,
            text: text,
            attributes: attributes,
            media: [],
            peers: peers,
            associatedMessages: SimpleDictionary(),
            associatedMessageIds: [],
            associatedMedia: [:],
            associatedThreadInfo: nil,
            associatedStories: [:]
        )
    }

    public static var coveredQuote: EngineMessageReplyQuote {
        return EngineMessageReplyQuote(text: coveredText, offset: nil, entities: [spoiler], media: nil)
    }

    private static let spoiler = MessageTextEntity(range: 0 ..< coveredText.utf16.count, type: .Spoiler)

    public static func quoted(_ chat: PeerId, _ message: Message?, timestamp: Int32) -> Message {
        return covered(chat: chat, timestamp: timestamp, peer: nil).withUpdatedAuthor(message?.peers[chat])
    }

    public static func cover(_ view: MessageHistoryView, _ closed: Set<PeerId>) -> MessageHistoryView {
        return cover(view.entries, closed).map { MessageHistoryView(base: view, entries: $0) } ?? view
    }

    public static func cover(_ entries: [MessageHistoryEntry], _ closed: Set<PeerId>) -> [MessageHistoryEntry]? {
        var isChanged = false
        let shown = entries.compactMap { entry -> MessageHistoryEntry? in
            let message = holds(entry.message, closed) ? nil : coverQuotes(entry.message, closed)
            if message === entry.message { return entry }
            isChanged = true
            return message.map { MessageHistoryEntry(message: $0, isRead: entry.isRead, location: entry.location, monthLocation: entry.monthLocation, attributes: entry.attributes) }
        }
        return isChanged ? shown : nil
    }

    public static func coverQuotes(_ message: Message, _ closed: Set<PeerId>) -> Message {
        let reply = message.attributes.lazy.compactMap { $0 as? ReplyMessageAttribute }.first { closed.contains($0.messageId.peerId) }
        let quote = message.attributes.lazy.compactMap { $0 as? QuotedReplyMessageAttribute }.first { reply != nil || $0.peerId.map(closed.contains) == true }
        guard reply != nil || quote != nil else { return message }
        var associated = message.associatedMessages
        if let id = reply?.messageId, let known = associated[id] {
            associated[id] = quoted(id.peerId, known, timestamp: message.timestamp)
        }
        let attributes = message.attributes.map { attribute -> MessageAttribute in
            if let reply, attribute === reply {
                return ReplyMessageAttribute(messageId: reply.messageId, threadMessageId: reply.threadMessageId, quote: nil, isQuote: false, innerSubject: nil)
            }
            if let quote, attribute === quote {
                return QuotedReplyMessageAttribute(peerId: reply?.messageId.peerId ?? quote.peerId, authorName: nil, quote: coveredQuote, isQuote: quote.isQuote)
            }
            return attribute
        }
        return Message(stableId: message.stableId, stableVersion: message.stableVersion ^ coveredVersion, id: message.id, globallyUniqueId: message.globallyUniqueId, groupingKey: message.groupingKey, groupInfo: message.groupInfo, threadId: message.threadId, timestamp: message.timestamp, flags: message.flags, tags: message.tags, globalTags: message.globalTags, localTags: message.localTags, customTags: message.customTags, forwardInfo: message.forwardInfo, author: message.author, text: message.text, attributes: attributes, media: message.media, peers: message.peers, associatedMessages: associated, associatedMessageIds: message.associatedMessageIds, associatedMedia: message.associatedMedia, associatedThreadInfo: message.associatedThreadInfo, associatedStories: message.associatedStories)
    }
}
