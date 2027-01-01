import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore

public struct FeatureHiddenChatsVisibility: Equatable {
    public var hiddenPeerIds: Set<PeerId>
    public var privatePeerIds: Set<PeerId>?
    public var addHintDismissed: Bool

    public init(hiddenPeerIds: Set<PeerId>, privatePeerIds: Set<PeerId>?, addHintDismissed: Bool = false) {
        self.hiddenPeerIds = hiddenPeerIds
        self.privatePeerIds = privatePeerIds
        self.addHintDismissed = addHintDismissed
    }

    public static let unfiltered = FeatureHiddenChatsVisibility(hiddenPeerIds: [], privatePeerIds: nil)

    public var isPrivate: Bool {
        return self.privatePeerIds != nil
    }

    public func isVisible(_ peerId: PeerId) -> Bool {
        if let privatePeerIds = self.privatePeerIds {
            return privatePeerIds.contains(peerId)
        }
        return !self.hiddenPeerIds.contains(peerId)
    }

    public func isVisible(_ message: Message) -> Bool {
        return self.isVisible(message.id.peerId)
    }

    public func isVisible(_ message: EngineMessage) -> Bool {
        return self.isVisible(message.id.peerId)
    }

    public func allowsActivity(from peerId: PeerId) -> Bool {
        if !self.hiddenPeerIds.contains(peerId) {
            return true
        }
        return self.privatePeerIds?.contains(peerId) ?? false
    }

    public func allowsActivity(from message: Message) -> Bool {
        guard self.allowsActivity(from: message.id.peerId) else {
            return false
        }
        if let associatedPeerId = message.peers[message.id.peerId]?.associatedPeerId {
            return self.allowsActivity(from: associatedPeerId)
        }
        return true
    }

    public func opensWithoutHistory(_ peerId: PeerId) -> Bool {
        return !self.allowsActivity(from: peerId)
    }

    public func showsAsStranger(_ peer: Peer, query: String) -> Bool {
        guard !self.isPrivate, self.hiddenPeerIds.contains(peer.id), let addressName = peer.addressName else {
            return false
        }
        var username = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if username.hasPrefix("@") {
            username.removeFirst()
        }
        return username.count >= 4 && addressName.lowercased().hasPrefix(username)
    }

    public func apply(to filter: ChatListFilter?) -> ChatListFilter? {
        return FeatureHiddenChatsHooks.applyFilter(self, filter)
    }

    public func apply(to stories: EngineStorySubscriptions) -> EngineStorySubscriptions {
        return FeatureHiddenChatsHooks.applyStories(self, stories)
    }
}

public struct FeatureHiddenChatsContext {
    private let account: Account

    fileprivate init(account: Account) {
        self.account = account
    }

    public var current: FeatureHiddenChatsVisibility {
        return FeatureHiddenChatsHooks.currentProvider(self.account)
    }

    public var visibility: Signal<FeatureHiddenChatsVisibility, NoError> {
        return FeatureHiddenChatsHooks.visibilityProvider(self.account)
    }

    public var closed: Signal<Set<PeerId>, NoError> { // ASSISTANT-HOOK
        return FeatureHiddenChatsHooks.closedProvider(self.account)
    }

    public func releaseFromMain(_ peerId: PeerId) -> Signal<Never, NoError> {
        return FeatureHiddenChatsHooks.releaseFromMainProvider(self.account, peerId)
    }
}

public enum FeatureHiddenChatsHooks {
    public static var currentProvider: (Account) -> FeatureHiddenChatsVisibility = { _ in .unfiltered }
    public static var visibilityProvider: (Account) -> Signal<FeatureHiddenChatsVisibility, NoError> = { _ in .single(.unfiltered) }
    public static var closedProvider: (Account) -> Signal<Set<PeerId>, NoError> = { _ in .single([]) } // ASSISTANT-HOOK
    public static var isClosed: (Account, PeerId) -> Bool = { _, _ in false } // ASSISTANT-HOOK
    public static var covered: (Message) -> Message = { $0 } // ASSISTANT-HOOK
    public static var preview: (_ account: PeerId, _ chat: PeerId, _ messages: [Message], _ counters: EnginePeerReadCounters) -> ([Message], EnginePeerReadCounters) = { ($2, $3) } // ASSISTANT-HOOK
    public static var quotesCovered: (Message, Set<PeerId>) -> Message = { message, _ in message } // ASSISTANT-HOOK
    public static var historyCovered: (MessageHistoryView, Set<PeerId>) -> MessageHistoryView = { view, _ in view } // ASSISTANT-HOOK
    public static var holds: (_ context: AnyObject, _ chat: PeerId, _ retry: @escaping () -> Void) -> Bool = { _, _, _ in false } // ASSISTANT-HOOK
    public static var strangerPeerTransform: (Peer) -> Peer = { $0 }
    public static var releaseFromMainProvider: (Account, PeerId) -> Signal<Never, NoError> = { _, _ in .complete() }
    public static var applyFilter: (FeatureHiddenChatsVisibility, ChatListFilter?) -> ChatListFilter? = { _, filter in filter }
    public static var applyStories: (FeatureHiddenChatsVisibility, EngineStorySubscriptions) -> EngineStorySubscriptions = { _, stories in stories }

    public static func context(for account: Account) -> FeatureHiddenChatsContext {
        return FeatureHiddenChatsContext(account: account)
    }

    public static func afterCheck<T>(_ context: AnyObject, _ account: Account, _ chat: PeerId, empty: T, _ signal: Signal<T, NoError>) -> Signal<T, NoError> { // ASSISTANT-HOOK
        let shown = combineLatest(signal, self.context(for: account).closed) |> map { $1.contains(chat) ? empty : $0 }
        return Signal { subscriber in
            let disposable = MetaDisposable()
            let start = { disposable.set(shown.start(next: subscriber.putNext, completed: subscriber.putCompletion)) }
            if !holds(context, chat, start) { start() }
            return disposable
        } |> runOn(.mainQueue())
    }

    public static func strangerPeer(_ peer: Peer) -> Peer {
        return strangerPeerTransform(peer)
    }
}
