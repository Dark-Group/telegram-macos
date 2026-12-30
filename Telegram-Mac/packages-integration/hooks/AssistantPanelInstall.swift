import ApiCredentials
import AppKit
import AssistantKit
import AssistantUI
import ChatHistoryModel
import ChatListUI
import ChatModeTypes
import ChatUI
import HiddenChats
import InputDataUI
import InputView
import LockdownChatAuth
import LoomUI
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit
import UserNotifications

final class AssistantDock {
    static let shared = AssistantDock()

    private(set) weak var application: AuthorizedApplicationContext?
    private var waiting: ((AccountContext) -> Void)?
    private var isOpen = false
    private var current: (pane: AssistantPane, chat: PeerId, account: PeerId)?

    static func isAvailable(_ chat: PeerId) -> Bool {
        return chat.namespace != Namespaces.Peer.SecretChat && AssistantSettings().isEnabled && ArchiveRecorder.hasPanel.with { $0 } == true
    }

    func whenReady(_ action: @escaping (AccountContext) -> Void) {
        if let application { action(application.context) } else { waiting = action }
    }

    func pane(in application: AuthorizedApplicationContext, hasChat: Bool) -> (pane: LoomSplitPane, chat: ChatController)? {
        self.application = application
        if let waiting {
            self.waiting = nil
            DispatchQueue.main.async { [weak application] in application.map { waiting($0.context) } }
        }
        guard isOpen, hasChat, let chat = application.context.bindings.rootNavigation().controller as? ChatController, chat.mode == .history, Self.isAvailable(chat.chatInteraction.peerId) else {
            current = nil
            return nil
        }
        let peer = chat.chatInteraction.peerId
        if let current, current.chat == peer, current.account == application.context.peerId { return (current.pane, chat) }
        let isPerson = AssistantDealReader.isPerson(chat.chatInteraction.peer, account: application.context.peerId)
        guard let screen = AssistantLoomScreens.makePanel(application.context, chat: peer, isPerson: isPerson) else { return nil }
        let pane = AssistantPane(screen) { [weak self] in self?.close() }
        current = (pane, peer, application.context.peerId)
        return (pane, chat)
    }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard let application else { return }
        TelegramLoomPlugins.closeDock(application.context)
        isOpen = true
        application.updateEntertainmentSidebar(animated: true)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        application?.updateEntertainmentSidebar(animated: true, replacementIsPop: true)
        current = nil
    }

    func refreshButton() {
        (application?.context.bindings.rootNavigation().controller as? ChatController)?.refreshPluginSurfaces()
    }

    func refresh() {
        refreshButton()
        if isOpen { application?.updateEntertainmentSidebar() }
    }
}

private final class AssistantPane: LoomSplitPane {
    private let screen: LoomScreenController
    private let dismiss: () -> Void

    init(_ screen: LoomScreenController, dismiss: @escaping () -> Void) {
        self.screen = screen
        self.dismiss = dismiss
    }

    var splitPaneView: NSView { screen.view }
    var splitPaneIsLoaded: Bool { screen.isLoaded() }
    func splitPanePrepare(frame: NSRect) { screen._frameRect = frame }
    func splitPaneWillAppear(_ animated: Bool) { screen.viewWillAppear(animated) }
    func splitPaneDidAppear(_ animated: Bool) { screen.viewDidAppear(animated) }
    func splitPaneWillDisappear(_ animated: Bool) { screen.viewWillDisappear(animated) }
    func splitPaneDidDisappear(_ animated: Bool) { screen.viewDidDisappear(animated) }
    func splitPaneDismissOverlay() { dismiss() }
}

extension ArchiveRecorder {
    private static let refreshTime = 60.0
    private static let mostQuestions = 20
    private static let mostChats = 200
    private static let mostLetters = 200
    private static let mostScheduled = 50
    private static let plannedRefreshTime = 5.0
    private static let shortestSchedule = 15.0
    private static let longestSchedule = 364.0 * 24 * 60 * 60

