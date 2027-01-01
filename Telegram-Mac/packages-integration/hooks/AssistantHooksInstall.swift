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
import TelegramContext
import TelegramCore
import TelegramMediaImages
import TGUIKit
import UserNotifications

func installAssistantHooks() {
    guard let root = ApiEnvironment.containerURL else { return }
    let recorder = ArchiveRecorder(root: root)
    ArchiveRecorder.shared = recorder
    recorder.removeForgottenCopies()
    AssistantUIHooks.shared = recorder.hooks
    ChatAssistantHooks.shared = recorder.chatHooks
    AssistantPhotos.load = recorder.photoData
    AssistantLoomScreens.register()
    if AssistantSettings().isEnabled {
        recorder.start()
        os_log("AssistantKit is on")
    }
    var token: NSObjectProtocol?
    token = NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { launch in
        token.map(NotificationCenter.default.removeObserver)
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        _ = (delegate.isPasscodeLocked |> take(1) |> deliverOnMainQueue).start(next: { _ in
            guard let context = delegate.sharedApplicationContextValue?.sharedContext else { return }
            recorder.open(context)
            ProtectedChatsDoor.shared.install(context)
            QuietAccounts.install(context)
        })
        guard #available(macOS 10.14, *), let clicked = launch.userInfo?[NSApplication.launchUserNotificationUserInfoKey] as? UNNotificationResponse else { return }
        _ = (delegate.isPasscodeLocked |> filter { !$0 } |> take(1) |> deliverOnMainQueue).start(next: { _ in _ = openAssistantReminder(clicked.notification.request.content.userInfo) })
    }
}

func addAssistantMenus() {
    let chatMenu = ChatPluginHooks.chatMenu
    ChatPluginHooks.chatMenu = { context, chat in
        (chatMenu?(context, chat) ?? []) + [AssistantLoomScreens.menuItem(context, chat: chat), ArchiveRecorder.shared?.savingItem(context, chat), ArchiveRecorder.marksItem(), ProtectedChatsDoor.shared.chatItem(context, chat), QuietChatsScreen.chatItem(context, chat)].compactMap { $0 }
    }
    let headerMenu = ChatListPluginHooks.headerMenu
    ChatListPluginHooks.headerMenu = { context in
        (headerMenu?(context) ?? []) + ProtectedChatsDoor.shared.headerItems(context) + [QuietChatsScreen.headerItem(context), AssistantLoomScreens.menuItem(context, chat: nil), ArchiveRecorder.marksItem()].compactMap { $0 }
    }
    let rowMenu = ChatListPluginHooks.menu
    ChatListPluginHooks.menu = { context, chat in
        (rowMenu?(context, chat) ?? []) + [ProtectedChatsDoor.shared.chatItem(context, chat), QuietChatsScreen.chatItem(context, chat)].compactMap { $0 }
    }
    ArchiveRecorder.addMenus()
}

private enum QuietAccounts {
    private static var readers = [AccountRecordId: (account: Account, reader: QuietReader)]()

    static func install(_ sharedContext: SharedAccountContext) {
        _ = (sharedContext.activeAccounts |> deliverOnMainQueue).start(next: { active in
            let accounts = active.accounts.map(\.1)
            readers = readers.filter { known in accounts.contains { $0 === known.value.account } }
            for account in accounts where readers[account.id] == nil {
                readers[account.id] = (account, QuietReader(account) { [weak account] in account.map(ProtectedChatsDoor.shownChats) ?? [] })
            }
        })
    }
}

func assistantSecureNames(_ controllers: [ViewController]) -> [String] {
    let screens = controllers.compactMap { ($0 as? LoomScreenController ?? ($0 as? LoomModalController)?.screen)?.screenId } + LoomScreenController.visible.compactMap(\.screenId)
    return LockedChats.isOpen || screens.contains(where: AssistantLoomScreens.isProtected) ? ["Assistant.SecureScreen"] : []
}

final class ArchiveRecorder {
    static var shared: ArchiveRecorder?
    static let hasPanel = Atomic<Bool?>(value: nil)
    static let remindedChats = Atomic<[PeerId: Int]>(value: [:])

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

    private struct Saving {
        let numbers: ArchiveChatNumbers
        let isExcluded: Bool
    }

    private static let runningNoteInterval = 5.0 * 60
    static let mostChatRecords = 5_000
    private static let longestChatWait = 0.15
    private static let longestWarningWait = 0.1
    private static let confirmedTime = 10.0
    private static let keyD: UInt16 = 2
    private static let marksAreShown = Atomic<Bool>(value: true)
    private static let marks = ValuePromise<Bool>(true, ignoreRepeated: true)

    private let root: URL
    var profile: URL { root }
    var sharedContext: Promise<SharedAccountContext> { context }
    private let worker = Queue(name: "ArchiveRecorder", qos: .utility)
    private let batches = ValuePipe<ArchiveBatch>()
    private let context = Promise<SharedAccountContext>()
    private let added = ValuePromise<Int>(0, ignoreRepeated: true)
    let replaced = ValuePromise<Int>(0, ignoreRepeated: true)
    let answered = ValuePromise<Int>(0, ignoreRepeated: true)
    let reminded = ValuePromise<Int>(0, ignoreRepeated: true)
    private var changes = 0
    private var confirmed: (chat: PeerId, question: SendingCheck.Question, until: Date)?
    private var store: ArchiveStore?
    private var latestSettings: ArchiveSettings?
    private var runningNote: SwiftSignalKit.Timer?
    private let changedChats = ValuePipe<Set<Int64>>()
    private let chatsWithRecords = Atomic<Set<Int64>?>(value: nil)
    private let questions = Atomic<[Question: Promise<Bool>]>(value: [:])
    private let savingOfOpenChats = Atomic<[Question: Saving]>(value: [:])
    private let serverClock = Atomic<ServerClock>(value: ServerClock())

