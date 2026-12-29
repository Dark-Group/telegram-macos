import ApiCredentials
import AppKit
import AssistantKit
import HiddenChats
import os.log
import Postbox
import SwiftSignalKit
import TelegramCore

func installAssistantHooks() {
    guard AssistantSettings().isEnabled, let root = ApiEnvironment.containerURL else { return }
    let recorder = ArchiveRecorder(root: root)
    AssistantMessageHook.observer = recorder.observe
    var token: NSObjectProtocol?
    token = NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { _ in
        token.map(NotificationCenter.default.removeObserver)
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        _ = (delegate.isPasscodeLocked |> take(1) |> deliverOnMainQueue).start(next: { _ in
            guard let context = delegate.sharedApplicationContextValue?.sharedContext else { return }
            recorder.open(context)
        })
    }
    os_log("AssistantKit is on")
}

private struct ArchiveSettings: Codable {
    static let key = applicationSpecificPreferencesKey(1002)

    var databaseKey: Data
    var keepDays: Int32

    enum CodingKeys: String, CodingKey {
        case databaseKey = "k"
        case keepDays = "d"
    }

    static func load(_ accountManager: AccountManager<TelegramAccountManagerTypes>) -> Signal<ArchiveSettings?, NoError> {
        return accountManager.transaction { transaction in
            if let entry = transaction.getSharedData(key) { return entry.get(ArchiveSettings.self) }
            let settings = ArchiveSettings(databaseKey: ArchiveStore.makeKey(), keepDays: 365)
            transaction.updateSharedData(key, { _ in PreferencesEntry(settings) })
            return settings
        }
    }
}

private final class ArchiveRecorder {
    private struct Answers {
        let rules: [PeerId: ArchiveChatRules]
        let hiddenChats: Set<PeerId>
        let settings: ArchiveSettings?
    }

    private struct Question: Hashable {
        let account: PeerId
        let chat: PeerId
    }

    private let root: URL
    private let worker = Queue(name: "ArchiveRecorder", qos: .utility)
    private let batches = ValuePipe<ArchiveBatch>()
    private let context = Promise<SharedAccountContext>()
    private var store: ArchiveStore?
    private let questions = Atomic<[Question: Promise<Bool>]>(value: [:])

    init(root: URL) {
        self.root = root
        _ = (batches.signal() |> map { [weak self] batch in self?.save(batch) ?? .complete() } |> queue).start()
    }

    func open(_ context: SharedAccountContext) {
        self.context.set(.single(context))
        _ = (ArchiveSettings.load(context.accountManager) |> deliverOn(worker)).start(next: { settings in
            _ = try? self.openStore(settings)
        })
    }

    func observe(_ transaction: Transaction, _ change: AssistantMessageHook.Change, _ messages: [Message]) {
        let began = CACurrentMediaTime()
        guard let account = (transaction.getState() as? AuthorizedAccountState)?.peerId else { return }
        let batch = ArchiveBatch(account: account, change: change, messages: messages, spentInTransaction: CACurrentMediaTime() - began)
        worker.async { self.batches.putNext(batch) }
    }

    private func openStore(_ settings: ArchiveSettings?) throws -> ArchiveStore {
        if let store { return store }
        guard let settings else { throw NSError(domain: "ArchiveSettings", code: 0) }
        do {
            let opened = try ArchiveStore(directory: root.appendingPathComponent("assistant-archive", isDirectory: true), key: settings.databaseKey, keepDays: Int(settings.keepDays))
            store = opened
            return opened
        } catch {
            os_log("The archive did not open, error %d", type: .error, (error as NSError).code)
            throw error
        }
    }

    private func save(_ batch: ArchiveBatch) -> Signal<Never, NoError> {
        let candidates = batch.candidates()
        let chats = Set(candidates.filter { $0.candidate.skip == nil }.map(\.chat))
        if chats.isEmpty {
            write(batch, candidates.map(\.candidate), settings: nil)
            return .complete()
        }
        let answers = context.get() |> take(1) |> mapToSignal { context in self.answers(context, batch.account, chats) } |> deliverOn(worker)
        return answers |> mapToSignal { answers in
            if let answers {
                self.write(batch, candidates.map { $0.checked(answers.rules[$0.chat], hiddenChats: answers.hiddenChats) }, settings: answers.settings)
            } else {
                os_log("The archive did not save %d messages, no answer", type: .error, candidates.count)
            }
            return .complete()
        }
    }

