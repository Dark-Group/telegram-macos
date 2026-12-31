import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore

extension HiddenChatsContext {
    static let programModule = "LocalAgent/"
    static let repliesChats = Set([708_513, 1_271_266_957].map { PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value($0)) })

    public var visibilityForPrograms: Signal<HiddenChatsVisibility, NoError> {
        return combineLatest(visibility, locked.forPrograms) |> map { [self] in forPrograms($0, locked: $1) } |> distinctUntilChanged
    }

    public var currentForPrograms: HiddenChatsVisibility {
        return forPrograms(current, locked: locked.currentForPrograms)
    }

    public func isKeptFromPrograms(_ chat: PeerId) -> Bool {
        return locked.contains(chat) || keptFromPrograms(locked: locked.currentForPrograms).contains(chat)
    }

    public var keepsChannelsFromPrograms: Bool {
        return keptFromPrograms(locked: locked.currentForPrograms).contains { $0.namespace == Namespaces.Peer.CloudChannel }
    }

    private func keptFromPrograms(locked: Set<PeerId>) -> Set<PeerId> {
        return locked.isEmpty ? [] : withAssociated(locked).union(Self.repliesChats)
    }

    private func forPrograms(_ visibility: HiddenChatsVisibility, locked: Set<PeerId>) -> HiddenChatsVisibility {
        var visibility = visibility
        visibility.hiddenPeerIds.formUnion(keptFromPrograms(locked: locked))
        return visibility
    }

    public var closed: Signal<Set<PeerId>, NoError> {
        return combineLatest(visibility, locked.closed, locked.out) |> map { [self] visibility, locked, out in
            locked.union(withAssociated(out).filter { !visibility.allowsActivity(from: $0) })
        } |> distinctUntilChanged
    }

    public func isClosed(_ chat: PeerId) -> Bool {
        return locked.isClosed(chat) || (withAssociated(locked.currentOut).contains(chat) && !current.allowsActivity(from: chat))
    }
}

extension HiddenChatsContext {
    static func lockedLinks(_ account: Account?, _ chats: Set<PeerId>) -> Signal<[PeerId: Set<PeerId>], NoError> {
        return combineLatest(linkedPeers(account: account, peerIds: chats), oldGroups(account, chats)) |> map { links, groups in
            links.merging(groups.mapValues { Set([$0]) }, uniquingKeysWith: { $0.union($1) })
        }
    }

    static func nearChats(_ account: Account?, _ chats: Set<PeerId>) -> Signal<Set<PeerId>, NoError> {
        return linkedPeers(account: account, peerIds: chats) |> mapToSignal { links in
            let chats = links.values.reduce(chats) { $0.union($1) }
            let directMessages = channels(account, chats) { ($0.peers[$0.peerId] as? TelegramChannel)?.linkedMonoforumId }
            return combineLatest(directMessages, oldGroups(account, chats)) |> map { Set($0.values).union($1.values) }
        }
    }

    private static func oldGroups(_ account: Account?, _ chats: Set<PeerId>) -> Signal<[PeerId: PeerId], NoError> {
        return channels(account, chats) { ($0.cachedData as? CachedChannelData)?.migrationReference?.maxMessageId.peerId }
    }

    private static func channels(_ account: Account?, _ chats: Set<PeerId>, _ pick: @escaping (PeerView) -> PeerId?) -> Signal<[PeerId: PeerId], NoError> {
        let channels = chats.filter { $0.namespace == Namespaces.Peer.CloudChannel }
        guard let account, !channels.isEmpty else { return .single([:]) }
        return combineLatest(channels.map { chat in account.viewTracker.peerView(chat) |> map { view in pick(view).map { (chat, $0) } } })
        |> map { Dictionary($0.compactMap { $0 }, uniquingKeysWith: { $1 }) }
        |> distinctUntilChanged
    }
}