    var panelHooks: AssistantPanelHooks {
        return AssistantPanelHooks(warnings: { context, chat in
            let quiet = self.answered.get() |> mapToSignal { _ in self.read { try $0.quietRules(account: context.peerId.toInt64(), chat: chat.toInt64()) } }
            return combineLatest(self.warnings(context.account, chat), quiet) |> map { ($0, $1 ?? []) }
        }, unanswered: { context in
            self.unanswered(context.account)
        }, reminders: { context in
            self.reminders(context.account)
        }, planned: { context in
            self.planned(context.account)
        }, message: { context, chat, message in
            let found = context.account.postbox.transaction { $0.getMessage(MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: message)) }
            return combineLatest(found, self.closedChats(context.account)) |> map { found, closed in
                closed.contains(chat) ? nil : found.map { ($0.text, Date(timeIntervalSince1970: TimeInterval($0.timestamp))) }
            }
        }, counts: {
            combineLatest(self.answered.get(), self.replaced.get()) |> mapToSignal { _ in self.read { try $0.riskCounts() } } |> map { counts in
                (counts ?? [:]).values.reduce(into: RiskCounts()) { total, count in
                    total.shown += count.shown
                    total.helped += count.helped
                    total.falseAlarms += count.falseAlarms
                }
            }
        }, perform: { context, action in
            self.perform(action, context.concrete)
        })
    }

    private static func ticks(_ seconds: Double = refreshTime) -> Signal<Void, NoError> {
        return .single(()) |> then(.complete() |> delay(seconds, queue: .concurrentDefaultQueue())) |> restart
    }

    func hiddenChats(_ account: Account) -> Signal<Set<PeerId>, NoError> {
        return HiddenChatsContext.context(for: account).visibility |> map { $0.hiddenPeerIds.union($0.privatePeerIds ?? []) } |> distinctUntilChanged
    }

    private func closedChats(_ account: Account) -> Signal<Set<PeerId>, NoError> {
        return HiddenChatsContext.context(for: account).locked.closed
    }

    private func unanswered(_ account: Account) -> Signal<[AssistantOpenQuestion], NoError> {
        let shown = Promise<[PeerId]>([])
        let changes = shown.get() |> distinctUntilChanged |> mapToSignal { account.postbox.combinedView(keys: [.topChatMessage(peerIds: $0)]) }
        let preferences = replaced.get() |> mapToSignal { _ in self.state() } |> map(\.preferences) |> distinctUntilChanged
        return combineLatest(Self.ticks(), changes, hiddenChats(account), closedChats(account), preferences) |> mapToSignal { _, _, hidden, closed, preferences in
            account.postbox.transaction { transaction -> [AssistantOpenQuestion] in
                let now = Int32(clamping: Int64(Date().timeIntervalSince1970))
                let chats = transaction.getTopChatListEntries(groupId: .root, count: Self.mostChats).map(\.peerId)
                let open = chats.compactMap { chat -> AssistantOpenQuestion? in
                    guard !hidden.contains(chat), !preferences.excludes(account: account.peerId.toInt64(), chat: chat.toInt64()), let peer = transaction.getPeer(chat), AssistantDealReader.isPerson(peer, account: account.peerId) else { return nil }
                    let rules = ArchiveChatRules(transaction.getPeerCachedData(peerId: chat))
                    guard !rules.protectsMessages, !rules.deletesMessages, let found = AssistantDealReader.unanswered(transaction, chat, now: now) else { return nil }
                    return AssistantOpenQuestion(question: found.question, chat: chat, title: peer.debugDisplayTitle, text: closed.contains(chat) ? AssistantLoomScreens.lockedMessage : String(found.message.text.prefix(Self.mostLetters)))
                }
                return Array(open.sorted { $0.question.askedAt < $1.question.askedAt }.suffix(Self.mostQuestions))
            }
        } |> beforeNext { open in
            shown.set(.single(open.map(\.chat)))
            return open
        }
    }

    private func reminders(_ account: Account) -> Signal<[AssistantReminderRow], NoError> {
        return combineLatest(Self.ticks(), reminded.get(), replaced.get(), hiddenChats(account), closedChats(account)) |> mapToSignal { _, _, _, hidden, closed -> Signal<[AssistantReminderRow], NoError> in
            self.read { try $0.reminders(account: account.peerId.toInt64()) } |> mapToSignal { reminders in
                account.postbox.transaction { transaction in
                    (reminders ?? []).filter { !hidden.contains(PeerId($0.message.chat)) }.map { reminder in
                        let chat = PeerId(reminder.message.chat)
                        if closed.contains(chat) {
                            var covered = reminder
                            covered.note = ""
                            return AssistantReminderRow(reminder: covered, title: transaction.getPeer(chat)?.debugDisplayTitle ?? "", text: AssistantLoomScreens.lockedMessage)
                        }
                        let rules = ArchiveChatRules(transaction.getPeerCachedData(peerId: chat))
                        let message = rules.protectsMessages || rules.deletesMessages ? nil : transaction.getMessage(MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: reminder.message.message))
                        let text = message.flatMap { $0.isCopyProtected() || $0.isSelfExpiring ? nil : String($0.text.prefix(Self.mostLetters)) } ?? ""
                        return AssistantReminderRow(reminder: reminder, title: transaction.getPeer(chat)?.debugDisplayTitle ?? "", text: text)
                    }
                }
            }
        }
    }

    private func perform(_ action: AssistantPanelHooks.Action, _ context: AccountContext) {
        let account = context.peerId.toInt64()
        switch action {
        case let .answer(chat, message, rule, answer):
            answerWarning(answer, .init(account: account, chat: chat.toInt64(), message: message), rule)
        case let .silence(chat, rule, isQuiet):
            _ = read { try $0.setQuiet(isQuiet, rule: rule, account: account, chat: chat.toInt64()) }.start(completed: { self.note(self.answered) })
        case let .showWarning(chat, message):
            let id = MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: message)
            guard let warning = risks.shownWarning(account: context.peerId, message: id) else { return }
            focus(context, id, sentAt: warning.sentAt) { found in
                Self.openChat(context, chat)?.chatInteraction.focusMessageId(nil, .init(messageId: found, string: nil), .CenterEmpty)
            }
        case let .confirmDeal(chat):
            confirmDeal(context, chat)
        case var .remind(reminder):
            #if DEBUG
            if let seconds = ProcessInfo.processInfo.environment["MESSENGER_REMINDER_SECONDS"].flatMap(Int64.init) { reminder.dueAt = reminder.createdAt + seconds }
            #endif
            remind(context, reminder)
        case let .openReminder(id):
            openReminder(id)
        case let .openScheduled(chat):
            confirmLockdownChatNavigation(context: context, peerId: chat) {
                context.bindings.rootNavigation().push(ChatScheduleController(context: context, chatLocation: .peer(chat)))
            }
        case let .schedule(chat, text, date, completion):
            schedule(context, chat, text, date, completion)
        case let .finish(id):
            _ = read { try $0.finish(reminder: id) }.start(completed: remindersChanged)
        case let .postpone(id):
            _ = read { try $0.postpone(reminder: id, to: Int64(Date().timeIntervalSince1970) + 60 * 60) }.start(completed: remindersChanged)
        case .close:
            AssistantDock.shared.close()
        }
    }

    func answerWarning(_ answer: RiskAnswer, _ message: ArchivedMessage.ID, _ rule: RiskRule) {
        _ = read { try $0.answer(answer, message: message, rule: rule) }.start(completed: { self.note(self.answered) })
    }

    private static func openChat(_ context: AccountContext, _ chat: PeerId) -> ChatController? {
        guard let controller = context.bindings.rootNavigation().controller as? ChatController, controller.chatInteraction.peerId == chat, controller.mode == .history else { return nil }
        return controller
    }

    func confirmDeal(_ context: AccountContext, _ chat: PeerId) {
        let events = read { try $0.events(account: context.peerId.toInt64(), chat: chat.toInt64(), after: nil, limit: Self.mostChatRecords) }
        let stored = context.account.postbox.transaction { AssistantDealReader.stored($0, chat) }
        let text = combineLatest(stored, events) |> inOrder(on: Queue(name: "AssistantDeal", qos: .userInitiated)) |> map { stored, events -> String in
            let check = SendingCheck(AssistantDealReader(content: \.archivedContent).messages(stored: stored, events: events ?? []))
            return DealTemplate(texts: stored.prefix(50).map(\.text), price: check.agreedAmount(at: Int32(clamping: Int64(Date().timeIntervalSince1970)))).text
        }
        _ = (text |> deliverOnMainQueue).start(next: { [weak context] text in
            guard let context, let interaction = Self.openChat(context, chat)?.chatInteraction else { return }
            guard interaction.presentation.state == .normal, interaction.richTextDraft == nil else {
                NSSound.beep()
                return
            }
            let typed = interaction.presentation.effectiveInput.inputText
            let end = (typed as NSString).length
            _ = interaction.appendText(typed.isEmpty ? text : "\n" + text, selectedRange: end ..< end)
        })
    }

    static func addMenus() {
        let recorder = shared
        let messageMenu = ChatPluginHooks.messageMenu
        ChatPluginHooks.messageMenu = { context, message in
            (messageMenu?(context, message) ?? []) + (recorder?.menu(context.concrete, message) ?? [])
        }
        let chatMenu = ChatPluginHooks.chatMenu
        ChatPluginHooks.chatMenu = { context, chat in
            let isDeal = AssistantDock.isAvailable(chat) && AssistantDealReader.isPerson(openChat(context.concrete, chat)?.chatInteraction.peer, account: context.peerId)
            let deal = isDeal ? [AssistantLoomScreens.dealItem { recorder?.confirmDeal(context.concrete, chat) }] : []
            return (chatMenu?(context, chat) ?? []) + deal
        }
        let headerMenu = ChatListPluginHooks.headerMenu
        ChatListPluginHooks.headerMenu = { context in
            (headerMenu?(context) ?? []) + (AssistantDock.isAvailable(context.peerId) ? [AssistantLoomScreens.calendarItem(context)] : [])
        }
        let hasSidePanel = ChatPluginHooks.hasSidePanel
        ChatPluginHooks.hasSidePanel = { context, chat in
            AssistantDock.isAvailable(chat) || hasSidePanel?(context, chat) == true
        }
        let toggleSidePanel = ChatPluginHooks.toggleSidePanel
        ChatPluginHooks.toggleSidePanel = { context, chat, anchor in
            guard AssistantDock.isAvailable(chat) else {
                toggleSidePanel?(context, chat, anchor)
                return
            }
            guard hasSidePanel?(context, chat) == true, let event = NSApp.currentEvent else {
                AssistantDock.shared.toggle()
                return
            }
            let menu = ContextMenu()
            menu.addItem(AssistantLoomScreens.panelItem { AssistantDock.shared.toggle() })
            menu.addItem(AssistantLoomScreens.pluginPanelItem {
                AssistantDock.shared.close()
                toggleSidePanel?(context, chat, anchor)
            })
            AppMenu.show(menu: menu, event: event, for: anchor)
        }
    }

    private func menu(_ context: AccountContext, _ message: MessageId) -> [ContextMenuItem] {
        guard AssistantSettings().isEnabled, message.namespace == Namespaces.Message.Cloud else { return [] }
        let canRemind = AssistantDock.isAvailable(message.peerId)
        let isPerson = AssistantDealReader.isPerson(Self.openChat(context, message.peerId)?.chatInteraction.peer, account: context.peerId)
        return warningItems(context, message) + (canRemind ? [AssistantLoomScreens.remindItem(context, message, isPerson: isPerson)] : [])
    }

    func warningItems(_ context: AccountContext, _ message: MessageId) -> [ContextMenuItem] {
        guard let warning = risks.shownWarning(account: context.peerId, message: message) else { return [] }
        return [AssistantLoomScreens.warningItem { action in
            switch action {
            case let .answer(answer): self.perform(.answer(message.peerId, message.id, warning.rule, answer), context)
            case .silence: self.perform(.silence(message.peerId, warning.rule, true), context)
            }
        }]
    }

    private func remind(_ context: AccountContext, _ reminder: AssistantReminder) {
        _ = (read { try $0.add(reminder) } |> deliverOnMainQueue).start(next: { result in
            guard result != nil else { return }
            self.remindersChanged()
            AssistantNotifications.askForPermission { [weak context] isAllowed in
                guard let context else { return }
                showModalText(for: context.window, text: AssistantLoomScreens.savedReminder(reminder.dueAt, isAllowed: isAllowed))
            }
        })
    }

    func watchReminders(_ context: SharedAccountContext) {
        let open = combineLatest(reminded.get(), replaced.get()) |> mapToSignal { _ in self.read { try $0.reminders() } } |> map { $0 ?? [] }
        let current = context.activeAccounts |> map { $0.primary } |> distinctUntilChanged { $0 === $1 }
        _ = (combineLatest(open |> inOrder(on: .mainQueue()), current |> inOrder(on: .mainQueue()))).start(next: { reminders, account in
            let here = reminders.filter { $0.message.account == account?.peerId.toInt64() }
            _ = Self.remindedChats.swap(Dictionary(here.map { (PeerId($0.message.chat), 1) }, uniquingKeysWith: +))
            AssistantDock.shared.refreshButton()
        })
        let accounts = context.activeAccounts |> map { $0.accounts.map(\.1) }
        let answers = combineLatest(open, accounts) |> mapToSignal { reminders, accounts -> Signal<[Int64], NoError> in
            let waiting = Dictionary(grouping: reminders.filter(\.endsWithAnswer)) { $0.message.account }
            return combineLatest(accounts.compactMap { account in
                waiting[account.peerId.toInt64()].map { self.answered($0, account) }
            }) |> map { $0.flatMap { $0 } }
        }
        _ = (answers |> distinctUntilChanged |> filter { !$0.isEmpty }).start(next: { ids in
            _ = self.read { store in for id in ids { try store.finish(reminder: id) } }.start(completed: self.remindersChanged)
        })
    }

    private func answered(_ reminders: [AssistantReminder], _ account: Account) -> Signal<[Int64], NoError> {
        let chats = Array(Set(reminders.map { PeerId($0.message.chat) }))
        return account.postbox.combinedView(keys: [.topChatMessage(peerIds: chats)]) |> mapToSignal { _ in
            account.postbox.transaction { transaction in
                reminders.filter { reminder in
                    var answeredAt: Int32?
                    transaction.scanTopMessages(peerId: PeerId(reminder.message.chat), namespace: Namespaces.Message.Cloud, limit: 20) { message in
                        if answeredAt == nil, message.flags.contains(.Incoming), !message.media.contains(where: { $0 is TelegramMediaAction }) { answeredAt = message.timestamp }
                        return true
                    }
                    return answeredAt.map(reminder.isAnswered) ?? false
                }.map(\.id)
            }
        }
    }

    func reminderMarks(_ account: Account, _ chat: PeerId) -> Signal<[Int32: String], NoError> {
        return combineLatest(reminded.get(), replaced.get()) |> mapToSignal { _ in self.state() } |> mapToSignal { state -> Signal<[Int32: String], NoError> in
            guard state.preferences.isOn, state.preferences.hasPanel else { return .single([:]) }
            return self.read { try $0.reminders(account: account.peerId.toInt64()) } |> map { reminders in
                let here = (reminders ?? []).filter { $0.message.chat == chat.toInt64() && $0.hasMessage }
                return Dictionary(here.map { ($0.message.message, AssistantLoomScreens.mark($0)) }) { first, _ in first }
            }
        } |> distinctUntilChanged
    }

    private func planned(_ account: Account) -> Signal<[AssistantPlanned], NoError> {
        let remembered = read { try $0.plannedChats(account: account.peerId.toInt64()) } |> map { ($0 ?? []).map { PeerId($0) } }
        let messages = combineLatest(Self.ticks(Self.plannedRefreshTime) |> mapToSignal { remembered }, hiddenChats(account), closedChats(account)) |> mapToSignal { remembered, hidden, closed in
            account.postbox.transaction { transaction -> [AssistantPlanned] in
                let listed = [.root, Namespaces.PeerGroup.archive].flatMap { transaction.getTopChatListEntries(groupId: $0, count: Self.mostChats).map(\.peerId) }
                let chats = [account.peerId] + remembered + listed
                return Set(chats).filter { !hidden.contains($0) && $0.namespace != Namespaces.Peer.SecretChat }.flatMap { chat -> [AssistantPlanned] in
                    var found = [Message]()
                    for namespace in Namespaces.Message.allScheduled {
                        transaction.scanTopMessages(peerId: chat, namespace: namespace, limit: Self.mostScheduled) { message in
                            if message.timestamp != scheduleWhenOnlineTimestamp { found.append(message) }
                            return true
                        }
                    }
                    let title = found.isEmpty ? "" : transaction.getPeer(chat)?.debugDisplayTitle ?? ""
                    return found.map { message in
                        let text = closed.contains(chat) ? AssistantLoomScreens.lockedMessage : message.text.isEmpty ? AssistantLoomScreens.mediaTitle : String(message.text.prefix(Self.mostLetters))
                        return AssistantPlanned(kind: .message, id: Int64(message.stableId), chat: chat, title: title, text: text, at: Date(timeIntervalSince1970: TimeInterval(message.timestamp)), isRefused: message.flags.contains(.Failed))
                    }
                }
            }
        }
        let reminders = self.reminders(account) |> map { rows in
            rows.map { row -> AssistantPlanned in
                let text = [row.reminder.note, row.text, row.title].first { !$0.isEmpty } ?? ""
                return AssistantPlanned(kind: .reminder, id: row.reminder.id, chat: PeerId(row.reminder.message.chat), title: row.title, text: text, at: Date(timeIntervalSince1970: TimeInterval(row.reminder.dueAt)), endsWithAnswer: row.reminder.endsWithAnswer)
            }
        }
        return combineLatest(messages, reminders) |> map { $0 + $1 } |> distinctUntilChanged
    }

    private func schedule(_ context: AccountContext, _ chat: PeerId, _ text: String, _ date: Date, _ completion: @escaping (String) -> Void) {
        guard date.timeIntervalSinceNow > Self.shortestSchedule else { return completion("late") }
        guard date.timeIntervalSinceNow < Self.longestSchedule else { return completion("far") }
        let isPremium = context.isPremium
        let events = read { try $0.events(account: context.peerId.toInt64(), chat: chat.toInt64(), after: nil, limit: Self.mostChatRecords) }
        let found = context.account.postbox.transaction { transaction -> (isAllowed: Bool, isPerson: Bool, stored: [Message]) in
            let peer = transaction.getPeer(chat)
            let data = transaction.getPeerCachedData(peerId: chat)
            let price = (data as? CachedUserData)?.sendPaidMessageStars ?? (data as? CachedChannelData)?.sendPaidMessageStars
            let isAllowed = chat.namespace != Namespaces.Peer.SecretChat && peer?.canSendMessage(false) == true && price.map { $0.value > 0 } != true && (isPremium || (data as? CachedUserData)?.flags.contains(.premiumRequired) != true)
            let isPerson = AssistantDealReader.isPerson(peer, account: context.peerId)
            return (isAllowed, isPerson, isPerson ? AssistantDealReader.stored(transaction, chat) : [])
        }
        let isChecked = combineLatest(rules(context.account, [chat]) |> mapToSignal { _ in self.isChecked(context.account, chat) }, closedChats(context.account)) |> map { $0 && !$1.contains(chat) }
        let question = combineLatest(found, events, state(), isChecked) |> inOrder(on: Queue(name: "AssistantSchedule", qos: .userInitiated)) |> map { found, events, state, isChecked -> (Bool, SendingCheck.Question?) in
            guard found.isPerson, isChecked else { return (found.isAllowed, nil) }
            let check = SendingCheck(AssistantDealReader(content: \.archivedContent).messages(stored: found.stored, events: events ?? []))
            return (found.isAllowed, check.question(DealText(text), at: Int32(clamping: Int64(Date().timeIntervalSince1970)), rules: state.preferences.rules))
        }
        _ = (question |> take(1) |> deliverOnMainQueue).start(next: { [weak context] isAllowed, question in
            guard let context, isAllowed else { return completion("notAllowed") }
            let send = {
                guard date.timeIntervalSinceNow > Self.shortestSchedule else { return completion("late") }
                _ = self.read { try $0.notePlanned(chat: chat.toInt64(), account: context.peerId.toInt64()) }.start()
                _ = Sender.enqueue(input: ChatTextInputState(inputText: text), context: context, peerId: chat, replyId: nil, threadId: nil, atDate: date).start()
                completion("done")
                showModalText(for: context.window, text: AssistantLoomScreens.scheduled(date))
            }
            guard let question else { return send() }
            completion("back")
            AssistantLoomScreens.ask(context, question, send: send)
        })
    }

    func remindersChanged() {
        note(reminded)
        syncNotifications()
    }

    func syncNotifications() {
        guard let hasPanel = Self.hasPanel.with({ $0 }) else { return }
        guard AssistantSettings().isEnabled, hasPanel else {
            AssistantNotifications.sync([])
            return
        }
        let accounts = sharedContext.get() |> take(1) |> mapToSignal { $0.activeAccounts } |> take(1) |> map { Set($0.accounts.map { $0.1.peerId.toInt64() }) }
        _ = combineLatest(read { try $0.reminders() }, accounts).start(next: { reminders, accounts in
            let isOn = AssistantSettings().isEnabled && Self.hasPanel.with { $0 } == true
            AssistantNotifications.sync(isOn ? (reminders ?? []).filter { accounts.contains($0.message.account) } : [])
        })
    }

    func openReminder(_ id: Int64) {
        _ = (read { try $0.reminders().first { $0.id == id } } |> deliverOnMainQueue).start(next: { reminder in
            guard let reminder = reminder ?? nil else { return }
            AssistantDock.shared.whenReady { context in self.open(reminder, context) }
        })
    }

    private func open(_ reminder: AssistantReminder, _ context: AccountContext) {
        if context.peerId.toInt64() == reminder.message.account {
            openChat(context, reminder.message, sentAt: reminder.hasMessage ? Int32(clamping: reminder.dueAt) : .max)
            return
        }
        _ = (context.sharedContext.activeAccounts |> take(1) |> deliverOnMainQueue).start(next: { active in
            guard let account = active.accounts.first(where: { $0.1.peerId.toInt64() == reminder.message.account }) else { return }
            context.sharedContext.switchToAccount(id: account.0, action: .chat(PeerId(reminder.message.chat), necessary: true))
        })
    }
}

