import Foundation
import Postbox
import ProtectedChats
import SwiftSignalKit
import TelegramCore

public struct QuietPlan: Equatable {
    public struct Step: Equatable {
        public struct Place: Hashable {
            let chat: PeerId
            let topic: Int64?
        }

        let place: Place
        let index: MessageIndex
    }

    public private(set) var steps = [Step]()
    public private(set) var held = 0
    public private(set) var unknown = [MessageCounterKey]()
    private static let mostTopics = 200
    private let limits: [PeerId: MessageId.Id]

    public init(_ transaction: Transaction, _ chats: [PeerId], limits: [PeerId: MessageId.Id] = [:]) {
        self.limits = limits
        for chat in chats.sorted() {
            guard chat.namespace != Namespaces.Peer.SecretChat, let peer = transaction.getPeer(chat) else { continue }
            if Self.opensAsTopics(peer, transaction) {
                addTopics(transaction, chat, isMonoForum: peer.isMonoForum)
            } else {
                addChat(transaction, peer)
            }
        }
    }

    private static func opensAsTopics(_ peer: Peer, _ transaction: Transaction) -> Bool {
        guard peer.isForumOrMonoForum, (peer as? TelegramChannel)?.flags.contains(.displayForumAsTabs) != true else { return false }
        return (transaction.getPeerCachedData(peerId: peer.id) as? CachedChannelData)?.viewForumAsMessages.knownValue != true
    }

    private mutating func addChat(_ transaction: Transaction, _ peer: Peer) {
        if let channel = peer as? TelegramChannel, channel.participationStatus != .member, !channel.isMonoForum { return }
        if let group = peer as? TelegramGroup, group.membership != .Member { return }
        guard let state = transaction.getPeerReadStates(peer.id)?.first(where: { $0.0 == Namespaces.Message.Cloud })?.1, case let .idBased(read, _, known, count, isMarked) = state, count > 0, !isMarked, known < Int32.max - 1 else { return }
        let newest = transaction.getTopPeerMessageIndex(peerId: peer.id, namespace: Namespaces.Message.Cloud)
        let stored = newest?.id.id ?? 0, top = min(max(known, stored), limits[peer.id] ?? .max)
        guard top > read else { return }
        var target: Int32? = top
        if Self.canMention(peer) {
            let key = MessageCounterKey(peerId: peer.id, threadId: nil, kind: .mention)
            target = self.target(transaction, key, read: read, top: min(top, stored))
            if top > stored, !unknown.contains(key) { unknown.append(key) }
        }
        if target != top { held += 1 }
        guard let target else { return }
        let id = MessageId(peerId: peer.id, namespace: Namespaces.Message.Cloud, id: target)
        steps.append(Step(place: .init(chat: peer.id, topic: nil), index: MessageIndex(id: id, timestamp: transaction.getMessage(id)?.timestamp ?? newest?.timestamp ?? 0)))
    }

    private mutating func addTopics(_ transaction: Transaction, _ chat: PeerId, isMonoForum: Bool) {
        var isHeld = false
        for item in transaction.getMessageHistoryThreadIndex(peerId: chat, limit: Self.mostTopics) {
            guard let data = item.info.data.get(MessageHistoryThreadData.self), data.incomingUnreadCount > 0, !data.isMarkedUnread, let newest = transaction.getMessageHistoryThreadTopMessage(peerId: chat, threadId: item.threadId, namespaces: [Namespaces.Message.Cloud]), newest.id.id <= limits[chat] ?? .max else { continue }
            let key = MessageCounterKey(peerId: chat, threadId: item.threadId, kind: .mention), top = max(newest.id.id, data.maxIncomingReadId + 1)
            if isMonoForum || target(transaction, key, read: data.maxIncomingReadId, top: top) == top {
                steps.append(Step(place: .init(chat: chat, topic: item.threadId), index: newest))
            } else {
                isHeld = true
            }
        }
        if isHeld { held += 1 }
    }

