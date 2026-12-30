#if DEBUG
import AppKit
import HiddenChats
import Postbox
import TelegramContext
import TelegramCore

public enum LockedRowsCheck {
    private static let secrets = ["meet me", "Carol Sender", "half written", "Secret Topic", "Hidden Child", "chatlist-preview", "icon.chatListRead", "icon.chatListSent"]

    public static func run(_ context: any AccountContextProtocol) -> String {
        let locked = Set(chats.map(\.id) + [child.id])
        let open = found(list, context), covered = found(LockedChats.cover(list, locked), context)
        let missed = secrets.filter { secret in !open.contains { $0.hasSuffix(secret) } }
        return "rows \(list.items.count + 1), texts seen in open rows \(open.count), never seen \(missed), leaks \(covered)"
    }

    public static func search(_ context: any AccountContextProtocol) -> String {
        let locked = Set(chats.map(\.id)), other = user(9_020, "Bob"), topic = list.items[8]
        let names = chats.enumerated().map { ChatListSearchEntry.localPeer(RenderedPeer(peer: $0.element), $0.offset, nil, .none, true, false, nil) }
        let results = names + [.topic(topic, 5, .none, true, false), .separator(text: "Messages", index: 100, state: .none)] + (chats + [other]).enumerated().map { ChatListSearchEntry.message(message($0.element, isOutgoing: false)._asMessage(), "meet", nil, nil, 101 + $0.offset) }
        let shown = { (closed: Set<PeerId>) -> (rows: Int, names: Int, texts: Int) in
            let entries = filterHiddenSearchEntries(results, visibility: .unfiltered, closed: closed, query: "meet")
            var names = "", texts = ""
            for row in ChatListSearchLoomResults.prepare(entries, context: context, target: .common(.root)) { dump(row.fields, to: &names) }
            dump(entries, to: &texts)
            return (entries.count, chats.filter { names.contains(($0 as? TelegramUser)?.firstName ?? $0.debugDisplayTitle) }.count, ["Secret Topic", "meet me"].map { texts.components(separatedBy: $0).count - 1 }.reduce(0, +))
        }
        return "search open \(shown([])) closed \(shown(locked))"
    }

    private static func id(_ namespace: PeerId.Namespace, _ value: Int64) -> PeerId {
        return PeerId(namespace: namespace, id: PeerId.Id._internalFromInt64Value(value))
    }

