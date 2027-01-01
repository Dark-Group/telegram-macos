import Foundation
import Postbox
import ProtectedChats
import SwiftSignalKit
import TelegramCore

public final class LockedChats {
    public static let settingsKey = applicationSpecificPreferencesKey(1003)
    public static var holds: (_ context: AnyObject, _ chat: PeerId, _ showsPage: Bool, _ retry: @escaping () -> Void) -> Bool = { _, _, _, _ in false }
    public static var holdsArchive: (_ context: AnyObject, _ retry: @escaping () -> Void) -> Bool = { _, _ in false }
    public static var clicked: PeerId?

    static var hasPasscode: (AccountManager<TelegramAccountManagerTypes>) -> Signal<Bool, NoError> = { $0.accessChallengeData() |> map { $0.data.isLockable } |> distinctUntilChanged }

    private static let openNow = Atomic(value: false)
    private static let openValue = ValuePromise(false, ignoreRepeated: true)

    public static var isOpen: Bool {
        get { return openNow.with { $0 } }
        set {
            _ = openNow.swap(newValue)
            openValue.set(newValue)
        }
    }

    public static var opened: Signal<Bool, NoError> {
        return openValue.get()
    }

    private let promise = Promise<[PeerId: Set<PeerId>]>()
    private let loaded = Atomic<[PeerId: Set<PeerId>]?>(value: nil)
    private let outPromise = Promise<Set<PeerId>>()
    private let outNow = Atomic<Set<PeerId>>(value: [])
    private let chosenNow = Atomic<Set<PeerId>>(value: [])
    private let nearPromise = Promise<Set<PeerId>>()
    private let nearNow = Atomic<Set<PeerId>>(value: [])
    private let archive: LockedArchive

