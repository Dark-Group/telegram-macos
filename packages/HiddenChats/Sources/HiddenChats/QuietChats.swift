import Foundation
import Postbox
import ProtectedChats
import SwiftSignalKit
import TelegramCore

public enum QuietChats {
    public typealias Level = QuietChatsSettings.Level

    public static let settingsKey = applicationSpecificPreferencesKey(1004)
    public static var newMessages: () -> String = { "" }

    private static let namespace: MessageId.Namespace = 1004
    private static let known = Atomic(value: QuietChatsSettings())
    private static let watching = MetaDisposable()

    public static func start() {
        watching.set(settings.start())
    }

    public static var current: QuietChatsSettings {
        return known.with { $0 }
    }

    public static var settings: Signal<QuietChatsSettings, NoError> {
        guard let accountManager = HiddenChatsStorage.accountManager else { return .single(QuietChatsSettings()) }
        return accountManager.sharedData(keys: [settingsKey]) |> map { $0.entries[settingsKey]?.get(QuietChatsSettings.self) ?? QuietChatsSettings() } |> distinctUntilChanged |> beforeNext { _ = known.swap($0) }
    }

    public static func change(_ change: @escaping (inout QuietChatsSettings) -> Void) {
        _ = HiddenChatsStorage.accountManager?.transaction { transaction in
            transaction.updateSharedData(settingsKey) { entry in
                var settings = entry?.get(QuietChatsSettings.self) ?? QuietChatsSettings()
                change(&settings)
                return PreferencesEntry(settings)
            }
        }.start()
    }

    public static func chats(of account: PeerId, _ level: Level) -> Signal<Set<PeerId>, NoError> {
        return settings |> map { Set($0.chats(of: account.toInt64(), level).map { PeerId($0) }) } |> distinctUntilChanged
    }

    public static func isQuiet(_ chat: PeerId, of account: PeerId) -> Bool {
        return current.level(of: chat.toInt64(), account: account.toInt64()) != nil
    }

    public static func isSilent(_ chat: PeerId, of account: PeerId) -> Bool {
        return current.level(of: chat.toInt64(), account: account.toInt64()) == .showsNothing
    }

    public static func levels(for peer: Peer, account: PeerId) -> [Level] {
        guard peer.id != account, !(peer is TelegramCommunity), !peer.id.isTelegramNotifications, !peer.id.isRepliesOrVerificationCodes else { return [] }
        return isReadable(peer) ? Level.allCases : [.showsNothing]
    }

    private static func isReadable(_ peer: Peer) -> Bool {
        switch peer {
        case is TelegramGroup: return true
        case let channel as TelegramChannel: return !channel.isMonoForum
        case let user as TelegramUser: return user.botInfo != nil
        default: return false
        }
    }

    public static func followMovedGroups(_ account: Account) -> Signal<Never, NoError> {
        let id = account.peerId.toInt64()
        let groups = settings |> map { settings in Level.allCases.flatMap { settings.chosen(of: id, $0) }.map { PeerId($0) }.filter { $0.namespace == Namespaces.Peer.CloudGroup } } |> distinctUntilChanged
        return groups |> mapToSignal { groups -> Signal<[PeerId: PeerId], NoError> in
            guard !groups.isEmpty else { return .single([:]) }
            return account.postbox.combinedView(keys: groups.map { .basicPeer($0) }) |> map { view in
                Dictionary(uniqueKeysWithValues: groups.compactMap { group in (((view.views[.basicPeer(group)] as? BasicPeerView)?.peer as? TelegramGroup)?.migrationReference?.peerId).map { (group, $0) } })
            } |> distinctUntilChanged
        } |> beforeNext { moved in
            if !moved.isEmpty { change { settings in moved.forEach { settings.replace($0.key.toInt64(), with: $0.value.toInt64(), account: id) } } }
        } |> ignoreValues
    }
}

extension QuietChats {
    public static func isHushed(_ item: EngineChatList.Item) -> Bool {
        return item.messages.first.map { isHushed($0._asMessage()) } ?? false
    }

    public static func isHushed(_ message: Message) -> Bool {
        return message.id.namespace == namespace
    }

    public static func preview(_ account: PeerId, _ chat: PeerId, _ messages: [Message], _ counters: EnginePeerReadCounters) -> ([Message], EnginePeerReadCounters) {
        guard isSilent(chat, of: account), counters.count > 0 else { return (messages, counters) }
        let isCovered = messages.first.map(LockedChats.isCovered) ?? false
        return (isCovered ? messages : messages.first.map { [hushed(chat, $0.timestamp, nil)._asMessage()] } ?? [], dot)
    }

    private static var dot: EnginePeerReadCounters {
        var counters = EnginePeerReadCounters(incomingReadId: 0, outgoingReadId: 0, count: 0, markedUnread: true)
        counters.isMuted = true
        return counters
    }

    public static var showsArchiveTab: Signal<Bool, NoError> {
        return settings |> map(\.showsArchiveTab) |> distinctUntilChanged
    }