func openAssistantReminder(_ userInfo: [AnyHashable: Any]) -> Bool {
    guard let id = userInfo[AssistantNotifications.key] as? Int64 else { return false }
    NSApp.activate(ignoringOtherApps: true)
    AssistantDock.shared.application?.context.window.makeKeyAndOrderFront(nil)
    ArchiveRecorder.shared?.openReminder(id)
    return true
}

enum AssistantNotifications {
    static let key = "assistant.reminder"
    private static let prefix = "assistant-reminder-" + (ApiEnvironment.isolatedTestProfile.map { "\($0)-" } ?? "")

    static func askForPermission(_ completion: @escaping (Bool) -> Void) {
        guard #available(macOS 10.14, *) else { return completion(false) }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { isAllowed, _ in
            DispatchQueue.main.async { completion(isAllowed) }
        }
    }

    static func sync(_ reminders: [AssistantReminder]) {
        guard #available(macOS 10.14, *) else { return }
        let center = UNUserNotificationCenter.current()
        let wanted = Dictionary(reminders.map { ("\(prefix)\($0.id)-\($0.dueAt)", $0) }) { first, _ in first }
        center.getPendingNotificationRequests { requests in
            let pending = Set(requests.map(\.identifier).filter { $0.hasPrefix(prefix) })
            center.removePendingNotificationRequests(withIdentifiers: pending.filter { wanted[$0] == nil })
            for (name, reminder) in wanted where !pending.contains(name) && reminder.dueAt > Int64(Date().timeIntervalSince1970) {
                let content = UNMutableNotificationContent()
                content.title = AssistantLoomScreens.reminderNotification.title
                content.body = AssistantLoomScreens.reminderNotification.text
                content.sound = .default
                content.userInfo = [key: reminder.id]
                let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: TimeInterval(reminder.dueAt)))
                center.add(UNNotificationRequest(identifier: name, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false)))
            }
        }
        center.getDeliveredNotifications { delivered in
            #if DEBUG
            if ProcessInfo.processInfo.environment["MESSENGER_REMINDER_SECONDS"] != nil { NSLog("reminders: %d wanted, %d delivered", wanted.count, delivered.filter { $0.request.identifier.hasPrefix(prefix) }.count) }
            #endif
            center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) && wanted[$0] == nil })
        }
    }
}