    init(userId: PeerId, postbox: Postbox, links: @escaping (Set<PeerId>) -> Signal<[PeerId: Set<PeerId>], NoError>, near: @escaping (Set<PeerId>) -> Signal<Set<PeerId>, NoError> = { _ in .single([]) }) {
        let outNow = outNow, nearNow = nearNow
        archive = LockedArchive(userId: userId, postbox: postbox)
        defer {
            let settings = HiddenChatsStorage.accountManager.map { $0.sharedData(keys: [Self.settingsKey]) |> map { $0.entries[Self.settingsKey]?.get(ProtectedChatsSettings.self) } }
            outPromise.set((settings ?? .single(nil)) |> map { settings in
                Set((settings.flatMap { $0.isOn ? $0.chats(of: userId.toInt64()) : nil } ?? []).map { PeerId($0) })
            } |> distinctUntilChanged |> beforeNext { _ = outNow.swap($0) })
            nearPromise.set(combineLatest(promise.get(), outPromise.get()) |> map { $1.union($0.keys) } |> distinctUntilChanged |> mapToSignal(near) |> beforeNext { _ = nearNow.swap($0) })
        }
        guard let accountManager = HiddenChatsStorage.accountManager else {
            _ = loaded.swap([:])
            promise.set(.single([:]))
            return
        }
        let loaded = loaded, chosenNow = chosenNow
        promise.set(combineLatest(accountManager.sharedData(keys: [Self.settingsKey]), Self.hasPasscode(accountManager))
        |> map { view, hasPasscode -> Set<PeerId> in
            guard hasPasscode, let settings = view.entries[Self.settingsKey]?.get(ProtectedChatsSettings.self), settings.isOn else { return [] }
            return Set(settings.locked(of: userId.toInt64()).map { PeerId($0) })
        }
        |> distinctUntilChanged
        |> beforeNext { _ = chosenNow.swap($0) }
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
        return combineLatest(promise.get(), archive.value) |> map { Set($0.values.joined()).union($1.chats) } |> distinctUntilChanged
    }

    public var archiveLock: Signal<LockedArchive.Value, NoError> {
        return archive.value
    }

    public var currentArchive: LockedArchive.Value? {
        return archive.current
    }

    public var isArchiveClosed: Signal<Bool, NoError> {
        return combineLatest(archive.value, Self.opened) |> map { $0.isOn && !$1 } |> distinctUntilChanged
    }

    var out: Signal<Set<PeerId>, NoError> {
        return outPromise.get()
    }

    var currentOut: Set<PeerId> {
        return outNow.with { $0 }
    }

    var forPrograms: Signal<Set<PeerId>, NoError> {
        return combineLatest(value, outPromise.get(), nearPromise.get(), archive.value) |> map { $0.union($1).union($2).union($3.near) } |> distinctUntilChanged
    }

    var currentForPrograms: Set<PeerId> {
        return current.union(chosenNow.with { $0 }).union(currentOut).union(nearNow.with { $0 }).union(archive.current?.near ?? [])
    }

    public var closed: Signal<Set<PeerId>, NoError> {
        return combineLatest(value, Self.opened) |> map { $1 ? [] : $0 } |> distinctUntilChanged
    }

    public func isClosed(_ chat: PeerId) -> Bool {
        return !Self.isOpen && contains(chat)
    }

    public var current: Set<PeerId> {
        return loaded.with { Set(($0 ?? [:]).values.joined()) }.union(archive.current?.chats ?? [])
    }

    public func contains(_ chat: PeerId) -> Bool {
        guard let archive = archive.current, !archive.chats.contains(chat) else { return true }
        return loaded.with { $0.map { $0.values.contains { $0.contains(chat) } } ?? true }
    }

    public func owners(of chat: PeerId) -> [PeerId] {
        return loaded.with { ($0 ?? [:]).filter { $0.value.contains(chat) }.map(\.key) }
    }

    public static func isCovered(_ item: EngineChatList.Item) -> Bool {
        return item.messages.first.map { isCovered($0._asMessage()) } ?? false
    }

    public static func showsLock(_ item: EngineChatList.Item) -> Bool {
        return isCovered(item) && item.messages.first?.id.peerId == item.renderedPeer.peerId
    }

    public func cover(_ list: EngineChatList, _ locked: Set<PeerId>) -> EngineChatList {
        return Self.cover(list, locked, hidesArchive: archive.current?.isOn != false)
    }

    public static func cover(_ list: EngineChatList, _ locked: Set<PeerId>, hidesArchive: Bool = false) -> EngineChatList {
        guard !locked.isEmpty || hidesArchive else { return list }
        let groups = list.groupItems.map { group -> EngineChatList.GroupItem in
            if hidesArchive, group.id == .archive {
                return EngineChatList.GroupItem(id: group.id, topMessage: group.topMessage.map { EngineMessage(covered(chat: $0.id.peerId, timestamp: $0.timestamp, peer: nil)) }, items: [], unreadCount: group.unreadCount)
            }
            guard let message = group.topMessage, holds(message._asMessage(), locked) else { return group }
            return EngineChatList.GroupItem(id: group.id, topMessage: EngineMessage(covered(message._asMessage())), items: group.items, unreadCount: group.unreadCount)
        }
        return EngineChatList(items: list.items.map { cover($0, locked) }, groupItems: groups, additionalItems: list.additionalItems.map { .init(item: cover($0.item, locked), promoInfo: $0.promoInfo) }, hasEarlier: list.hasEarlier, hasLater: list.hasLater, isLoading: list.isLoading)
    }

    private static func cover(_ item: EngineChatList.Item, _ locked: Set<PeerId>) -> EngineChatList.Item {
        let chat = item.renderedPeer.peerId
        guard let source = locked.contains(chat) ? chat : item.messages.lazy.compactMap({ owner(of: $0._asMessage(), locked) }).first else { return item }
        var timestamp = item.messages.first?.timestamp
        if timestamp == nil, case let .chatList(index) = item.index { timestamp = index.messageIndex.timestamp }
        return EngineChatList.Item(
            id: item.id,
            index: item.index,
            messages: [EngineMessage(covered(chat: source, timestamp: timestamp ?? 0, peer: nil))],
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
}