    public static func archivedUnread(_ account: Account) -> Signal<Int, NoError> {
        let hidden = HiddenChatsContext.context(for: account), all = UnreadMessageCountsItem.totalInGroup(Namespaces.PeerGroup.archive)
        let left = combineLatest(hidden.visibility, chats(of: account.peerId, .showsNothing)) |> map { HiddenChatsVisibility(hiddenPeerIds: $0.hiddenPeerIds.union($1), privatePeerIds: nil) } |> distinctUntilChanged |> mapToSignal(hidden.archivedHiddenState)
        let total = account.postbox.unreadMessageCountsView(items: [all]) |> map { view -> Int in
            for case let .totalInGroup(_, state) in view.entries { return state.absoluteCounters.values.reduce(0) { $0 + Int($1.chatCount) } }
            return 0
        }
        return combineLatest(total, left) |> map { max(0, $0 - $1.hiddenUnread) } |> distinctUntilChanged
    }

    public static func hushing(_ account: Account) -> Signal<(EngineChatList) -> EngineChatList, NoError> {
        return combineLatest(chats(of: account.peerId, .showsNothing), showsArchiveTab) |> mapToSignal { silent, _ in
            guard !silent.isEmpty else { return .single { $0 } }
            let hidden = HiddenChatsContext.context(for: account)
            let archived = hidden.visibility |> map { HiddenChatsVisibility(hiddenPeerIds: silent.subtracting($0.hiddenPeerIds), privatePeerIds: nil) } |> distinctUntilChanged |> mapToSignal(hidden.archivedHiddenState)
            return archived |> map { archived in { hush($0, silent, archivedUnread: archived.hiddenUnread) } }
        }
    }

    static func hush(_ list: EngineChatList, _ silent: Set<PeerId>, archivedUnread: Int) -> EngineChatList {
        let groups = list.groupItems.map { group -> EngineChatList.GroupItem in
            guard group.id == .archive else { return group }
            let isNew = { (chat: PeerId) in silent.contains(chat) && (archivedUnread > 0 || group.items.contains { $0.peer.peerId == chat && $0.isUnread }) }
            let top = group.topMessage.map { $0._asMessage() }
            return EngineChatList.GroupItem(
                id: group.id,
                topMessage: top.map { isNew($0.id.peerId) && !LockedChats.isCovered($0) ? hushed($0.id.peerId, $0.timestamp, $0.peers[$0.id.peerId]) : EngineMessage($0) },
                items: group.items.map { silent.contains($0.peer.peerId) ? .init(peer: $0.peer, isUnread: false) : $0 },
                unreadCount: max(0, group.unreadCount - archivedUnread)
            )
        }
        return EngineChatList(items: list.items.map { hush($0, silent) }, groupItems: groups, additionalItems: list.additionalItems, hasEarlier: list.hasEarlier, hasLater: list.hasLater, isLoading: list.isLoading)
    }

    private static func hushed(_ chat: PeerId, _ timestamp: Int32, _ peer: Peer?) -> EngineMessage {
        return EngineMessage(LockedChats.madeUp(chat: chat, timestamp: timestamp, peer: peer, namespace: namespace, text: newMessages()))
    }

    private static func hush(_ item: EngineChatList.Item, _ silent: Set<PeerId>) -> EngineChatList.Item {
        let chat = item.renderedPeer.peerId, isSilent = silent.contains(chat), top = item.messages.first
        let isNew = (item.readCounters?.count ?? 0) > 0
        guard isSilent ? isNew || item.hasUnseenReactions || item.hasUnseenPollVotes : isNew && top.map({ silent.contains($0.id.peerId) }) == true else { return item }
        var timestamp = top?.timestamp
        if timestamp == nil, case let .chatList(index) = item.index { timestamp = index.messageIndex.timestamp }
        let isCovered = LockedChats.isCovered(item), hides = isNew && !isCovered
        return EngineChatList.Item(
            id: item.id,
            index: item.index,
            messages: hides ? [hushed(top?.id.peerId ?? chat, timestamp ?? 0, nil)] : item.messages,
            readCounters: isSilent && isNew ? dot : item.readCounters,
            isMuted: item.isMuted,
            draft: hides ? nil : item.draft,
            threadData: item.threadData,
            renderedPeer: item.renderedPeer,
            presence: item.presence,
            hasUnseenMentions: item.hasUnseenMentions,
            hasUnseenReactions: item.hasUnseenReactions && !isSilent,
            hasUnseenPollVotes: item.hasUnseenPollVotes && !isSilent,
            forumTopicData: hides ? nil : item.forumTopicData,
            topForumTopicItems: hides ? [] : item.topForumTopicItems,
            hasFailed: item.hasFailed,
            isContact: item.isContact,
            autoremoveTimeout: item.autoremoveTimeout,
            storyStats: item.storyStats,
            displayAsTopicList: item.displayAsTopicList,
            isPremiumRequiredToMessage: item.isPremiumRequiredToMessage,
            mediaDraftContentType: hides ? nil : item.mediaDraftContentType,
            isSpam: item.isSpam
        )
    }
}
