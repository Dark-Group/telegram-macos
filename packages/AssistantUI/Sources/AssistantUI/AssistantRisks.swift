import AssistantKit
import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore

public func inOrder<T>(on queue: Queue) -> (Signal<T, NoError>) -> Signal<T, NoError> {
    return { signal in
        Signal { subscriber in
            signal.start(next: { value in
                queue.justDispatch { subscriber.putNext(value) }
            }, completed: {
                queue.justDispatch { subscriber.putCompletion() }
            })
        }
    }
}

public final class AssistantRisks {
    public struct Sources {
        public var rules: Signal<Set<RiskRule>, NoError>
        public var quiet: (Int64, Int64) -> Signal<Set<RiskRule>, NoError>
        public var show: ([RiskWarning], Int64, Int64) -> Signal<[ShownWarning], NoError>
        public var content: (Message) -> ArchiveEvent.Content

        public init(rules: Signal<Set<RiskRule>, NoError>, quiet: @escaping (Int64, Int64) -> Signal<Set<RiskRule>, NoError>, show: @escaping ([RiskWarning], Int64, Int64) -> Signal<[ShownWarning], NoError>, content: @escaping (Message) -> ArchiveEvent.Content) {
            self.rules = rules
            self.quiet = quiet
            self.show = show
            self.content = content
        }
    }

    private struct Chat {
        var rules: Set<RiskRule>
        var check: SendingCheck
    }

    private struct Key: Hashable {
        let account: PeerId
        let chat: PeerId
    }

    private final class Reading {
        let work = MetaDisposable()
        var subscribers = Bag<([ShownWarning]) -> Void>()
        var shown: [ShownWarning]?
    }

    private static let changeDelay = 0.3
    private let sources: Sources
    private let queue = Queue(name: "AssistantRisks", qos: .userInitiated)
    private var readings = [Key: Reading]()
    private let open = Atomic<[Key: Chat]>(value: [:])
    private let last = Atomic<[Key: [ShownWarning]]>(value: [:])
    private let changed = ValuePipe<Void>()

    public var changes: Signal<Void, NoError> { changed.signal() }

    public init(sources: Sources) {
        self.sources = sources
    }

    public func warnings(_ postbox: Postbox, account: PeerId, chat: PeerId, events: Signal<[ArchiveEvent], NoError>, isAllowed: Signal<Bool, NoError>) -> Signal<[ShownWarning], NoError> {
        guard chat.namespace == Namespaces.Peer.CloudUser, chat != account else { return .single([]) }
        let key = Key(account: account, chat: chat)
        return Signal { subscriber in
            let disposable = MetaDisposable()
            self.queue.async {
                let known = self.readings[key]
                let reading = known ?? Reading()
                let index = reading.subscribers.add { subscriber.putNext($0) }
                let leaving = ActionDisposable {
                    self.queue.async { self.leave(reading, index, key) }
                }
                if let shown = reading.shown { subscriber.putNext(shown) }
                guard known == nil else { return disposable.set(leaving) }
                self.readings[key] = reading
                reading.work.set((self.found(postbox, key, events, isAllowed) |> inOrder(on: self.queue) |> distinctUntilChanged).start(next: { [weak reading] shown in
                    guard let reading else { return }
                    reading.shown = shown
                    _ = self.last.modify { $0.merging([key: shown]) { $1 } }
                    self.changed.putNext(())
                    reading.subscribers.copyItems().forEach { $0(shown) }
                }))
                disposable.set(leaving)
            }
            return disposable
        }
    }

    private func leave(_ reading: Reading, _ index: Bag<([ShownWarning]) -> Void>.Index, _ key: Key) {
        reading.subscribers.remove(index)
        guard reading.subscribers.isEmpty, readings[key] === reading else { return }
        reading.work.dispose()
        readings[key] = nil
        _ = open.modify { $0.filter { $0.key != key } }
        _ = last.modify { $0.filter { $0.key != key } }
    }

    public func question(_ text: String, account: PeerId, chat: PeerId, editing message: Int32? = nil, now: Date = Date()) -> SendingCheck.Question? {
        guard let chat = open.with({ $0[Key(account: account, chat: chat)] }), !chat.rules.isDisjoint(with: [.cardBeforeSending, .sumBeforeSending]) else { return nil }
        return chat.check.question(DealText(text), at: Int32(clamping: Int64(now.timeIntervalSince1970)), rules: chat.rules, editing: message)
    }

    public func count(account: PeerId, chat: PeerId) -> Int {
        return last.with { $0[Key(account: account, chat: chat)] }?.filter { !$0.hasHelped }.count ?? 0
    }

    public func shownWarning(account: PeerId, message: MessageId) -> RiskWarning? {
        return last.with { $0[Key(account: account, chat: message.peerId)] }?.first { $0.warning.message == message.id }?.warning
    }

    private func found(_ postbox: Postbox, _ key: Key, _ events: Signal<[ArchiveEvent], NoError>, _ isAllowed: Signal<Bool, NoError>) -> Signal<[ShownWarning], NoError> {
        let chat = key.chat
        let reader = AssistantDealReader(content: sources.content)
        let isPerson = postbox.transaction { AssistantDealReader.isPerson($0.getPeer(chat), account: key.account) }
        let conditions = combineLatest(isPerson |> inOrder(on: queue), isAllowed |> inOrder(on: queue), sources.rules |> inOrder(on: queue)) |> map { $0 && $1 ? $2 : [] } |> distinctUntilChanged
        return conditions |> mapToSignal { rules -> Signal<[ShownWarning], NoError> in
            guard !rules.isEmpty else {
                _ = self.open.modify { $0.filter { $0.key != key } }
                return .single([])
            }
            let isFirst = Atomic<Bool>(value: true)
            let changes = combineLatest(postbox.combinedView(keys: [.topChatMessage(peerIds: [chat])]) |> inOrder(on: self.queue), events |> inOrder(on: self.queue))
            let messages = changes |> mapToSignal { _, events -> Signal<[DealMessage], NoError> in
                let wait: Signal<Void, NoError> = isFirst.swap(false) ? .single(()) : .single(()) |> delay(Self.changeDelay, queue: self.queue)
                return wait |> mapToSignal { postbox.transaction { AssistantDealReader.stored($0, chat) } } |> inOrder(on: self.queue) |> map { reader.messages(stored: $0, events: events) }
            }
            let checked = messages |> beforeNext { messages in
                let check = SendingCheck(messages)
                _ = self.open.modify { $0.merging([key: Chat(rules: rules, check: check)]) { $1 } }
                return messages
            }
            let quiet = self.sources.quiet(key.account.toInt64(), chat.toInt64()) |> inOrder(on: self.queue)
            return combineLatest(checked, quiet) |> mapToSignal { messages, quiet in
                self.sources.show(RiskRules.warnings(in: messages, rules: rules.subtracting(quiet)), key.account.toInt64(), chat.toInt64())
            }
        }
    }
}