#if DEBUG
extension ArchiveRecorder {
    func addMadeUpDeal() {
        guard ApiEnvironment.isolatedTestProfile != nil, let seconds = ProcessInfo.processInfo.environment["MESSENGER_DEAL_SEED"].flatMap(Double.init) else { return }
        let chat = OfflineAccountSeed.friendId
        let first: Int32 = 5_000
        let now = Int32(Date().timeIntervalSince1970)
        func message(_ number: Int32, _ hoursAgo: Double, _ text: String, isMine: Bool = false, editedAt: Int32? = nil) -> StoreMessage {
            StoreMessage(id: MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: first + number), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: now - Int32(hoursAgo * 3_600), flags: isMine ? [] : [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: isMine ? OfflineAccountSeed.selfId : chat, text: text, attributes: editedAt.map { [EditedMessageAttribute(date: $0, isHidden: false)] } ?? [], media: [])
        }
        let price = "Narxi 4 200 000 so'm, yetkazish bepul. Garantiya 1 yil."
        let messages = [
            message(0, 400, "Assalomu alaykum, noutbuk bormi?", isMine: true), message(1, 399, "Ha bor. Karta: 8600 0000 0000 0001"),
            message(2, 10, price), message(3, 9, "4 200 000 so'mga kelishdik", isMine: true), message(4, 8, "Yoqmasa 3 kun ichida pulini to'liq qaytaraman."),
            message(5, 7, "Oldindan to'lov kerak, boshqa xaridor bor"), message(6, 6, "Qachon to'laysiz?"),
        ]
        let account = sharedContext.get() |> take(1) |> mapToSignal { $0.activeAccounts } |> map { $0.accounts.first?.1 } |> filter { $0 != nil } |> take(1)
        _ = account.start(next: { account in
            guard let postbox = account?.postbox else { return }
            let more = ProcessInfo.processInfo.environment["MESSENGER_MORE_CHATS"].flatMap(Int64.init) ?? 0
            _ = postbox.transaction { transaction in
                for number in 0 ..< more {
                    let id = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(7_780_000 + number))
                    transaction.updatePeersInternal([TelegramUser(id: id, accessHash: nil, firstName: "Person", lastName: "\(number)", username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)], update: { $1 })
                    var messages = [StoreMessage]()
                    for place in 1 ... 30 as ClosedRange<Int32> {
                        let isMine = place % 2 == 0
                        messages.append(StoreMessage(id: MessageId(peerId: id, namespace: Namespaces.Message.Cloud, id: place), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: now - 90_000 + place, flags: isMine ? [] : [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: isMine ? OfflineAccountSeed.selfId : id, text: "Narxi 4 200 000 so'm, \(place)", attributes: [], media: []))
                    }
                    _ = transaction.addMessages(messages, location: .UpperHistoryBlock)
                    transaction.updatePeerChatListInclusion(id, inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
                }
            }.start()
            _ = postbox.transaction { transaction in
                transaction.updatePeerCachedData(peerIds: [chat]) { _, data in (data as? CachedUserData ?? CachedUserData()).withUpdatedPersonalPhoto(.known(nil)) }
                transaction.deleteMessagesInRange(peerId: chat, namespace: Namespaces.Message.Cloud, minId: 1, maxId: first + 100, forEachMedia: nil)
                _ = transaction.addMessages(messages, location: .UpperHistoryBlock)
                transaction.removeHole(peerId: chat, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... Int32.max)
            }.start()
            _ = (Signal<Void, NoError>.single(()) |> delay(seconds, queue: .concurrentDefaultQueue())).start(next: {
                _ = postbox.transaction { transaction in
                    if let old = transaction.getMessage(MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: first + 2)) {
                        let updated = message(2, 10, price.replacingOccurrences(of: "4 200 000", with: "4 800 000"), editedAt: now)
                        AssistantMessageHook.observer?(transaction, nil, .edited(updated), [old])
                        transaction.updateMessage(old.id) { _ in .update(updated) }
                    }
                    if let promise = transaction.getMessage(MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: first + 4)) {
                        AssistantMessageHook.observer?(transaction, postbox.mediaBox, .deleted, [promise])
                        transaction.deleteMessages([promise.id], forEachMedia: nil)
                    }
                    _ = transaction.addMessages([message(7, 0, "Shu kartaga tashlang: 8600 0000 0000 0002")], location: .UpperHistoryBlock)
                    transaction.removeHole(peerId: chat, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... Int32.max)
                }.start()
            })
        })
    }

    func tryRulesOnStoredChats() {
        guard ProcessInfo.processInfo.environment["MESSENGER_RULES_TRIAL"] == "1" else { return }
        let accounts = sharedContext.get() |> take(1) |> mapToSignal { $0.activeAccounts } |> map { $0.accounts.map(\.1) } |> filter { !$0.isEmpty } |> take(1) |> delay(10, queue: .concurrentDefaultQueue())
        _ = accounts.start(next: { accounts in
            for (number, account) in accounts.enumerated() { self.tryRules(account, number: number) }
        })
    }

    private func tryRules(_ account: Account, number: Int) {
        let trial = RuleTrial(file: profile.appendingPathComponent("rules-trial-\(number).json"))
        let hidden = HiddenChatsContext.context(for: account).visibility |> map { $0.hiddenPeerIds.union($0.privatePeerIds ?? []) } |> take(1)
        let queue = Queue(name: "RuleTrial", qos: .utility)
        trial.save()
        _ = (hidden |> mapToSignal { hidden in
            account.postbox.transaction { transaction in
                transaction.chatListGetAllPeerIds().filter { !hidden.contains($0) && AssistantDealReader.isPerson(transaction.getPeer($0), account: account.peerId) }
            }
        } |> inOrder(on: queue)).start(next: { chats in
            trial.allChats = chats.count
            trial.save()
            self.tryRules(account, chats[...], trial, queue)
        })
    }

    private func tryRules(_ account: Account, _ chats: ArraySlice<PeerId>, _ trial: RuleTrial, _ queue: Queue) {
        guard let chat = chats.first else {
            trial.isDone = true
            trial.save()
            return
        }
        let stored = account.postbox.transaction { transaction -> (messages: [Message], isKnown: Bool, spent: Double)? in
            let rules = ArchiveChatRules(transaction.getPeerCachedData(peerId: chat))
            guard !rules.protectsMessages, !rules.deletesMessages else { return nil }
            let began = CACurrentMediaTime()
            let messages = AssistantDealReader.stored(transaction, chat)
            return (messages, rules.isKnown, CACurrentMediaTime() - began)
        }
        let events = read { try $0.events(account: account.peerId.toInt64(), chat: chat.toInt64(), after: nil, limit: Self.mostChatRecords) }
        _ = (combineLatest(stored, events) |> take(1) |> inOrder(on: queue)).start(next: { stored, events in
            if let stored {
                let began = CACurrentMediaTime()
                trial.add(AssistantDealReader(content: \.archivedContent).messages(stored: stored.messages, events: events ?? []), reading: stored.spent)
                trial.slowestRules = max(trial.slowestRules, CACurrentMediaTime() - began)
                trial.unknownChats += stored.isKnown ? 0 : 1
            }
            if chats.count % 20 == 0 { trial.save() }
            queue.async { self.tryRules(account, chats.dropFirst(), trial, queue) }
        })
    }
}

