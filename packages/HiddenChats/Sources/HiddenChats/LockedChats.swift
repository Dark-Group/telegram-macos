import Foundation
import Postbox
import ProtectedChats
import SwiftSignalKit
import TelegramCore

public final class LockedChats {
    public static let settingsKey = applicationSpecificPreferencesKey(1003)
    public static var holds: (_ context: AnyObject, _ chat: PeerId, _ showsPage: Bool, _ retry: @escaping () -> Void) -> Bool = { _, _, _, _ in false }
    public static var clicked: PeerId?

    static var hasPasscode: (AccountManager<TelegramAccountManagerTypes>) -> Signal<Bool, NoError> = { $0.accessChallengeData() |> map { $0.data.isLockable } |> distinctUntilChanged }
    private static let coveredNamespace: MessageId.Namespace = 1003
    public static let coveredText = "xxxxx xxxxxxxx xxx xxxxxx"

    private let promise = Promise<[PeerId: Set<PeerId>]>()
    private let loaded = Atomic<[PeerId: Set<PeerId>]?>(value: nil)

    init(userId: PeerId, postbox: Postbox, links: @escaping (Set<PeerId>) -> Signal<[PeerId: Set<PeerId>], NoError>) {
        guard let accountManager = HiddenChatsStorage.accountManager else {
            _ = loaded.swap([:])
            promise.set(.single([:]))
            return
        }
        let loaded = loaded
        promise.set(combineLatest(accountManager.sharedData(keys: [Self.settingsKey]), Self.hasPasscode(accountManager))
        |> map { view, hasPasscode -> Set<PeerId> in
            guard hasPasscode, let settings = view.entries[Self.settingsKey]?.get(ProtectedChatsSettings.self), settings.isOn else { return [] }
            return Set(settings.locked(of: userId.toInt64()).map { PeerId($0) })
        }
        |> distinctUntilChanged
        |> mapToSignal { chats -> Signal<[PeerId: Set<PeerId>], NoError> in
            guard !chats.isEmpty else { return .single([:]) }
            let key: PostboxViewKey = .associatedPeerIds(peerIds: chats)
            let secretChats = postbox.combinedView(keys: [key]) |> map { ($0.views[key] as? AssociatedPeerIdsView)?.associatedPeerIds ?? [:] }
            return combineLatest(secretChats, links(chats)) |> map { secretChats, links in
                Dictionary(uniqueKeysWithValues: chats.map { ($0, Set([$0]).union(secretChats[$0] ?? []).union(links[$0] ?? [])) })
            }
        }
        |> distinctUntilChanged
        |> beforeNext { _ = loaded.swap($0) })
    }

    public var value: Signal<Set<PeerId>, NoError> {
        return promise.get() |> map { Set($0.values.joined()) } |> distinctUntilChanged
    }

    public var current: Set<PeerId> {
        return loaded.with { Set(($0 ?? [:]).values.joined()) }
    }

    public func contains(_ chat: PeerId) -> Bool {
        return loaded.with { $0.map { $0.values.contains { $0.contains(chat) } } ?? true }
    }

    public func owners(of chat: PeerId) -> [PeerId] {
        return loaded.with { ($0 ?? [:]).filter { $0.value.contains(chat) }.map(\.key) }
    }

    public static func isCovered(_ item: EngineChatList.Item) -> Bool {
        return item.messages.first.map { $0.id.namespace == coveredNamespace } ?? false
    }

    public static func showsLock(_ item: EngineChatList.Item) -> Bool {
        return isCovered(item) && item.messages.first?.id.peerId == item.renderedPeer.peerId
    }

    public static func cover(_ list: EngineChatList, _ locked: Set<PeerId>) -> EngineChatList {
        guard !locked.isEmpty else { return list }
        let groups = list.groupItems.map { group -> EngineChatList.GroupItem in
            guard let message = group.topMessage, locked.contains(message.id.peerId) else { return group }
            return EngineChatList.GroupItem(id: group.id, topMessage: covered(chat: message.id.peerId, timestamp: message.timestamp, peer: message.enginePeers[message.id.peerId]), items: group.items, unreadCount: group.unreadCount)
        }
        return EngineChatList(items: list.items.map { cover($0, locked) }, groupItems: groups, additionalItems: list.additionalItems.map { .init(item: cover($0.item, locked), promoInfo: $0.promoInfo) }, hasEarlier: list.hasEarlier, hasLater: list.hasLater, isLoading: list.isLoading)
    }

    private static func cover(_ item: EngineChatList.Item, _ locked: Set<PeerId>) -> EngineChatList.Item {
        let chat = item.renderedPeer.peerId
        guard let source = locked.contains(chat) ? chat : item.messages.first(where: { locked.contains($0.id.peerId) })?.id.peerId else { return item }
        var timestamp = item.messages.first?.timestamp
        if timestamp == nil, case let .chatList(index) = item.index { timestamp = index.messageIndex.timestamp }
        return EngineChatList.Item(
            id: item.id,
            index: item.index,
            messages: [covered(chat: source, timestamp: timestamp ?? 0, peer: nil)],
            readCounters: item.readCounters,
            isMuted: item.isMuted,
            draft: nil,
            threadData: nil,
            renderedPeer: item.renderedPeer,
            presence: nil,
            hasUnseenMentions: false,
            hasUnseenReactions: false,
            hasUnseenPollVotes: false,
            forumTopicData: nil,
            topForumTopicItems: [],
            hasFailed: false,
            isContact: item.isContact,
            autoremoveTimeout: nil,
            storyStats: nil,
            displayAsTopicList: item.displayAsTopicList,
            isPremiumRequiredToMessage: item.isPremiumRequiredToMessage,
            mediaDraftContentType: nil,
            isSpam: item.isSpam
        )
    }

    private static func covered(chat: PeerId, timestamp: Int32, peer: EnginePeer?) -> EngineMessage {
        let spoiler = MessageTextEntity(range: 0 ..< coveredText.utf16.count, type: .Spoiler)
        return EngineMessage(
            stableId: 0,
            stableVersion: 0,
            id: MessageId(peerId: chat, namespace: coveredNamespace, id: 1),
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
            text: coveredText,
            attributes: [TextEntitiesMessageAttribute(entities: [spoiler])],
            media: [],
            peers: peer.map { [chat: $0] } ?? [:],
            associatedMessages: [:],
            associatedMessageIds: [],
            associatedMedia: [:],
            associatedThreadInfo: nil,
            associatedStories: [:]
        )
    }
}