    private(set) lazy var risks = AssistantRisks(sources: .init(rules: replaced.get() |> mapToSignal { _ in self.state() } |> map(\.preferences.rules) |> distinctUntilChanged, quiet: { account, chat in
        combineLatest(self.answered.get(), self.replaced.get()) |> mapToSignal { _ in self.read { try $0.quietRules(account: account, chat: chat) } } |> map { $0 ?? [] }
    }, show: { warnings, account, chat in
        self.read { try $0.show(warnings, account: account, chat: chat) } |> map { $0 ?? warnings.map { ShownWarning(warning: $0) } }
    }, content: \.archivedContent))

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
    }

    private func stop() {
        AssistantMessageHook.observer = nil
    }

    func open(_ context: SharedAccountContext) {
        self.context.set(.single(context))
        _ = (replaced.get() |> mapToSignal { _ in self.state() } |> map { $0.preferences.isOn && $0.preferences.hasPanel } |> distinctUntilChanged |> deliverOnMainQueue).start(next: { hasPanel in
            _ = Self.hasPanel.swap(hasPanel)
            if !hasPanel { AssistantDock.shared.close() }
            AssistantDock.shared.refresh()
            self.syncNotifications()
        })
        _ = (risks.changes |> deliverOnMainQueue).start(next: { AssistantDock.shared.refreshButton() })
        _ = (context.activeAccounts |> map { Set($0.accounts.map(\.1.peerId)) } |> distinctUntilChanged).start(next: { _ in self.syncNotifications() })
        watchReminders(context)
        watchServerTime(context)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == Self.keyD, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift], AssistantSettings().isEnabled else { return event }
            Self.toggleMarks()
            return nil
        }
        guard AssistantSettings().isEnabled || FileManager.default.fileExists(atPath: directory.path) else { return }
        openNow()
    }

    private func openNow() {
        _ = (settings() |> inOrder(on: worker)).start(next: { settings in
            _ = try? self.openStore(settings)
            #if DEBUG
            self.addMadeUpRecords()
            self.changeMadeUpChat()
            self.addMadeUpDeal()
            self.tryRulesOnStoredChats()
            #endif
            self.noteRunning()
            self.renewExclusions()
            let timer = SwiftSignalKit.Timer(timeout: Self.runningNoteInterval, repeat: true, completion: { [weak self] in
                self?.noteRunning()
                self?.renewExclusions()
            }, queue: self.worker)
            self.runningNote?.invalidate()
            self.runningNote = timer
            timer.start()
        })
    }

    private func noteRunning() {
        guard let store else { return }
        if !AssistantSettings().isEnabled {
            try? store.removeExcludedChats()
        } else if (try? store.noteRunning()) == true {
            note(added)
        }
        removeOld()
    }

    private func removeOld() {
        guard let store, let serverTime else { return }
        do {
            try store.removeOld(serverTime: serverTime)
        } catch {
            os_log("Old records were not deleted, error %d", type: .error, (error as NSError).code)
        }
    }

    private static var secondsSinceStart: Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 }

    private var serverTime: Int64? {
        return serverClock.with { $0.time(at: Self.secondsSinceStart) }
    }

    private func watchServerTime(_ context: SharedAccountContext) {
        let account = context.activeAccounts |> map { $0.primary } |> distinctUntilChanged { $0 === $1 }
        let readings = account |> mapToSignal { account -> Signal<(time: Double, moment: Double), NoError> in
            guard let account else { return .complete() }
            return account.networkState |> map { if case .online = $0 { return true } else { return false } } |> distinctUntilChanged |> mapToSignal { isOnline in
                guard isOnline else { return .complete() }
                return Signal { subscriber in
                    let read = { subscriber.putNext((account.network.globalTime, Self.secondsSinceStart)) }
                    read()
                    let timer = SwiftSignalKit.Timer(timeout: ServerClock.secondsBetweenReadings, repeat: true, completion: read, queue: self.worker)
                    timer.start()
                    return ActionDisposable { timer.invalidate() }
                }
            }
        }
        #if DEBUG
        if ApiEnvironment.isolatedTestProfile != nil, let time = ProcessInfo.processInfo.environment["MESSENGER_SERVER_TIME"].flatMap(Double.init) {
            let moment = Self.secondsSinceStart
            for earlier in [ServerClock.secondsBetweenReadings, 0] { noteServerTime(time - earlier, at: moment - earlier) }
        }
        #endif
        _ = (readings |> inOrder(on: worker) |> map { self.noteServerTime($0.time, at: $0.moment) } |> filter { $0 } |> take(1)).start(next: { _ in
            os_log("The time of the servers is confirmed, the clock of the Mac differs by %d s", Int(Date().timeIntervalSince1970) - Int(self.serverTime ?? 0))
            self.removeOld()
            self.renewExclusions()
        })
    }

    @discardableResult
    private func noteServerTime(_ time: Double, at moment: Double) -> Bool {
        return serverClock.modify { clock in
            var clock = clock
            clock.read(time, at: moment)
            return clock
        }.isConfirmed
    }

    private func renewExclusions() {
        let found = context.get() |> take(1) |> mapToSignal { context in
            combineLatest(ArchiveSettings.load(context.accountManager), context.activeAccounts |> take(1))
        } |> mapToSignal { settings, active -> Signal<(ArchiveSettings, [(Int64, [ArchiveChatNumbers])])?, NoError> in
            guard let settings, let exclusions = settings.exclusions else { return .single(nil) }
            return combineLatest(active.accounts.map { _, account, _ in
                account.postbox.transaction { transaction in
                    let id = account.peerId.toInt64()
                    return (id, exclusions.filter { $0.account == id }.map { ArchiveChatNumbers(transaction, PeerId($0.chat)) })
                }
            }) |> map { (settings, $0) }
        }
        _ = (found |> take(1) |> inOrder(on: worker)).start(next: { found in
            guard let (settings, accounts) = found else { return }
            let time = self.serverTime
            for (account, numbers) in accounts {
                let change = ArchivePreferenceChange.renewExclusions(numbers, account: account, at: time)
                var renewed = settings
                renewed.apply(change)
                if renewed.exclusions != settings.exclusions { self.change(change) }
            }
            guard let time, let store = self.store else { return }
            do {
                try store.removeExcludedChats(serverTime: time)
            } catch {
                os_log("Excluded chats were not deleted, error %d", type: .error, (error as NSError).code)
            }
        })
    }

    private func settings() -> Signal<ArchiveSettings?, NoError> {
        return context.get() |> take(1) |> mapToSignal { ArchiveSettings.load($0.accountManager) }
    }

    func note(_ change: ValuePromise<Int>) {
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
        guard let settings = latestSettings ?? settings else { throw NSError(domain: "ArchiveSettings", code: 0) }
        do {
            let opened = try ArchiveStore(directory: directory, key: settings.databaseKey, keepDays: Int(settings.keepDays), exclusions: settings.exclusions ?? [])
            store = opened
            _ = chatsWithRecords.swap(try? opened.chats())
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
        let answers = context.get() |> take(1) |> mapToSignal { context in self.answers(context, batch.account, chats) } |> inOrder(on: worker)
        return answers |> mapToSignal { answers in
            if let answers {
                let settings = self.latestSettings ?? answers.settings
                self.write(batch, candidates.map { $0.checked(answers.rules[$0.chat], hiddenChats: answers.hiddenChats, choices: settings?.choices ?? [], exclusions: settings?.exclusions ?? []) }, answers: answers)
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

    func rules(_ account: Account, _ chats: Set<PeerId>) -> Signal<[PeerId: ArchiveChatRules], NoError> {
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
        if !messages.isEmpty {
            noteChanged(Set(messages.map(\.id.chat)))
            note(self.added)
        }
        #if DEBUG
        report(batch, candidates, added: added, spentSaving: CACurrentMediaTime() - began)
        #endif
    }

    #if DEBUG
    private func addMadeUpRecords() {
        guard ApiEnvironment.isolatedTestProfile != nil, let count = ProcessInfo.processInfo.environment["MESSENGER_ARCHIVE_SEED"].flatMap(Int32.init), let store else { return }
        let account = OfflineAccountSeed.selfId.toInt64()
        let people: [(Int64, String)] = [(OfflineAccountSeed.friendId.toInt64(), "Alice Cooper"), (7_770_010, "Sardor"), (7_770_011, "Dilnoza"), (7_770_012, "Bekzod"), (7_770_013, "Madina"), (7_770_014, "Timur"), (7_770_015, "Nigora"), (7_770_016, "Jasur")]
        addMadeUpChats(Array(people.dropFirst()))
        guard (try? store.totals().versions) == 0 else { return }
        let texts = [
            ("Narxi 4 200 000 so'm, yetkazish bepul.", "Narxi 4 800 000 so'm, yetkazish bepul."),
            ("Yoqmasa 3 kun ichida pulini to'liq qaytaraman.", nil),
            ("Встреча в 15:00, адрес прежний.", "Встреча в 14:00, адрес прежний."),
            ("Долг верну в пятницу, как договаривались.", nil),
            ("The report is due tomorrow", "The report is due today"),
        ]
        let now = serverTime.map { Date(timeIntervalSince1970: Double($0)) } ?? Date()
        for index in 0 ..< count {
            let (chat, name) = people[Int(index) % (index % 3 == 0 ? people.count : 4)]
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
        for version in stride(from: Int64(5), to: Int64(count), by: 37) { try? store.setImportant(true, version: version) }
        for hours in [30.0, 20, 9] {
            try? store.noteRunning(now: now.addingTimeInterval(-hours * 3_600))
        }
        note(replaced)
    }

    private func addMadeUpChats(_ people: [(Int64, String)]) {
        let account = context.get() |> take(1) |> mapToSignal { $0.activeAccounts } |> map { $0.accounts.first?.1 } |> filter { $0 != nil } |> take(1)
        _ = (account |> deliverOn(worker)).start(next: { account in
            guard let postbox = account?.postbox else { return }
            _ = postbox.transaction { transaction in
                let now = Int32(Date().timeIntervalSince1970)
                for (place, person) in people.enumerated() {
                    let id = PeerId(person.0)
                    transaction.updatePeersInternal([TelegramUser(id: id, accessHash: nil, firstName: person.1, lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)]) { $1 }
                    transaction.updatePeerChatListInclusion(id, inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
                    transaction.updatePeerCachedData(peerIds: [id]) { _, data in (data as? CachedUserData ?? CachedUserData()).withUpdatedPersonalPhoto(.known(nil)) }
                    let message = StoreMessage(id: MessageId(peerId: id, namespace: Namespaces.Message.Cloud, id: 1), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: now - 12 * 3_600 - Int32(place) * 60, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: id, text: "Qachon kelasiz?", attributes: [], media: [])
                    _ = transaction.addMessages([message], location: .UpperHistoryBlock)
                    transaction.removeHole(peerId: id, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... Int32.max)
                }
            }.start()
        })
    }

    private func changeMadeUpChat() {
        guard ApiEnvironment.isolatedTestProfile != nil, let seconds = ProcessInfo.processInfo.environment["MESSENGER_CHAT_SEED"].flatMap(Double.init) else { return }
        let chat = OfflineAccountSeed.friendId
        let first: Int32 = 1_000, count: Int32 = 400
        let account = context.get() |> take(1) |> mapToSignal { $0.activeAccounts } |> map { $0.accounts.first?.1 } |> filter { $0 != nil } |> take(1)
        func id(_ number: Int32) -> MessageId { MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: number) }
        func message(_ number: Int32, _ text: String, _ media: [Media] = [], album: Int64? = nil, at time: Int32, incoming: Bool, edited: Bool = false) -> StoreMessage {
            StoreMessage(id: id(number), customStableId: nil, globallyUniqueId: nil, groupingKey: album, threadId: nil, timestamp: time, flags: incoming ? [.Incoming] : [], tags: media.isEmpty ? [] : [.photoOrVideo, .photo], globalTags: [], localTags: [], forwardInfo: nil, authorId: incoming ? chat : OfflineAccountSeed.selfId, text: text, attributes: edited ? [EditedMessageAttribute(date: time + 60, isHidden: false)] : [], media: media)
        }
        let texts = ["Narxi 4 200 000 so'm, yetkazish bepul.", "Здравствуйте, доставка есть?", "Да, привезём завтра после обеда.", "Ok", "Можно фото коробки и серийный номер? Хочу проверить гарантию до того, как переведу деньги."]
        _ = (account |> deliverOn(worker)).start(next: { account in
            guard let postbox = account?.postbox else { return }
            let now = Int32(Date().timeIntervalSince1970)
            func photo(_ number: Int32) -> TelegramMediaImage {
                let resource = LocalFileMediaResource(fileId: Int64(900_000 + number))
                if let data = self.madeUpPicture(Int32(number * 4 + 2)) { postbox.mediaBox.storeResourceData(resource.id, data: data, synchronous: true) }
                return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: Int64(900_000 + number)), representations: [TelegramMediaImageRepresentation(dimensions: PixelDimensions(width: 1_280, height: 853), resource: resource, progressiveSizes: [], immediateThumbnailData: nil)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
            }
            let album = (0 ..< 4).map { photo($0) }, single = photo(9)
            _ = postbox.transaction { transaction in
                transaction.updatePeerCachedData(peerIds: [chat]) { _, data in (data as? CachedUserData ?? CachedUserData()).withUpdatedPersonalPhoto(.known(nil)) }
                var messages = (0 ..< count).map { message(first + $0, "\(texts[Int($0) % texts.count]) №\($0)", at: now - (count - $0) * 1_100 - 700, incoming: $0 % 3 != 1, edited: $0 % 50 == 45) }
                messages += (0 ..< 4).map { message(first + count + $0, $0 == 0 ? "Album" : "", [album[Int($0)]], album: 4_242, at: now - 600, incoming: true) }
                messages += [message(first + count + 4, "One photo", [single], at: now - 500, incoming: true), message(first + count + 5, "Last message", at: now - 400, incoming: true), message(first + count + 6, "My own message", at: now - 300, incoming: false)]
                transaction.deleteMessagesInRange(peerId: chat, namespace: Namespaces.Message.Cloud, minId: 1, maxId: first - 1, forEachMedia: nil)
                _ = transaction.addMessages(messages, location: .UpperHistoryBlock)
                transaction.removeHole(peerId: chat, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... Int32.max)
                for number in [first + 395, first + 345] {
                    guard let old = transaction.getMessage(id(number)) else { continue }
                    let updated = message(number, old.text.replacingOccurrences(of: "4 200 000", with: "4 800 000"), at: old.timestamp, incoming: true, edited: true)
                    AssistantMessageHook.observer?(transaction, nil, .edited(updated), [old])
                    transaction.updateMessage(id(number)) { _ in .update(updated) }
                }
            }.start()
            _ = (Signal<Void, NoError>.single(()) |> delay(seconds, queue: self.worker)).start(next: {
                _ = postbox.transaction { transaction in
                    let picked = [first + 100, first + 380, first + 381, first + 398, first + count + 1, first + count + 4, first + count + 5, first + count + 6].compactMap { transaction.getMessage(id($0)) }
                    AssistantMessageHook.observer?(transaction, postbox.mediaBox, .deleted, picked)
                    transaction.deleteMessages(picked.map(\.id), forEachMedia: nil)
                    let files = picked.flatMap(\.effectiveMedia).compactMap { ($0 as? TelegramMediaImage)?.representations.map(\.resource.id) }.flatMap { $0 }
                    _ = postbox.mediaBox.removeCachedResources(files, force: true).start()
                }.start()
            })
        })
    }

    private func madeUpPhotos(_ message: ArchivedMessage, _ index: Int32) -> [ArchivedMessage.ID: [ArchivePhotoSource]] {
        guard message.media.first?.kind == .photo, index % 4 != 0 else { return [:] }
        let isSmall = index % 4 == 1
        return [message.id: [ArchivePhotoSource(place: 0, width: index % 2 == 0 ? 1_280 : 720, height: index % 2 == 0 ? 853 : 1_280, isSmall: isSmall) {
            let data = self.madeUpPicture(index)
            return isSmall ? data.map { $0.prefix($0.count * 2 / 3) } : data
        }]]
    }

    private func madeUpPicture(_ index: Int32) -> Data? {
        let size = index % 2 == 0 ? CGSize(width: 1_280, height: 853) : CGSize(width: 720, height: 1_280)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGradient(starting: NSColor(hue: CGFloat(index % 12) / 12, saturation: 0.5, brightness: 0.8, alpha: 1), ending: .darkGray)?.draw(in: NSRect(origin: .zero, size: size), angle: 45)
        NSAttributedString(string: "\(index)", attributes: [.font: NSFont.boldSystemFont(ofSize: 300), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: 60, y: 200))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.7, .progressive: true])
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
            combineLatest(self.hiddenChats(context.account), HiddenChatsContext.context(for: context.account).locked.closed, self.replaced.get()) |> map { _ in }
        }, isLocked: {
            (NSApp.delegate as? AppDelegate)?.isPasscodeLocked ?? .single(false)
        }, state: {
            combineLatest(self.added.get(), self.replaced.get()) |> mapToSignal { _ in self.state() }
        }, change: { change in
            self.change(change)
        }, isSaved: { context, chat in
            self.isSaved(context.account, chat)
        }, excluded: { context in
            self.excluded(context.account)
        }, contents: { context, chats in
            self.contents(context.account, chats)
        }, picture: { context, name, scale in
            self.picture(context.account, name, scale: scale)
        }, versions: { context, chat, message in
            self.versions(context.account, chat: chat, message: message)
        }, setImportant: { isImportant, version in
            _ = self.read { try $0.setImportant(isImportant, version: version) }.start()
        }, openChat: { context, id, sentAt in
            self.openChat(context.concrete, id, sentAt: sentAt)
        }, confirm: { context, navigation, reason, completion in
            LockCheck.pass(context: context, navigation: navigation, reason: reason, completion: completion)
        }, panel: panelHooks)
    }

    func read<Result>(_ work: @escaping (ArchiveStore) throws -> Result) -> Signal<Result?, NoError> {
        return Signal { subscriber in
            _ = (self.settings() |> inOrder(on: self.worker)).start(next: { settings in
                let isThere = self.store != nil || FileManager.default.fileExists(atPath: self.directory.path)
                subscriber.putNext(isThere ? try? work(self.openStore(settings)) : nil)
                subscriber.putCompletion()
            })
            return EmptyDisposable
        }
    }

    func photoData(_ file: String) -> Signal<Data?, NoError> {
        return read { $0.photo(file) } |> map { $0 ?? nil }
    }

    private func versions(_ account: Account, chat: Int64, message: Int32) -> Signal<[ArchiveEntry], NoError> {
        let peerId = account.peerId.toInt64()
        return read { try $0.events(account: peerId, chat: chat, message: message, after: nil, limit: 100) } |> mapToSignal { events in
            self.check(account, (events ?? []).reversed())
        } |> map { $0.filter { !$0.isDeletion } }
    }

    private func check(_ account: Account, _ events: [ArchiveEvent]) -> Signal<[ArchiveEntry], NoError> {
        let closed = HiddenChatsContext.context(for: account).locked.closed |> take(1)
        let stored = account.postbox.transaction { ArchiveCheck($0, events, mediaBox: account.postbox.mediaBox) }
        return combineLatest(stored, hiddenChats(account) |> take(1), closed) |> map { stored, hidden, closed in
            stored.entries(events, hiddenChats: hidden.union(closed))
        }
    }

    private func page(_ account: Account, _ request: ArchiveRequest) -> Signal<ArchivePage, NoError> {
        let peerId = account.peerId.toInt64()
        return archivePage(request, read: { last, limit in
            self.read { try $0.events(account: peerId, chat: request.chat, after: last, limit: limit) } |> map { $0 ?? [] }
        }, check: { self.check(account, $0) })
    }

    private func picture(_ account: Account, _ name: String, scale: CGFloat) -> Signal<ImageDataTransformation, NoError> {
        let isSmall = name.hasPrefix(AssistantLoomScreens.smallPicture)
        let name = isSmall ? String(name.dropFirst(AssistantLoomScreens.smallPicture.count)) : name
        guard let photo = ArchiveChatPhoto(name) else {
            return photoData(name) |> mapToSignal { data in
                data.map { .single(LoomMediaImages.localTransformation(data: $0, scale: scale, applyOrientation: true, isComplete: !isSmall)) } ?? .complete()
            }
        }
        return account.postbox.transaction { photo.find($0) } |> mapToSignal { found in
            guard let found else { return .complete() }
            return chatMessagePhoto(account: account, imageReference: .message(message: MessageReference(found.message), media: found.image), scale: scale)
        }
    }

    func state() -> Signal<AssistantArchiveState, NoError> {
        return settings() |> map { settings in
            let isOn = AssistantSettings().isEnabled
            let preferences = settings?.preferences(isOn: isOn) ?? ArchivePreferences(isOn: isOn)
            return AssistantArchiveState(preferences: preferences, hasFile: FileManager.default.fileExists(atPath: self.directory.path), hasUnreadableFile: ArchiveStore.hasUnreadableFile(in: self.directory))
        }
    }

    private func change(_ change: ArchivePreferenceChange) {
        if change == .turnOn, !AssistantSettings().isEnabled {
            AssistantSettings().isEnabled = true
            start()
            openNow()
        } else if change == .turnOff, AssistantSettings().isEnabled {
            AssistantSettings().isEnabled = false
            stop()
        }
        let update = context.get() |> take(1) |> mapToSignal { context in
            ArchiveSettings.update(context.accountManager) { $0.apply(change) }
        }
        _ = (update |> inOrder(on: worker)).start(next: { settings in
            self.latestSettings = settings ?? self.latestSettings
            if change == .deleteEverything {
                self.deleteEverything(settings)
            } else if let settings, FileManager.default.fileExists(atPath: self.directory.path) {
                self.keep(settings)
            }
            if case .changeExclusions = change { self.renewExclusions() }
            self.note(self.replaced)
            self.syncNotifications()
        })
    }

    private func keep(_ settings: ArchiveSettings) {
        guard let store = try? openStore(settings) else { return }
        do {
            try store.keep(days: Int(settings.keepDays), except: settings.exclusions ?? [])
        } catch {
            os_log("Excluded chats were not deleted, error %d", type: .error, (error as NSError).code)
        }
        removeOld()
        _ = chatsWithRecords.swap(try? store.chats())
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
        _ = chatsWithRecords.swap([])
        if AssistantSettings().isEnabled {
            _ = try? openStore(settings)
            noteRunning()
        }
    }

    func openChat(_ context: AccountContext, _ id: ArchivedMessage.ID, sentAt: Int32) {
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

extension ArchiveRecorder {
    var chatHooks: ChatAssistantHooks {
        return ChatAssistantHooks(rows: { context, chat in
            self.chatRows(context.account, chat)
        }, open: { context, message in
            if message.id.namespace != AssistantMessageHook.deletedNamespace {
                AssistantLoomScreens.openVersions(context, chat: message.id.peerId, message: message.id.id)
            } else if let size = (message.media.first as? TelegramMediaImage)?.representations.first, let resource = size.resource as? AssistantPhotoResource {
                AssistantLoomScreens.openPhoto(context, ArchivedPhoto(file: resource.file, width: Int(size.dimensions.width), height: Int(size.dimensions.height), isSmall: resource.isSmall))
            }
        }, openWarning: { context, message, focus in
            self.openWarning(context, message, focus)
        }, menu: { context, message, text in
            let items = AssistantLoomScreens.deletedMenu(message, text: text, context: context) {
                self.remove(.init(account: context.peerId.toInt64(), chat: message.id.peerId.toInt64(), message: message.id.id))
            }
            return items + self.warningItems(context.concrete, MessageId(peerId: message.id.peerId, namespace: Namespaces.Message.Cloud, id: message.id.id))
        }, asksBeforeSending: { context, chat, text, edited, send in
            self.asksBeforeSending(context, chat, text, edited, send)
        }, panelCounts: { context, chat in
            AssistantDock.isAvailable(chat) ? (self.risks.count(account: context.peerId, chat: chat), Self.remindedChats.with { $0[chat] ?? 0 }) : nil
        })
    }

    private func openWarning(_ context: any AccountContextProtocol, _ message: Message, _ focus: @escaping (MessageId) -> Void) {
        guard let warning = risks.shownWarning(account: context.peerId, message: message.id) else {
            AssistantDock.shared.open()
            return
        }
        openSource(of: warning, context, chat: message.id.peerId, focus)
    }

    private func openSource(of warning: RiskWarning, _ context: any AccountContextProtocol, chat: PeerId, _ focus: @escaping (MessageId) -> Void) {
        switch warning.fact {
        case .price, .otherMeaning: AssistantLoomScreens.openVersions(context, chat: chat, message: warning.message)
        case let .card(_, _, seenAt) where warning.source != warning.message: self.focus(context, .init(peerId: chat, namespace: Namespaces.Message.Cloud, id: warning.source), sentAt: seenAt, focus)
        case .card: AssistantLoomScreens.openVersions(context, chat: chat, message: warning.message)
        case .pressure, .deleted: self.focus(context, .init(peerId: chat, namespace: Namespaces.Message.Cloud, id: warning.source), sentAt: warning.sentAt, focus)
        }
    }

    func focus(_ context: any AccountContextProtocol, _ message: MessageId, sentAt: Int32, _ focus: @escaping (MessageId) -> Void) {
        let target = context.account.postbox.transaction { transaction -> MessageId? in
            transaction.messageExists(id: message) ? message : transaction.findClosestMessageIdByTimestamp(peerId: message.peerId, timestamp: sentAt)
        }
        _ = (target |> deliverOnMainQueue).start(next: { $0.map(focus) })
    }

    private func asksBeforeSending(_ context: any AccountContextProtocol, _ chat: PeerId, _ text: String, _ edited: MessageId?, _ send: @escaping () -> Void) -> Bool {
        guard let question = risks.question(text, account: context.peerId, chat: chat, editing: edited?.id) else { return false }
        if let confirmed, confirmed.chat == chat, confirmed.question == question, Date() < confirmed.until { return false }
        AssistantLoomScreens.ask(context, question) {
            self.confirmed = (chat, question, Date().addingTimeInterval(Self.confirmedTime))
            send()
        }
        return true
    }

    static func marksItem() -> ContextMenuItem? {
        return AssistantLoomScreens.marksItem(areShown: marksAreShown.with { $0 }, toggle: toggleMarks)
    }

    private static func toggleMarks() {
        marks.set(marksAreShown.modify { !$0 })
    }

    private func noteChanged(_ chats: Set<Int64>) {
        _ = chatsWithRecords.modify { $0.map { $0.union(chats) } }
        changedChats.putNext(chats)
    }

    private func remove(_ id: ArchivedMessage.ID) {
        _ = read { try $0.remove(id) }.start(completed: {
            self.changedChats.putNext([id.chat])
            self.note(self.replaced)
        })
    }

    private func chatRows(_ account: Account, _ chat: PeerId) -> Signal<ChatAssistantHooks.Merge?, NoError> {
        guard [Namespaces.Peer.CloudUser, Namespaces.Peer.CloudGroup, Namespaces.Peer.CloudChannel].contains(chat.namespace) else { return .single(nil) }
        let mayHaveRows = AssistantSettings().isEnabled && Self.marksAreShown.with { $0 } && chatsWithRecords.with { $0?.contains(chat.toInt64()) } == true
        let queue = Queue(name: "ArchiveChatRows", qos: .userInitiated)
        return Signal { subscriber in
            var isAnswered = !mayHaveRows
            var isEmpty = !mayHaveRows
            if !mayHaveRows { subscriber.putNext(nil) }
            func send(_ merge: ChatAssistantHooks.Merge?) {
                if isAnswered, isEmpty, merge == nil { return }
                isAnswered = true
                isEmpty = merge == nil
                subscriber.putNext(merge)
            }
            let disposables = DisposableSet()
            disposables.add((self.rows(account, chat) |> inOrder(on: queue)).start(next: send))
            if mayHaveRows {
                disposables.add((Signal<Void, NoError>.single(()) |> delay(Self.longestChatWait, queue: queue)).start(next: { if !isAnswered { send(nil) } }))
            }
            return disposables
        }
    }

    private struct ChatAccess: Equatable {
        var isProtected: Bool
        var deletesMessages: Bool
        var isKnown: Bool
        var related: Set<PeerId>
        var migratedFrom: PeerId?
    }

    private func access(_ account: Account, _ chat: PeerId) -> Signal<ChatAccess, NoError> {
        let keys: [PostboxViewKey] = [.cachedPeerData(peerId: chat), .basicPeer(chat)]
        return account.postbox.combinedView(keys: keys) |> map { view -> ChatAccess in
            let peer = (view.views[keys[1]] as? BasicPeerView)?.peer
            let rules = ArchiveChatRules((view.views[keys[0]] as? CachedPeerDataView)?.cachedPeerData)
            let isBroadcast = (peer as? TelegramChannel).map { if case .broadcast = $0.info { return true } else { return false } } ?? false
            return ChatAccess(isProtected: isBroadcast || rules.protectsMessages || peer?.isCopyProtectionEnabled == true, deletesMessages: rules.deletesMessages, isKnown: rules.isKnown, related: Set([chat, peer?.associatedPeerId, rules.linkedChat].compactMap { $0 }), migratedFrom: rules.migratedFrom)
        } |> distinctUntilChanged
    }

    private func isShown(_ account: Account, _ chat: PeerId, _ access: Signal<ChatAccess, NoError>) -> Signal<Bool, NoError> {
        let hidden = HiddenChatsContext.context(for: account).visibility |> map { $0.hiddenPeerIds.union($0.privatePeerIds ?? []) } |> distinctUntilChanged
        return combineLatest(replaced.get() |> inOrder(on: worker), access |> inOrder(on: worker), hidden |> inOrder(on: worker)) |> mapToSignal { _, access, hidden -> Signal<Bool, NoError> in
            let question = Question(account: account.peerId, chat: chat)
            guard AssistantSettings().isEnabled, !access.isProtected, hidden.isDisjoint(with: access.related) else {
                _ = self.savingOfOpenChats.modify { $0.filter { $0.key != question } }
                return .single(false)
            }
            return self.settings() |> map { settings in
                let preferences = settings?.preferences(isOn: true) ?? ArchivePreferences(isOn: true)
                let id = account.peerId.toInt64()
                let numbers = ArchiveChatNumbers(chat.toInt64(), formerly: access.migratedFrom?.toInt64())
                let canBeExcluded = chat != account.peerId && !access.deletesMessages && preferences.chosenChats(account: id) == nil
                let saving = Saving(numbers: numbers, isExcluded: preferences.excludes(account: id, chat: numbers.chat, formerly: numbers.formerly))
                _ = self.savingOfOpenChats.modify { $0.filter { $0.key != question }.merging(canBeExcluded ? [question: saving] : [:]) { $1 } }
                return preferences.saves(account: id, chat: numbers.chat, formerly: numbers.formerly)
            }
        }
    }

    func savingItem(_ context: any AccountContextProtocol, _ chat: PeerId) -> ContextMenuItem? {
        guard AssistantSettings().isEnabled, let saving = savingOfOpenChats.with({ $0[Question(account: context.peerId, chat: chat)] }) else { return nil }
        return AssistantLoomScreens.savingItem(context, saving.numbers, isExcluded: saving.isExcluded)
    }

    private func isSaved(_ account: Account, _ chat: PeerId) -> Signal<Bool, NoError> {
        let access = self.access(account, chat)
        return combineLatest(isShown(account, chat, access), access) |> map { $0 && !$1.deletesMessages } |> distinctUntilChanged
    }

    private func excluded(_ account: Account) -> Signal<[ArchiveChatNumbers], NoError> {
        let hidden = HiddenChatsContext.context(for: account).visibility |> map { $0.hiddenPeerIds.union($0.privatePeerIds ?? []) } |> distinctUntilChanged
        return combineLatest(replaced.get() |> mapToSignal { _ in self.settings() }, hidden) |> mapToSignal { settings, hidden in
            let own = (settings?.exclusions ?? []).filter { $0.account == account.peerId.toInt64() }
            return account.postbox.transaction { ArchiveChatNumbers.excluded($0, own, hiddenChats: hidden) }
        }
    }

    private func contents(_ account: Account, _ chats: [PeerId]) -> Signal<[AssistantChatContents], NoError> {
        let found = account.postbox.transaction { transaction in
            chats.map { chat in (ArchiveChatNumbers(transaction, chat), transaction.getPeer(chat)?.debugDisplayTitle ?? "") }
        }
        return combineLatest(found, read { try $0.contents(account: account.peerId.toInt64()) }) |> map { found, contents in
            found.map { numbers, title in
                let parts = numbers.all.compactMap { contents?[$0] }
                let total = ArchiveStore.Contents(records: parts.map(\.records).reduce(0, +), photos: parts.map(\.photos).reduce(0, +), important: parts.map(\.important).reduce(0, +))
                return AssistantChatContents(numbers: numbers, title: title, contents: total)
            }
        }
    }

    private func events(_ account: Account, _ chat: PeerId) -> Signal<[ArchiveEvent], NoError> {
        let id = chat.toInt64()
        let changes = Signal<Void, NoError>.single(()) |> then(changedChats.signal() |> filter { $0.contains(id) } |> map { _ in })
        return combineLatest(changes |> inOrder(on: worker), replaced.get() |> inOrder(on: worker)) |> mapToSignal { _ in
            self.read { try $0.events(account: account.peerId.toInt64(), chat: id, after: nil, limit: Self.mostChatRecords) } |> map { $0 ?? [] }
        }
    }

    func isChecked(_ account: Account, _ chat: PeerId) -> Signal<Bool, NoError> {
        let access = self.access(account, chat)
        return combineLatest(isShown(account, chat, access), access) |> map { $0 && $1.isKnown && !$1.deletesMessages } |> distinctUntilChanged
    }

    func warnings(_ account: Account, _ chat: PeerId) -> Signal<[ShownWarning], NoError> {
        return risks.warnings(account.postbox, account: account.peerId, chat: chat, events: events(account, chat), isAllowed: isChecked(account, chat))
    }

    private func rows(_ account: Account, _ chat: PeerId) -> Signal<ChatAssistantHooks.Merge?, NoError> {
        return combineLatest(Self.marks.get(), isShown(account, chat, access(account, chat))) |> mapToSignal { areMarked, isShown -> Signal<ChatAssistantHooks.Merge?, NoError> in
            guard isShown else { return .single(nil) }
            guard areMarked else { return .single(nil) |> then(self.warnings(account, chat) |> map { _ in nil }) }
            let events = self.events(account, chat) |> mapToSignal { events -> Signal<([ArchiveEvent], [PeerId: Peer]), NoError> in
                if events.isEmpty { return .single(([], [:])) }
                return account.postbox.transaction { transaction in
                    let ids = Set((events.compactMap(\.message.author) + events.compactMap(\.message.thread)).map { PeerId($0) } + [chat])
                    return (events, Dictionary(uniqueKeysWithValues: ids.compactMap { id in transaction.getPeer(id).map { (id, $0) } }))
                }
            }
            let late = Signal<[ShownWarning]?, NoError>.single(nil) |> then(.single([]) |> delay(Self.longestWarningWait, queue: self.worker))
            let known = Signal<[ShownWarning]?, NoError>.single(nil) |> then(self.warnings(account, chat) |> inOrder(on: self.worker) |> map(Optional.init))
            let warnings = combineLatest(late, known) |> mapToSignal { late, known in (known ?? late).map { .single($0) } ?? .complete() } |> distinctUntilChanged
            return combineLatest(events |> inOrder(on: self.worker), warnings |> inOrder(on: self.worker), self.reminderMarks(account, chat) |> inOrder(on: self.worker)) |> map { events, warnings, reminders in
                let texts = Dictionary(uniqueKeysWithValues: warnings.map { ($0.warning.message, AssistantLoomScreens.text(of: $0.warning)) })
                return AssistantChatRows(events: events.0, warnings: texts, reminders: reminders, chat: chat, peers: events.1, texts: AssistantLoomScreens.chatTexts, content: \.archivedContent)?.merge
            }
        }
    }
}