    private static func user(_ value: Int64, _ name: String) -> TelegramUser {
        return TelegramUser(id: id(Namespaces.Peer.CloudUser, value), accessHash: nil, firstName: name, lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    }

    private static func channel(_ value: Int64, _ title: String, _ info: TelegramChannelInfo, _ flags: TelegramChannelFlags = []) -> TelegramChannel {
        return TelegramChannel(id: id(Namespaces.Peer.CloudChannel, value), accessHash: nil, title: title, username: nil, photo: [], creationDate: 0, version: 0, participationStatus: .member, info: info, flags: flags, restrictionInfo: nil, adminRights: nil, bannedRights: nil, defaultBannedRights: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, emojiStatus: nil, approximateBoostLevel: nil, subscriptionUntilDate: nil, verificationIconFileId: nil, sendPaidMessageStars: nil, linkedMonoforumId: nil)
    }

    private static let sender = user(9_001, "Carol Sender")
    private static let child = channel(9_002, "Hidden Child", .group(.init(flags: [])))
    private static let community = TelegramCommunity(id: id(Namespaces.Peer.CloudChannel, 9_003), accessHash: nil, title: "Community", photo: [], creationDate: 0, participationStatus: .member, flags: [], collapsedInDialogs: nil, adminRights: nil, defaultBannedRights: nil)
    public static let chats: [Peer] = [
        user(9_010, "Alice"),
        TelegramGroup(id: id(Namespaces.Peer.CloudGroup, 9_011), title: "Group", photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: nil, creationDate: 0, version: 1),
        channel(9_012, "Forum", .group(.init(flags: [])), [.isForum]),
        channel(9_013, "Channel", .broadcast(.init(flags: []))),
    ]

    private static func message(_ chat: Peer, isOutgoing: Bool) -> EngineMessage {
        let photo = TelegramMediaImage(imageId: MediaId(namespace: 0, id: 9), representations: [.init(dimensions: PixelDimensions(width: 90, height: 90), resource: LocalFileMediaResource(fileId: 9), progressiveSizes: [], immediateThumbnailData: nil)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
        return EngineMessage(Message(stableId: 1, stableVersion: 1, id: MessageId(peerId: chat.id, namespace: Namespaces.Message.Cloud, id: 5), globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: 1_700_000_000, flags: isOutgoing ? [] : [.Incoming], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil, author: sender, text: "meet me at nine", attributes: [], media: [photo], peers: SimpleDictionary([chat.id: chat, sender.id: sender]), associatedMessages: SimpleDictionary(), associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:]))
    }

    private static func item(_ chat: Peer, _ message: EngineMessage, read: Int32, draft: String? = nil, topics: [EngineChatList.ForumTopicData] = []) -> EngineChatList.Item {
        let state = CombinedPeerReadState(states: [(Namespaces.Message.Cloud, .idBased(maxIncomingReadId: 1, maxOutgoingReadId: read, maxKnownId: 5, count: 3, markedUnread: false))])
        return EngineChatList.Item(id: .chatList(chat.id), index: .chatList(ChatListIndex(pinningIndex: nil, messageIndex: MessageIndex(id: message.id, timestamp: message.timestamp))), messages: [message], readCounters: EnginePeerReadCounters(state: state, isMuted: false), isMuted: false, draft: draft.map { .init(text: $0, entities: []) }, threadData: nil, renderedPeer: EngineRenderedPeer(RenderedPeer(peerId: chat.id, peers: SimpleDictionary([chat.id: chat]), associatedMedia: [:])), presence: nil, hasUnseenMentions: true, hasUnseenReactions: true, hasUnseenPollVotes: true, forumTopicData: topics.first, topForumTopicItems: topics, hasFailed: false, isContact: true, autoremoveTimeout: 60, storyStats: nil, displayAsTopicList: false, isPremiumRequiredToMessage: false, mediaDraftContentType: nil)
    }

    private static var list: EngineChatList {
        var items = chats.flatMap { chat -> [EngineChatList.Item] in
            let isForum = (chat as? TelegramChannel)?.flags.contains(.isForum) == true
            let topic = EngineChatList.ForumTopicData(id: 4, title: "Secret Topic", iconFileId: nil, iconColor: 0, maxOutgoingReadMessageId: MessageId(peerId: chat.id, namespace: 0, id: 1), isUnread: true, threadPeer: nil)
            return [
                item(chat, message(chat, isOutgoing: false), read: 1, topics: isForum ? [topic] : []),
                item(chat, message(chat, isOutgoing: true), read: 1),
                item(chat, message(chat, isOutgoing: true), read: 5),
                item(chat, message(chat, isOutgoing: false), read: 1, draft: "half written draft"),
            ]
        }
        items.append(item(community, message(child, isOutgoing: false), read: 1))
        let archived = EngineChatList.GroupItem(id: .archive, topMessage: message(chats[0], isOutgoing: false), items: [.init(peer: items[0].renderedPeer, isUnread: true)], unreadCount: 1)
        return EngineChatList(items: items, groupItems: [archived], additionalItems: [], hasEarlier: false, hasLater: false, isLoading: false)
    }

    private static func found(_ list: EngineChatList, _ context: any AccountContextProtocol) -> [String] {
        var result = [String]()
        for (index, item) in list.items.enumerated() {
            let isCovered = LockedChats.isCovered(item)
            let entry = UIChatListEntry.chat(item, [], nil, filter: .allChats, generalStatus: nil, selectedForum: nil, appearMode: .normal, hideContent: false, folders: nil, communityCategories: [:], canPreviewChat: true, assistantReply: false)
            var text = ""
            let record = ChatListLoomRows.record(entry, key: "row", groupId: .root, context: context, width: 300)
            record.map { dump($0, to: &text) } ?? result.append("no record \(index)")
            result += secrets.filter(text.contains).map { "\(index) \($0)" }
            guard isCovered else { continue }
            guard case let .record(fields)? = record, case let .spans(spans)? = fields["text"], spans.rich.runs.count == 1, spans.rich.runs[0].spoiler else {
                result.append("no dust \(index)")
                continue
            }
        }
        for group in list.groupItems {
            let row = ChatListRowItem(NSMakeSize(300, 70), context: context, stableId: .groupId(group.id), pinnedType: .none, groupId: group.id, groupItems: group.items, messages: group.topMessage.map { [$0._asMessage()] } ?? [], unreadCount: group.unreadCount)
            var text = ""
            ChatListLoomRows.archiveRecord(.group(0, group, false, .normal, .normal, false, nil), key: "archive", item: row, width: 300, context: context).map { dump($0, to: &text) } ?? result.append("no archive record")
            result += secrets.filter(text.contains).map { "archive \($0)" }
        }
        return result
    }
}
#endif
