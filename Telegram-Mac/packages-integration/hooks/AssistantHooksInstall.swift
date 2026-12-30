import ApiCredentials
import AppKit
import AssistantKit
import AssistantUI
import ChatListUI
import ChatUI
import HiddenChats
import InputDataUI
import LockdownChatAuth
import os.log
import PasscodeUI
import Postbox
import SwiftSignalKit
import TelegramCore
import TelegramMediaImages
import TGUIKit

func installAssistantHooks() {
    guard let root = ApiEnvironment.containerURL else { return }
    let recorder = ArchiveRecorder(root: root)
    recorder.removeForgottenCopies()
    AssistantUIHooks.shared = recorder.hooks
    AssistantLoomScreens.register()
    if AssistantSettings().isEnabled {
        recorder.start()
        os_log("AssistantKit is on")
    }
    var token: NSObjectProtocol?
    token = NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { _ in
        token.map(NotificationCenter.default.removeObserver)
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        _ = (delegate.isPasscodeLocked |> take(1) |> deliverOnMainQueue).start(next: { _ in
            guard let context = delegate.sharedApplicationContextValue?.sharedContext else { return }
            recorder.open(context)
        })
    }
}

func addAssistantMenus() {
    let chatMenu = ChatPluginHooks.chatMenu
    ChatPluginHooks.chatMenu = { context, chat in
        (chatMenu?(context, chat) ?? []) + [AssistantLoomScreens.menuItem(context, chat: chat)].compactMap { $0 }
    }
    let headerMenu = ChatListPluginHooks.headerMenu
    ChatListPluginHooks.headerMenu = { context in
        (headerMenu?(context) ?? []) + [AssistantLoomScreens.menuItem(context, chat: nil)].compactMap { $0 }
    }
}

func assistantSecureNames(_ controllers: [ViewController]) -> [String] {
    let screens = controllers.compactMap { ($0 as? LoomScreenController ?? ($0 as? LoomModalController)?.screen)?.screenId }
    return screens.contains(where: AssistantLoomScreens.isProtected) ? ["Assistant.SecureScreen"] : []
}

private final class ArchiveRecorder {
    private struct Answers {
        let rules: [PeerId: ArchiveChatRules]
        let hiddenChats: Set<PeerId>
        let settings: ArchiveSettings?
        let mediaBox: MediaBox
    }

    private struct Question: Hashable {
        let account: PeerId
        let chat: PeerId
    }

    private static let runningNoteInterval = 5.0 * 60

    private let root: URL
    private let worker = Queue(name: "ArchiveRecorder", qos: .utility)
    private let batches = ValuePipe<ArchiveBatch>()
    private let context = Promise<SharedAccountContext>()
    private let added = ValuePromise<Int>(0, ignoreRepeated: true)
    private let replaced = ValuePromise<Int>(0, ignoreRepeated: true)
    private var changes = 0
    private var store: ArchiveStore?
    private var runningNote: SwiftSignalKit.Timer?
    private let questions = Atomic<[Question: Promise<Bool>]>(value: [:])

    private var directory: URL { root.appendingPathComponent("assistant-archive", isDirectory: true) }
    private var incomingPhotos: URL { directory.appendingPathComponent("incoming", isDirectory: true) }

    init(root: URL) {
        self.root = root
        _ = (batches.signal() |> map { [weak self] batch in self?.save(batch) ?? .complete() } |> queue).start()
    }

    func removeForgottenCopies() {
        try? FileManager.default.removeItem(at: incomingPhotos)
    }

    func start() {
        AssistantMessageHook.observer = observe
        worker.async {
            let timer = SwiftSignalKit.Timer(timeout: Self.runningNoteInterval, repeat: true, completion: { [weak self] in self?.noteRunning() }, queue: self.worker)
            self.runningNote?.invalidate()
            self.runningNote = timer
            timer.start()
        }
    }

    private func stop() {
        AssistantMessageHook.observer = nil
        worker.async {
            self.runningNote?.invalidate()
            self.runningNote = nil
        }
    }

    func open(_ context: SharedAccountContext) {
        self.context.set(.single(context))
        guard AssistantSettings().isEnabled || FileManager.default.fileExists(atPath: directory.path) else { return }
        openNow()
    }

    private func openNow() {
        _ = (settings() |> deliverOn(worker)).start(next: { settings in
            _ = try? self.openStore(settings)
            #if DEBUG
            self.addMadeUpRecords()
            self.deleteMadeUpMessages()
            #endif
            self.noteRunning()
        })
    }

    private func noteRunning() {
        guard AssistantSettings().isEnabled, let store, (try? store.noteRunning()) == true else { return }
        note(added)
    }