    private static func canMention(_ peer: Peer) -> Bool {
        if let channel = peer as? TelegramChannel, case .group = channel.info { return !channel.isMonoForum }
        return peer is TelegramGroup || peer.isForum
    }

    private mutating func target(_ transaction: Transaction, _ key: MessageCounterKey, read: Int32, top: Int32) -> Int32? {
        guard let stats = transaction.getMessageCounterStats(key), stats.confirmed else {
            unknown.append(key)
            return nil
        }
        let gaps = stats.count <= stats.knownMembers ? [] : transaction.getMessageCounterHoles(key)
        return QuietRead.target(read: read, top: top, mention: transaction.getMessageCounterMembers(key, from: read + 1, limit: 1).first, gaps: gaps)
    }

    public static func carryOut(_ steps: [Step], _ account: Account) {
        let messages = TelegramEngine(account: account).messages
        for step in steps {
            if let topic = step.place.topic {
                _ = messages.markForumThreadAsRead(peerId: step.place.chat, threadId: topic).start()
            } else {
                _ = messages.applyMaxReadIndexInteractively(index: step.index).start()
            }
        }
    }
}

public final class QuietReader {
    private static let stepsInAPass = 10
    private static let mostQuestions = 50
    private static let idlePauses = 6.0
    private static let screen = 1004
    private static let unread = Atomic<Set<PeerId>>(value: [])
    private static let readers = Atomic<[PeerId: () -> QuietReader?]>(value: [:])

    private let account: Account
    private let first: TimeInterval
    private let pause: TimeInterval
    private let shown: () -> Set<PeerId>
    private let queue = Queue(name: "QuietReader")
    private let watching = DisposableSet()
    private var chats = Set<PeerId>()
    private var waiting = [PeerId: MessageId.Id]()
    private var done = [QuietPlan.Step.Place: MessageId.Id]()
    private var lastPass: TimeInterval?
    private var isWaiting = false
    private var isIdle = false

    public init(_ account: Account, first: TimeInterval = 2, pause: TimeInterval = 10, shown: @escaping () -> Set<PeerId>) {
        self.account = account
        self.first = first
        self.pause = pause
        self.shown = shown
        let changes = QuietChats.chats(of: account.peerId, .readsItself) |> mapToSignal { chats -> Signal<Set<PeerId>, NoError> in
            guard !chats.isEmpty else { return .single([]) }
            return account.postbox.unreadMessageCountsView(items: chats.map { .peer(id: $0, handleThreads: true) }) |> map { _ in chats }
        }
        watching.add((changes |> deliverOn(queue)).start(next: { [weak self] chats in
            self?.chats = chats
            self?.isIdle = false
            self?.look()
        }))
        let me = account.peerId, visible = Self.visibleChats(account)
        watching.add((visible |> deliverOn(queue)).start(next: { [weak self] chats in
            self?.waiting = self?.waiting.filter { chats.contains($0.key) } ?? [:]
        }))
        let hasUnread = visible |> mapToSignal { chats -> Signal<Bool, NoError> in
            guard !chats.isEmpty else { return .single(false) }
            return account.postbox.unreadMessageCountsView(items: chats.map { .peer(id: $0, handleThreads: true) }) |> map { view in chats.contains { (view.count(for: .peer(id: $0, handleThreads: true)) ?? 0) > 0 } }
        }
        watching.add(hasUnread.start(next: { hasUnread in
            _ = Self.unread.modify { hasUnread ? $0.union([me]) : $0.subtracting([me]) }
        }))
        watching.add(QuietChats.followMovedGroups(account).start())
        _ = Self.readers.modify { $0.merging([me: { [weak self] in self }]) { $1 } }
    }

    deinit {
        watching.dispose()
        account.viewTracker.endMessageCounterContext(context: Self.screen)
    }

    private func ask(_ keys: [MessageCounterKey]) {
        account.viewTracker.updateVisibleMessageCounters(context: Self.screen, threads: keys.shuffled().prefix(Self.mostQuestions).map { ($0.peerId, $0.threadId) })
        account.viewTracker.updateMessageCounterContextShown(context: Self.screen, isShown: !keys.isEmpty)
    }

