import Foundation
import Postbox
import ProtectedChats
import SwiftSignalKit
import TelegramCore

public final class LockedArchive {
    public struct Value: Equatable {
        public var isOn = false
        public var archived = Set<PeerId>()
        public var unstored = Set<PeerId>()
        public var chats = Set<PeerId>()
        var inArchive = Set<PeerId>()
        var near = Set<PeerId>()

        public func holds(_ chat: PeerId) -> Bool {
            return inArchive.contains(chat)
        }
    }

    private static let watchedRows = 1000

    private let promise = Promise<Value>()
    private let now = Atomic<Value?>(value: nil)

    var value: Signal<Value, NoError> {
        return promise.get()
    }

    var current: Value? {
        return now.with { $0 }
    }

    init(userId: PeerId, postbox: Postbox) {
        let now = now
        guard let accountManager = HiddenChatsStorage.accountManager else {
            _ = now.swap(Value())
            promise.set(.single(Value()))
            return
        }
        let settings = accountManager.sharedData(keys: [LockedChats.settingsKey]) |> map { $0.entries[LockedChats.settingsKey]?.get(ProtectedChatsSettings.self) ?? ProtectedChatsSettings() } |> distinctUntilChanged
        let isOn = combineLatest(settings, LockedChats.hasPasscode(accountManager)) |> map { $0.isOn && $0.protectsArchive && $1 } |> distinctUntilChanged
        promise.set(isOn |> mapToSignal { isOn -> Signal<Value, NoError> in
            guard isOn else { return .single(Value()) }
            let lock = Atomic(value: ArchiveLock()), user = userId.toInt64()
            let chats = { (ids: Set<Int64>) in Set(ids.map { PeerId($0) }) }
            return combineLatest(Self.archived(postbox), settings, Self.hidden(postbox, userId)) |> map { archived, settings, hidden -> (lock: ArchiveLock, out: Set<PeerId>) in
                let out = hidden.union(settings.chats(of: user).map { PeerId($0) })
                let next = lock.modify { lock in
                    var lock = lock
                    lock.update(archived: Set(archived.map { $0.toInt64() }), stored: Set(out.map { $0.toInt64() } + settings.locked(of: user)))
                    return lock
                }
                return (next, out)
            } |> distinctUntilChanged(isEqual: { $0 == $1 }) |> mapToSignal { lock, out in
                let archived = chats(lock.archived).subtracting(out), left = chats(lock.left).subtracting(out)
                return combineLatest(Self.links(postbox, archived), Self.links(postbox, left), Self.listed(postbox, chats(lock.unstored))) |> map { inArchive, outside, listed in
                    let held = archived.union(inArchive.links)
                    return Value(isOn: true, archived: archived, unstored: listed, chats: held.union(left).union(outside.links), inArchive: held, near: inArchive.near.union(outside.near))
                }
            }
        } |> distinctUntilChanged |> beforeNext { _ = now.swap($0) })
    }

    private static func hidden(_ postbox: Postbox, _ account: PeerId) -> Signal<Set<PeerId>, NoError> {
        return HiddenChatsStorage.settings(postbox: postbox, userId: account) |> map { Set($0.peerIds) } |> distinctUntilChanged |> mapToSignal { chats in
            secretChats(postbox, chats) |> map { chats.union($0) }
        } |> distinctUntilChanged
    }

    private static func secretChats(_ postbox: Postbox, _ chats: Set<PeerId>) -> Signal<Set<PeerId>, NoError> {
        guard !chats.isEmpty else { return .single([]) }
        let key: PostboxViewKey = .associatedPeerIds(peerIds: chats)
        return postbox.combinedView(keys: [key]) |> map { Set((($0.views[key] as? AssociatedPeerIdsView)?.associatedPeerIds ?? [:]).values.joined()) } |> distinctUntilChanged
    }

    private static func listed(_ postbox: Postbox, _ chats: Set<PeerId>) -> Signal<Set<PeerId>, NoError> {
        guard !chats.isEmpty else { return .single([]) }
        return postbox.combinedView(keys: chats.map { .chatListIndex(id: $0) }) |> map { view in
            chats.filter { (view.views[.chatListIndex(id: $0)] as? ChatListIndexView)?.chatListIndex != nil }
        } |> distinctUntilChanged
    }

    private static func archived(_ postbox: Postbox) -> Signal<Set<PeerId>, NoError> {
        return postbox.tailChatListView(groupId: Namespaces.PeerGroup.archive, count: watchedRows, summaryComponents: ChatListEntrySummaryComponents()) |> mapToSignal { _ in
            postbox.transaction { Set($0.chatListGetAllPeerIds(groupId: Namespaces.PeerGroup.archive).filter { $0.namespace != Namespaces.Peer.Empty }) }
        } |> distinctUntilChanged
    }

    private static func links(_ postbox: Postbox, _ chats: Set<PeerId>) -> Signal<(links: Set<PeerId>, near: Set<PeerId>), NoError> {
        guard !chats.isEmpty else { return .single(([], [])) }
        return combineLatest(secretChats(postbox, chats), LockedChats.opened) |> mapToSignal { secret, _ in
            postbox.transaction { transaction in
                var links = secret, near = Set<PeerId>()
                for chat in chats {
                    let data = transaction.getPeerCachedData(peerId: chat) as? CachedChannelData
                    if let next = (transaction.getPeer(chat) as? TelegramGroup)?.migrationReference?.peerId { links.insert(next) }
                    if case let .known(talk?) = data?.linkedDiscussionPeerId { links.insert(talk) }
                    if let old = data?.migrationReference?.maxMessageId.peerId { links.insert(old) }
                    if let direct = (transaction.getPeer(chat) as? TelegramChannel)?.linkedMonoforumId { near.insert(direct) }
                }
                return (links, near)
            }
        } |> distinctUntilChanged(isEqual: { $0 == $1 })
    }
}