    private func settings() -> Signal<ArchiveSettings?, NoError> {
        return context.get() |> take(1) |> mapToSignal { ArchiveSettings.load($0.accountManager) }
    }

    private func note(_ change: ValuePromise<Int>) {
        worker.async {
            self.changes += 1
            change.set(self.changes)
        }
    }

    func observe(_ transaction: Transaction, _ mediaBox: MediaBox?, _ change: AssistantMessageHook.Change, _ messages: [Message]) {
        ArchiveBatch.offer(transaction, mediaBox, change, messages, folder: incomingPhotos, to: worker) { self.batches.putNext($0) }
    }

    private func openStore(_ settings: ArchiveSettings?) throws -> ArchiveStore {
        if let store { return store }
        guard let settings else { throw NSError(domain: "ArchiveSettings", code: 0) }
        do {
            let opened = try ArchiveStore(directory: directory, key: settings.databaseKey, keepDays: Int(settings.keepDays))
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
            write(batch, candidates.map(\.candidate), answers: nil)
            return .complete()
        }
        let answers = context.get() |> take(1) |> mapToSignal { context in self.answers(context, batch.account, chats) } |> deliverOn(worker)
        return answers |> mapToSignal { answers in
            if let answers {
                self.write(batch, candidates.map { $0.checked(answers.rules[$0.chat], hiddenChats: answers.hiddenChats, choices: answers.settings?.choices ?? []) }, answers: answers)
            } else {
                batch.removeLinks()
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
                Answers(rules: rules, hiddenChats: visibility.hiddenPeerIds.union(visibility.privatePeerIds ?? []), settings: settings, mediaBox: account.postbox.mediaBox)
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

    private func write(_ batch: ArchiveBatch, _ candidates: [ArchiveCandidate], answers: Answers?) {
        defer { batch.removeLinks() }
        let messages = AssistantSettings().isEnabled ? candidates.filter { $0.skip == nil }.map(\.message) : []
        let began = CACurrentMediaTime()
        var added = 0
        if !messages.isEmpty {
            let photos = answers.map { batch.photos(in: $0.mediaBox) } ?? [:]
            do {
                func save() throws -> Int {
                    let store = try openStore(answers?.settings)
                    noteRunning()
                    return try store.save(messages, photos: photos, as: batch.change.kind)
                }
                do {
                    added = try save()
                } catch {
                    store = nil
                    added = try save()
                }
            } catch {
                os_log("The archive did not save %d messages, error %d", type: .error, messages.count, (error as NSError).code)
            }
        }
        if !messages.isEmpty { note(self.added) }
        #if DEBUG
        report(batch, candidates, added: added, spentSaving: CACurrentMediaTime() - began)
        #endif
    }

    #if DEBUG
    private func addMadeUpRecords() {
        guard ApiEnvironment.isolatedTestProfile != nil, let count = ProcessInfo.processInfo.environment["MESSENGER_ARCHIVE_SEED"].flatMap(Int32.init), let store, (try? store.totals().versions) == 0 else { return }
        let account = OfflineAccountSeed.selfId.toInt64()
        let people: [(Int64, String)] = [(OfflineAccountSeed.friendId.toInt64(), "Alice Cooper"), (7_770_010, "Sardor"), (7_770_011, "Dilnoza"), (7_770_012, "Bekzod")]
        let texts = [
            ("Narxi 4 200 000 so'm, yetkazish bepul.", "Narxi 4 800 000 so'm, yetkazish bepul."),
            ("Yoqmasa 3 kun ichida pulini to'liq qaytaraman.", nil),
            ("Встреча в 15:00, адрес прежний.", "Встреча в 14:00, адрес прежний."),
            ("Долг верну в пятницу, как договаривались.", nil),
            ("The report is due tomorrow", "The report is due today"),
        ]
        let now = Date()
        for index in 0 ..< count {
            let (chat, name) = people[Int(index) % people.count]
            let (before, after) = texts[Int(index) % texts.count]
            func media(_ text: String) -> [ArchivedMedia] {
                index % 9 == 1 ? [.init(kind: .photo, id: "0 \(index)")] : index % 9 == 5 ? [.init(kind: .photo, id: "0 \(text)")] : index % 9 == 3 ? [.init(kind: .file, name: "contract.pdf")] : []
            }
            let time = now.addingTimeInterval(Double(index - count) * 600)
            func message(_ text: String) -> ArchivedMessage {
                ArchivedMessage(id: .init(account: account, chat: chat, message: 1_000_000 + index), author: chat, authorName: name, chatTitle: name, isIncoming: index % 7 != 1, sentAt: Int32(time.timeIntervalSince1970) - 180, text: index % 50 == 3 ? text + " №\(index)" : text, media: media(text))
            }
            _ = try? store.save([message(before)], photos: madeUpPhotos(message(before), index), as: after == nil ? (index % 15 == 1 ? .missing : .deleted) : .edited, now: time)
            if let after { _ = try? store.save([message(after)], photos: madeUpPhotos(message(after), index + 1), as: .deleted, now: time.addingTimeInterval(60)) }
        }
        for hours in [30.0, 20, 9] {
            try? store.noteRunning(now: now.addingTimeInterval(-hours * 3_600))
        }
        note(replaced)
    }

    private func deleteMadeUpMessages() {
        guard ApiEnvironment.isolatedTestProfile != nil, let seconds = ProcessInfo.processInfo.environment["MESSENGER_ARCHIVE_DELETE"].flatMap(Double.init) else { return }
        let account = context.get() |> take(1) |> mapToSignal { $0.activeAccounts } |> map { $0.accounts.first?.1 } |> filter { $0 != nil } |> take(1) |> delay(seconds, queue: worker)
        _ = account.start(next: { account in
            guard let postbox = account?.postbox else { return }
            _ = postbox.transaction { transaction in
                var messages = [Message]()
                transaction.scanTopMessages(peerId: OfflineAccountSeed.friendId, namespace: Namespaces.Message.Cloud, limit: 100) { message in
                    messages.append(message)
                    return true
                }
                transaction.updatePeerCachedData(peerIds: [OfflineAccountSeed.friendId]) { _, data in (data as? CachedUserData ?? CachedUserData()).withUpdatedPersonalPhoto(.known(nil)) }
                let picked = messages.filter(\.hasArchivePhotos) + messages.filter { $0.media.isEmpty && !$0.text.isEmpty }.prefix(2)
                AssistantMessageHook.observer?(transaction, postbox.mediaBox, .deleted, picked)
                transaction.deleteMessages(picked.map(\.id), forEachMedia: nil)
                let files = picked.flatMap(\.effectiveMedia).compactMap { ($0 as? TelegramMediaImage)?.representations.map(\.resource.id) }.flatMap { $0 }
                _ = postbox.mediaBox.removeCachedResources(files, force: true).start()
            }.start()
        })
    }

    private func madeUpPhotos(_ message: ArchivedMessage, _ index: Int32) -> [ArchivedMessage.ID: [ArchivePhotoSource]] {
        guard message.media.first?.kind == .photo, index % 4 != 0 else { return [:] }
        let isSmall = index % 4 == 1
        let size = index % 2 == 0 ? CGSize(width: 1_280, height: 853) : CGSize(width: 720, height: 1_280)
        let color = NSColor(hue: CGFloat(index % 12) / 12, saturation: 0.5, brightness: 0.8, alpha: 1)
        return [message.id: [ArchivePhotoSource(place: 0, width: Int(size.width), height: Int(size.height), isSmall: isSmall) {
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            color.setFill()
            NSRect(origin: .zero, size: size).fill()
            NSAttributedString(string: "\(index)", attributes: [.font: NSFont.boldSystemFont(ofSize: 300), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: 60, y: 200))
            NSGraphicsContext.restoreGraphicsState()
            return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
        }]]
    }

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
            "securedPhotos": batch.secured?.count ?? 0,
            "smallPhotos": batch.secured?.filter(\.photo.isSmall).count ?? 0,
            "totalPhotos": totals?.photos ?? -1,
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

extension ArchiveRecorder {
    var hooks: AssistantUIHooks {
        return AssistantUIHooks(page: { context, request in
            self.page(context.account, request)
        }, pauses: {
            combineLatest(self.added.get(), self.replaced.get()) |> mapToSignal { _ in self.read { try $0.pauses() } } |> map { $0 ?? [] }
        }, changes: { _ in
            self.added.get() |> map { _ in }
        }, access: { context in
            combineLatest(HiddenChatsContext.context(for: context.account).visibility, self.replaced.get()) |> map { _ in }
        }, isLocked: {
            (NSApp.delegate as? AppDelegate)?.isPasscodeLocked ?? .single(false)
        }, state: {
            combineLatest(self.added.get(), self.replaced.get()) |> mapToSignal { _ in self.state() }
        }, change: { change in
            self.change(change)
        }, picture: { context, name, scale in
            self.picture(context.account, name, scale: scale)
        }, setImportant: { isImportant, version in
            _ = self.read { try $0.setImportant(isImportant, version: version) }.start()
        }, openChat: { context, id, sentAt in
            self.openChat(context.concrete, id, sentAt: sentAt)
        }, confirm: { context, navigation, reason, completion in
            LockCheck.pass(context: context, navigation: navigation, reason: reason, completion: completion)
        })
    }

    private func read<Result>(_ work: @escaping (ArchiveStore) throws -> Result) -> Signal<Result?, NoError> {
        return Signal { subscriber in
            self.worker.async {
                guard self.store != nil || FileManager.default.fileExists(atPath: self.directory.path) else {
                    subscriber.putNext(nil)
                    subscriber.putCompletion()
                    return
                }
                _ = (self.settings() |> deliverOn(self.worker)).start(next: { settings in
                    subscriber.putNext(try? work(self.openStore(settings)))
                    subscriber.putCompletion()
                })
            }
            return EmptyDisposable
        }
    }

    private func page(_ account: Account, _ request: ArchiveRequest) -> Signal<ArchivePage, NoError> {
        let peerId = account.peerId.toInt64()
        return archivePage(request, read: { last, limit in
            self.read { try $0.events(account: peerId, chat: request.chat, after: last, limit: limit) } |> map { $0 ?? [] }
        }, check: { events in
            let visibility = HiddenChatsContext.context(for: account).visibility |> take(1)
            let stored = account.postbox.transaction { ArchiveCheck($0, events, mediaBox: account.postbox.mediaBox) }
            return combineLatest(stored, visibility) |> map { stored, visibility in
                stored.entries(events, hiddenChats: visibility.hiddenPeerIds.union(visibility.privatePeerIds ?? []))
            }
        })
    }

    private func picture(_ account: Account, _ name: String, scale: CGFloat) -> Signal<ImageDataTransformation, NoError> {
        guard let photo = ArchiveChatPhoto(name) else {
            return read { $0.photo(name) } |> mapToSignal { data in
                guard let data = data ?? nil else { return .complete() }
                return .single(LoomMediaImages.localTransformation(data: data, scale: scale, applyOrientation: true))
            }
        }
        return account.postbox.transaction { photo.find($0) } |> mapToSignal { found in
            guard let found else { return .complete() }
            return chatMessagePhoto(account: account, imageReference: .message(message: MessageReference(found.message), media: found.image), scale: scale)
        }
    }

    private func state() -> Signal<AssistantArchiveState, NoError> {
        return settings() |> map { settings in
            let preferences = ArchivePreferences(isOn: AssistantSettings().isEnabled, keepDays: Int(settings?.keepDays ?? 365), choices: settings?.choices ?? [])
            return AssistantArchiveState(preferences: preferences, hasFile: FileManager.default.fileExists(atPath: self.directory.path), hasUnreadableFile: ArchiveStore.hasUnreadableFile(in: self.directory))
        }
    }

    private func change(_ change: ArchivePreferenceChange) {
        _ = (state() |> take(1)).start(next: { state in
            var preferences = state.preferences
            change.apply(to: &preferences)
            if preferences.isOn != state.preferences.isOn {
                AssistantSettings().isEnabled = preferences.isOn
                if preferences.isOn {
                    self.start()
                    self.openNow()
                } else {
                    self.stop()
                }
            }
            let update = self.context.get() |> take(1) |> mapToSignal { context in
                ArchiveSettings.update(context.accountManager) {
                    $0.apply(preferences)
                    if change == .deleteEverything { $0.databaseKey = ArchiveStore.makeKey() }
                }
            }
            _ = (update |> deliverOn(self.worker)).start(next: { settings in
                if change == .deleteEverything {
                    self.deleteEverything(settings)
                } else if FileManager.default.fileExists(atPath: self.directory.path) {
                    try? self.openStore(settings).keep(days: preferences.keepDays)
                }
                self.note(self.replaced)
            })
        })
    }

    private func deleteEverything(_ settings: ArchiveSettings?) {
        do {
            if let store {
                try store.deleteEverything()
            } else if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
        } catch {
            os_log("The archive was not deleted, error %d", type: .error, (error as NSError).code)
        }
        store = nil
        if AssistantSettings().isEnabled {
            _ = try? openStore(settings)
            noteRunning()
        }
    }

    private func openChat(_ context: AccountContext, _ id: ArchivedMessage.ID, sentAt: Int32) {
        let chat = PeerId(id.chat)
        let target = context.account.postbox.transaction { transaction -> MessageId? in
            let message = MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: id.message)
            return transaction.messageExists(id: message) ? message : transaction.findClosestMessageIdByTimestamp(peerId: chat, timestamp: sentAt)
        }
        _ = (target |> deliverOnMainQueue).start(next: { message in
            confirmLockdownChatNavigation(context: context, peerId: chat) {
                context.bindings.rootNavigation().push(ChatAdditionController(context: context, chatLocation: .peer(chat), focusTarget: message.flatMap { .init(messageId: $0) }))
            }
        })
    }
}