private final class RuleTrial {
    private struct Count {
        var warnings = 0
        var chats = 0
        var lastWeek = 0
        var lastMonth = 0
    }

    var allChats = 0
    var isDone = false
    var unknownChats = 0
    var slowestRules = 0.0
    private let file: URL
    private var slowestReading = 0.0
    private var chats = 0
    private var messages = 0
    private var ownMessages = 0
    private var longestChat = 0
    private var cards = 0
    private var cardsWithoutCheckDigit = 0
    private var withAmounts = 0
    private var edited = 0
    private var deleted = 0
    private var counts = [RiskRule: Count]()

    init(file: URL) {
        self.file = file
    }

    func save() {
        try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted]).write(to: file)
    }

    func add(_ messages: [DealMessage], reading: Double) {
        chats += 1
        slowestReading = max(slowestReading, reading)
        self.messages += messages.count
        longestChat = max(longestChat, messages.count)
        ownMessages += messages.filter { !$0.isIncoming }.count
        edited += messages.filter { $0.versions.count > 1 }.count
        deleted += messages.filter { $0.deletedAt != nil }.count
        let texts = messages.compactMap(\.versions.last?.text)
        let cards = Set(texts.flatMap(\.cards))
        self.cards += cards.count
        cardsWithoutCheckDigit += cards.filter { !$0.hasCheckDigit }.count
        withAmounts += texts.filter { !$0.amounts.isEmpty }.count
        for rule in RiskRule.allCases {
            note(rule, RiskRules.warnings(in: messages, rules: [rule]).map(\.changedAt))
        }
        var check = SendingCheck()
        var questions = [RiskRule: [Int32]]()
        for message in messages.sorted(by: { ($0.sentAt, $0.id) < ($1.sentAt, $1.id) }) {
            if !message.isIncoming, let text = message.versions.first?.text {
                for rule in [RiskRule.cardBeforeSending, .sumBeforeSending] where check.question(text, at: message.sentAt, rules: [rule]) != nil {
                    questions[rule, default: []].append(message.sentAt)
                }
            }
            check.note(message)
        }
        for (rule, times) in questions { note(rule, times) }
    }

    private func note(_ rule: RiskRule, _ times: [Int32]) {
        guard !times.isEmpty else { return }
        let now = Int32(Date().timeIntervalSince1970)
        var count = counts[rule] ?? Count()
        count.warnings += times.count
        count.chats += 1
        count.lastWeek += times.filter { now - $0 <= 7 * 86_400 }.count
        count.lastMonth += times.filter { now - $0 <= 30 * 86_400 }.count
        counts[rule] = count
    }

    private var report: [String: Any] {
        let rules = Dictionary(uniqueKeysWithValues: RiskRule.allCases.map { rule in
            let count = counts[rule] ?? Count()
            return (rule.rawValue, ["warnings": count.warnings, "chats": count.chats, "lastWeek": count.lastWeek, "lastMonth": count.lastMonth])
        })
        return [
            "isDone": isDone, "allChats": allChats, "chats": chats, "chatsWithUnknownSettings": unknownChats, "messages": messages, "ownMessages": ownMessages, "longestChat": longestChat, "messagesWithAmounts": withAmounts,
            "edited": edited, "deleted": deleted, "cards": cards, "cardsWithoutCheckDigit": cardsWithoutCheckDigit, "rules": rules,
            "slowestReadingMs": (slowestReading * 1_000).rounded(), "slowestRulesMs": (slowestRules * 1_000).rounded(),
        ]
    }
}
#endif