    private static func visibleChats(_ account: Account) -> Signal<Set<PeerId>, NoError> {
        return combineLatest(QuietChats.chats(of: account.peerId, .readsItself), QuietChats.chats(of: account.peerId, .showsNothing), HiddenChatsContext.context(for: account).visibility) |> map { reading, silent, visibility in
            reading.union(silent).filter { $0.namespace != Namespaces.Peer.SecretChat && visibility.allowsActivity(from: $0) }
        } |> distinctUntilChanged
    }

    public static func hasUnread(_ account: PeerId) -> Bool {
        return unread.with { $0.contains(account) }
    }

    public static func readAll(_ account: Account) -> Signal<Int, NoError> {
        return visibleChats(account) |> take(1) |> mapToSignal { chats in
            account.postbox.transaction { transaction in
                let limits = chats.map { chat in (chat, max(transaction.getTopPeerMessageIndex(peerId: chat, namespace: Namespaces.Message.Cloud)?.id.id ?? 0, Self.known(transaction, chat))) }
                return (QuietPlan(transaction, Array(chats)), Dictionary(uniqueKeysWithValues: limits))
            }
        } |> map { plan, limits in
            if let reader = readers.with({ $0[account.peerId]?() }) { reader.queue.async { reader.wait(for: limits) } }
            return plan.held - Set(plan.unknown.map(\.peerId)).count
        }
    }

    private static func known(_ transaction: Transaction, _ chat: PeerId) -> MessageId.Id {
        guard case let .idBased(_, _, known, _, _)? = transaction.getPeerReadStates(chat)?.first(where: { $0.0 == Namespaces.Message.Cloud })?.1 else { return 0 }
        return known
    }

    private func wait(for limits: [PeerId: MessageId.Id]) {
        waiting.merge(limits) { $1 }
        isIdle = false
        look()
    }

    private func look() {
        guard !chats.isEmpty || !waiting.isEmpty, !isWaiting else { return }
        isWaiting = true
        let pause = isIdle ? self.pause * Self.idlePauses : waiting.isEmpty ? self.pause : first
        queue.after(QuietRead.wait(now: ProcessInfo.processInfo.systemUptime, last: lastPass, first: first, pause: pause)) { [weak self] in
            Queue.mainQueue().async {
                guard let self else { return }
                let shown = self.shown()
                self.queue.async { self.pass(skipping: shown) }
            }
        }
    }

    private func pass(skipping shown: Set<PeerId>) {
        let chats = chats.subtracting(waiting.keys), limits = waiting
        let plans = account.postbox.transaction { transaction in
            (clicked: QuietPlan(transaction, Array(limits.keys), limits: limits), now: QuietPlan(transaction, Array(chats.subtracting(shown))), later: QuietPlan(transaction, Array(chats.intersection(shown))))
        }
        _ = (plans |> deliverOn(queue)).start(next: { [weak self] plans in
            guard let self else { return }
            self.isWaiting = false
            self.lastPass = ProcessInfo.processInfo.systemUptime
            let isNew = { (step: QuietPlan.Step) in step.index.id.id > self.done[step.place] ?? 0 }
            let clicked = plans.clicked.steps, new = clicked + plans.now.steps.filter(isNew)
            let steps = Array(new.prefix(Self.stepsInAPass)), unknown = plans.clicked.unknown + plans.now.unknown
            steps.forEach { self.done[$0.place] = $0.index.id.id }
            QuietPlan.carryOut(steps, self.account)
            let left = Set(clicked.dropFirst(Self.stepsInAPass).map(\.place.chat) + plans.clicked.unknown.map(\.peerId))
            limits.forEach { if !left.contains($0.key), self.waiting[$0.key] == $0.value { self.waiting[$0.key] = nil } }
            self.ask(unknown)
            self.isIdle = steps.isEmpty
            if new.count > steps.count || !plans.later.steps.isEmpty || !unknown.isEmpty { self.look() }
        })
    }
}