    private func answers(_ context: SharedAccountContext, _ peerId: PeerId, _ chats: Set<PeerId>) -> Signal<Answers?, NoError> {
        let account = context.activeAccounts |> mapToSignal { active -> Signal<Account, NoError> in
            guard let found = active.accounts.first(where: { $0.1.peerId == peerId }) else { return .complete() }
            return .single(found.1)
        } |> take(1) |> deliverOnMainQueue
        let answers = account |> mapToSignal { account -> Signal<Answers?, NoError> in
            let visibility = HiddenChatsContext.context(for: account).visibility
            return combineLatest(self.rules(account, chats), visibility, ArchiveSettings.load(context.accountManager)) |> map { rules, visibility, settings in
                Answers(rules: rules, hiddenChats: visibility.hiddenPeerIds.union(visibility.privatePeerIds ?? []), settings: settings)
            }
        }
        return answers |> take(1) |> timeout(30, queue: worker, alternate: .single(nil))
    }

    private func rules(_ account: Account, _ chats: Set<PeerId>) -> Signal<[PeerId: ArchiveChatRules], NoError> {
        return read(account, chats) |> mapToSignal { rules in
            let asked = rules.filter { !$0.value.isKnown }.keys.compactMap { self.ask(account, $0) }
            if asked.isEmpty { return .single(rules) }
            let answered = combineLatest(asked.map { $0.get() }) |> take(1) |> map { _ in } |> timeout(10, queue: self.worker, alternate: .single(Void()))
            return answered |> mapToSignal { self.read(account, chats) }
        }
    }

    private func read(_ account: Account, _ chats: Set<PeerId>) -> Signal<[PeerId: ArchiveChatRules], NoError> {
        return account.postbox.transaction { transaction in
            Dictionary(uniqueKeysWithValues: chats.map { ($0, ArchiveChatRules(transaction.getPeerCachedData(peerId: $0))) })
        }
    }

    private func ask(_ account: Account, _ chat: PeerId) -> Promise<Bool>? {
        let question = Question(account: account.peerId, chat: chat)
        let answer = Promise<Bool>()
        var isNew = false
        _ = questions.modify { questions in
            if questions[question] != nil { return questions }
            isNew = true
            return questions.merging([question: answer]) { old, _ in old }
        }
        guard isNew else { return nil }
        answer.set(TelegramEngine(account: account).peers.fetchAndUpdateCachedPeerData(peerId: chat))
        return answer
    }

    private func write(_ batch: ArchiveBatch, _ candidates: [ArchiveCandidate], settings: ArchiveSettings?) {
        let messages = candidates.filter { $0.skip == nil }.map(\.message)
        let began = CACurrentMediaTime()
        var added = 0
        if !messages.isEmpty {
            do {
                do {
                    added = try openStore(settings).save(messages, as: batch.change.kind)
                } catch {
                    store = nil
                    added = try openStore(settings).save(messages, as: batch.change.kind)
                }
            } catch {
                os_log("The archive did not save %d messages, error %d", type: .error, messages.count, (error as NSError).code)
            }
        }
        #if DEBUG
        report(batch, candidates, added: added, spentSaving: CACurrentMediaTime() - began)
        #endif
    }

    #if DEBUG
    private func report(_ batch: ArchiveBatch, _ candidates: [ArchiveCandidate], added: Int, spentSaving: Double) {
        guard ProcessInfo.processInfo.environment["MESSENGER_ARCHIVE_TEST"] == "1" else { return }
        let totals = try? store?.totals()
        let saved = candidates.filter { $0.skip == nil }
        let line: [String: Any] = [
            "at": Int(Date().timeIntervalSince1970),
            "change": "\(batch.change.kind)",
            "offered": candidates.count,
            "saved": saved.count,
            "newVersions": added,
            "skipped": Dictionary(candidates.compactMap(\.skip?.rawValue).map { ($0, 1) }, uniquingKeysWith: +),
            "chats": Dictionary(candidates.map { ("\($0.chat)", 1) }, uniquingKeysWith: +),
            "incoming": saved.filter(\.message.isIncoming).count,
            "withText": saved.filter { !$0.message.text.isEmpty }.count,
            "inAlbum": saved.filter { $0.message.album != nil }.count,
            "media": Dictionary(saved.flatMap(\.message.media).map { ($0.kind.rawValue, 1) }, uniquingKeysWith: +),
            "accounts": Set(candidates.map(\.message.id.account)).count,
            "transactionMs": (batch.spentInTransaction * 100_000).rounded() / 100,
            "savingMs": (spentSaving * 100_000).rounded() / 100,
            "totalVersions": totals?.versions ?? -1,
            "totalDeletions": totals?.deletions ?? -1,
        ]
        let file = root.appendingPathComponent("archive-log.jsonl")
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys) else { return }
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        handle.seekToEndOfFile()
        handle.write(data + Data("\n".utf8))
        handle.closeFile()
    }
    #endif
}
