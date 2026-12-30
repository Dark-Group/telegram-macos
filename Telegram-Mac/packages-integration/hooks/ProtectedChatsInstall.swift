import ApiCredentials
import AppKit
import AssistantUI
import BasicAlerts
import HiddenChats
import InputDataUI
import LocalAnimations
import Localization
import LoomNative
import PasscodeUI
import Postbox
import ProtectedChats
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit
import WidgetUI

final class ProtectedChatsDoor {
    static let shared = ProtectedChatsDoor()

    private static let tick: TimeInterval = 5
    private static let input: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]

    private var store: ProtectedChatsStore?
    private var session = ProtectedSession(limit: 0)
    private let isOpen = ValuePromise(false, ignoreRepeated: true)
    private let unread = Atomic<(account: PeerId, count: Int)?>(value: nil)
    private let disposables = DisposableSet()
    private var check: PasscodeCheck?
    private var monitor: Any?
    private var timer: Foundation.Timer?
    private var hasEntered = false

    func install(_ sharedContext: SharedAccountContext) {
        guard store == nil else { return }
        let store = ProtectedChatsStore(sharedContext.accountManager)
        self.store = store
        #if DEBUG
        listenToTests()
        #endif
        HiddenChatsEntry.shared.protectedPeerIds = { Set(store.chats(of: $0)) }
        PasscodeCheck.beforeWeakening = { [weak self] context, isPasscodeOff, weaken in self?.askBeforeWeakening(context, isPasscodeOff, weaken) }
        ProtectedChatsHooks.shared = ProtectedChatsHooks(state: { [weak self] in self?.state($0) ?? .never() }, change: { [weak self] in self?.change($0, $1) })
        disposables.add((store.settings |> deliverOnMainQueue).start(next: { [weak self] settings in
            self?.session.limit = TimeInterval(settings.minutes) * 60
        }))
        let unread = unread
        disposables.add((sharedContext.activeAccounts |> mapToSignal { accounts -> Signal<(account: PeerId, count: Int)?, NoError> in
            guard let account = accounts.primary else { return .single(nil) }
            return Self.unread(account, store) |> map { (account.peerId, $0) }
        }).start(next: { _ = unread.swap($0) }))
    }

    private static func unread(_ account: Account, _ store: ProtectedChatsStore) -> Signal<Int, NoError> {
        let hidden = HiddenChatsContext.context(for: account)
        return combineLatest(store.settings, hidden.visibility)
        |> map { settings, _ -> Set<PeerId> in
            let chats = Set(settings.chats(of: account.peerId.toInt64()).map { PeerId($0) })
            let ofPhrases = Set(HiddenChatsStorage.cachedSettings(userId: account.peerId)?.peerIds ?? []).subtracting(chats)
            return hidden.withAssociated(chats).subtracting(ofPhrases)
        }
        |> distinctUntilChanged
        |> mapToSignal { chats -> Signal<Int, NoError> in
            guard !chats.isEmpty else { return .single(0) }
            return account.postbox.unreadMessageCountsView(items: chats.map { .peer(id: $0, handleThreads: true) })
            |> map { view in chats.reduce(0) { $0 + Int(view.count(for: .peer(id: $1, handleThreads: true)) ?? 0) } }
        }
    }

    private static func now() -> TimeInterval {
        return TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1_000_000_000)
    }

    var isInside: Bool {
        return HiddenChatsContext.all().contains { $0.activeSlotIndex == HiddenChatsEntry.protectedSlot }
    }

    func headerItem(_ context: any AccountContextProtocol) -> ContextMenuItem? {
        guard let context = main(context), let store else { return nil }
        if isInside {
            return ContextMenuItem(L.assistant.protectedLock, handler: { [weak self] in self?.close(animated: true) }, itemImage: MenuAnimation.menu_lock.value)
        }
        guard !store.chats(of: context.peerId).isEmpty, !HiddenChatsContext.context(for: context.account).isPrivate else { return nil }
        let unread = unread.with { $0.flatMap { $0.account == context.peerId ? $0.count : nil } ?? 0 }
        return ContextMenuItem(unread > 0 ? "\(L.assistant.protectedTitle) · \(unread)" : L.assistant.protectedTitle, handler: { [weak self, weak context] in
            if let context { self?.open(context) }
        }, itemImage: MenuAnimation.menu_lock.value)
    }

    func chatItem(_ context: any AccountContextProtocol, _ chat: PeerId) -> ContextMenuItem? {
        guard let context = main(context), let store, store.current?.isOn == true, chat != context.peerId else { return nil }
        let hidden = HiddenChatsContext.context(for: context.account)
        if isInside {
            let owners = store.chats(of: context.peerId).filter { hidden.withAssociated([$0]).contains(chat) }
            guard !owners.isEmpty else { return nil }
            return ContextMenuItem(L.assistant.protectedTakeOut, handler: { [weak self, weak context] in
                if let context { self?.takeOut(owners, context) }
            }, itemImage: MenuAnimation.menu_show.value)
        }
        guard !hidden.isPrivate, !hidden.current.hiddenPeerIds.contains(chat) else { return nil }
        return ContextMenuItem(L.assistant.protectedProtect, handler: { [weak self, weak context] in
            if let context { self?.protect(chat, context) }
        }, itemImage: MenuAnimation.menu_lock.value)
    }

    func card(_ card: WidgetHiddenSpaceCard?) -> WidgetHiddenSpaceCard? {
        guard isInside, let card else { return card }
        return WidgetHiddenSpaceCard(explain: {}, hideChats: card.hideChats, leave: { [weak self] in self?.close(animated: true) }, screen: "widget.protectedspace")
    }

    func close(animated: Bool = false) {
        let isInside = isInside
        end()
        if isInside { HiddenChatsCoordinator.shared.leaveAll(animated: animated) }
    }

    func end() {
        let check = check
        self.check = nil
        check?.cancel()
        session.close()
        hasEntered = false
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        timer?.invalidate()
        timer = nil
        isOpen.set(false)
    }

    private func main(_ context: any AccountContextProtocol) -> AccountContext? {
        guard let context = context as? AccountContext, appDelegate?.currentApplicationContext?.context === context else { return nil }
        return context
    }

    private func pass(_ context: AccountContext, _ heading: String, isChange: Bool, whenStuck: @escaping () -> Void = {}, then action: @escaping () -> Void) {
        if !isChange, session.isOpen, !session.isOver(at: Self.now()) {
            action()
            return
        }
        check?.cancel()
        check = PasscodeCheck(context, heading: heading, reason: isChange ? L.assistant.protectedReasonChange : L.assistant.protectedReasonOpen) { [weak self] answer in
            self?.check = nil
            switch answer {
            case .passed, .noPasscode: action()
            case .stuck: whenStuck()
            case .cancelled: break
            }
        }
    }

    private func begin() {
        session.open(at: Self.now())
        isOpen.set(true)
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: Self.input) { [weak self] event in
            guard let self, self.session.isOpen, !self.session.use(at: Self.now()) else { return event }
            self.close()
            return nil
        }
        let timer = Foundation.Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func look() {
        if session.isOver(at: Self.now()) {
            close()
        } else if hasEntered, !isInside {
            end()
        }
    }

    func open(_ context: AccountContext) {
        pass(context, L.assistant.protectedOpen, isChange: false) { [weak self, weak context] in
            guard let self, let context, let store = self.store, self.main(context) != nil else { return }
            self.begin()
            let slot = ProtectedSpaceSlot(account: context.peerId, store: store) { [weak self, weak context] chats in
                if let context { self?.takeOut(chats, context) }
            }
            HiddenChatsEntry.shared.enter?(context.account, slot, context.bindings.mainViewController.chatList.genericView.searchView)
            self.hasEntered = self.isInside
        }
    }

    private func protect(_ chat: PeerId, _ context: AccountContext) {
        _ = (context.sharedContext.accountManager.accessChallengeData() |> take(1) |> deliverOnMainQueue).start(next: { [weak self, weak context] challenge in
            guard let self, let context, let store = self.store else { return }
            guard challenge.data.isLockable else {
                Self.askForPasscode(context)
                return
            }
            guard store.current?.count == 0 else {
                self.hide(chat, context)
                return
            }
            verifyAlert_button(for: context.window, header: L.assistant.protectedFirstTitle, information: L.assistant.protectedFirstInfo, ok: L.assistant.protectedFirstOK, successHandler: { [weak self, weak context] _ in
                if let context { self?.hide(chat, context) }
            })
        })
    }

    private static func askForPasscode(_ context: AccountContext) {
        verifyAlert_button(for: context.window, header: L.assistant.protectedNoPasscodeTitle, information: L.assistant.protectedNoPasscodeInfo, ok: L.assistant.protectedNoPasscodeOK, successHandler: { [weak context] _ in
            if let context { LoomScreens.open("settings.passcode_settings", context: context, presentation: .push) }
        })
    }

    private func hide(_ chat: PeerId, _ context: AccountContext) {
        guard let store, store.current?.isOn == true, main(context) != nil else { return }
        let hidden = HiddenChatsContext.context(for: context.account)
        guard !hidden.isPrivate else { return }
        store.set(store.chats(of: context.peerId) + [chat], of: context.peerId)
        _ = (hidden.visibility |> filter { _ in hidden.current.hiddenPeerIds.contains(chat) } |> take(1) |> deliverOnMainQueue).start(next: { [weak context] _ in
            guard let context else { return }
            let chats = hidden.withAssociated([chat])
            appDelegate?.supportAccountContextValue?.leaveChats(chats, accountId: context.account.id)
            HiddenChatsCoordinator.shared.closeHiddenOverlays(context: context, peerIds: chats)
            HiddenChatsCoordinator.shared.reconcilePins(context: context)
            if let app = appDelegate?.currentApplicationContext, app.context === context { app.updateHiddenChatsMode(false, card: nil) }
            showModalText(for: context.window, text: L.assistant.protectedDone)
        })
    }

    private func takeOut(_ chats: [PeerId], _ context: AccountContext) {
        pass(context, L.assistant.protectedCheckTakeOut, isChange: true) { [weak self] in
            guard let store = self?.store else { return }
            let hidden = HiddenChatsContext.context(for: context.account)
            if hidden.activeSlotIndex == HiddenChatsEntry.protectedSlot {
                store.permit(chats) { _ = hidden.unhide(chats).start() }
            } else {
                store.set(store.chats(of: context.peerId).filter { !chats.contains($0) }, of: context.peerId)
            }
        }
    }

    private func turnOff(_ context: AccountContext) {
        guard let store, let count = store.current?.count, count > 0 else {
            store?.change { $0.isOn = false }
            return
        }
        verifyAlert_button(for: context.window, header: L.assistant.protectedOffTitle, information: L.assistant.protectedOffInfo("\(count)"), ok: L.assistant.protectedOffOK, successHandler: { [weak self, weak context] _ in
            guard let self, let context else { return }
            self.pass(context, L.assistant.protectedOffTitle, isChange: true) { [weak self] in
                self?.close()
                store.change { settings in
                    settings.accountIds.forEach { settings.set([], of: $0) }
                    settings.isOn = false
                }
            }
        })
    }

    private func askBeforeWeakening(_ context: any AccountContextProtocol, _ isPasscodeOff: Bool, _ weaken: @escaping () -> Void) {
        guard let context = context as? AccountContext, let count = store?.current?.count, count > 0 else {
            weaken()
            return
        }
        guard isPasscodeOff else {
            pass(context, L.assistant.protectedCheckLock, isChange: true, whenStuck: weaken, then: weaken)
            return
        }
        verifyAlert_button(for: context.window, header: L.assistant.protectedPasscodeOffTitle, information: L.assistant.protectedPasscodeOffInfo("\(count)"), ok: L.assistant.protectedPasscodeOffOK, successHandler: { [weak self, weak context] _ in
            if let context { self?.pass(context, L.assistant.protectedPasscodeOffTitle, isChange: true, then: weaken) }
        })
    }

    private func change(_ context: any AccountContextProtocol, _ change: ProtectedChatsChange) {
        guard let store, let context = context as? AccountContext else { return }
        switch change {
        case .turnOn:
            _ = (context.sharedContext.accountManager.accessChallengeData() |> take(1) |> deliverOnMainQueue).start(next: { [weak context] challenge in
                if challenge.data.isLockable {
                    store.change { $0.isOn = true }
                } else if let context {
                    Self.askForPasscode(context)
                }
            })
        case .turnOff:
            turnOff(context)
        case let .minutes(minutes):
            guard let current = store.current?.minutes else { return }
            let apply = { store.change { $0.setMinutes(Int32(clamping: minutes)) } }
            if minutes > Int(current) {
                pass(context, L.assistant.protectedCheckTime, isChange: true, then: apply)
            } else {
                apply()
            }
        case .show:
            pass(context, L.assistant.protectedOpen, isChange: false) { [weak self] in self?.begin() }
        case .lock:
            close()
        case let .takeOut(chat):
            takeOut([chat], context)
        }
    }

    private func state(_ context: any AccountContextProtocol) -> Signal<ProtectedChatsState, NoError> {
        guard let store else { return .never() }
        let account = context.account
        return combineLatest(store.settings, isOpen.get(), context.sharedContext.accountManager.accessChallengeData()) |> mapToSignal { settings, isOpen, challenge in
            let chats = settings.chats(of: account.peerId.toInt64()).map { PeerId($0) }
            let names: Signal<[ProtectedChatsState.Chat]?, NoError> = !isOpen ? .single(nil) : account.postbox.transaction { transaction in
                chats.map { ProtectedChatsState.Chat(id: $0, name: transaction.getPeer($0)?.debugDisplayTitle ?? "") }
            }
            return names |> map { ProtectedChatsState(isOn: settings.isOn, minutes: Int(settings.minutes), times: ProtectedChatsSettings.times.map { Int($0) }, count: chats.count, hasPasscode: challenge.data.isLockable, chats: $0) }
        } |> afterDisposed { [weak self] in
            DispatchQueue.main.async { self?.endUnlessInside() }
        }
    }

    private func endUnlessInside() {
        if !isInside { end() }
    }
}

#if DEBUG
extension ProtectedChatsDoor {
    private func listenToTests() {
        guard ApiEnvironment.isolatedTestProfile != nil, ProcessInfo.processInfo.environment["MESSENGER_PROTECTED_TEST"] == "1" else { return }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.modifierFlags.contains([.command, .shift]), let context = appDelegate?.currentApplicationContext?.context else { return event }
            let chat = (context.bindings.rootNavigation().controller as? ChatController)?.chatInteraction.peerId
            let items = (header: self.headerItem(context), chat: chat.flatMap { self.chatItem(context, $0) })
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "y": items.header?.handler?()
            case "u": items.chat?.handler?()
            case "j": Self.receive("Test \(Int(Date().timeIntervalSince1970))", context.account)
            case "k": chat.map { appDelegate?.supportAccountContextValue?.openChat(peerId: $0, parent: context) }
            case "p": appDelegate?.enumerateExternalChatContexts { $0.bindings.rootNavigation().push(ChatController(context: $0, chatLocation: .peer(OfflineAccountSeed.friendId))) }
            case "1": self.change(context, .minutes(1))
            case "2": self.change(context, .minutes(15))
            case "i": break
            default: return event
            }
            var windows = [String]()
            appDelegate?.enumerateExternalChatContexts { windows.append("\(($0.bindings.rootNavigation().controller as? ChatController)?.chatInteraction.peerId.id._internalGetInt64Value() ?? 0) of \($0.bindings.rootNavigation().stackCount)") }
            NSLog("Protected test: header [%@] chat [%@] inside %d session %d minutes %d hidden %d windows %@", items.header?.title ?? "-", items.chat?.title ?? "-", self.isInside ? 1 : 0, self.session.isOpen ? 1 : 0, self.store?.current?.minutes ?? 0, HiddenChatsContext.context(for: context.account).current.hiddenPeerIds.count, "\(windows)")
            return nil
        }
    }

    private static func receive(_ text: String, _ account: Account) {
        let chat = OfflineAccountSeed.friendId, time = Int32(Date().timeIntervalSince1970)
        _ = account.postbox.transaction { transaction in
            transaction.addMessages([StoreMessage(id: MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: time % 1_000_000 + 10_000), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: time, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: chat, text: text, attributes: [], media: [])], location: .UpperHistoryBlock)
            let count = transaction.getCombinedPeerReadState(chat)?.count ?? 0
            transaction.resetIncomingReadStates([chat: [Namespaces.Message.Cloud: .idBased(maxIncomingReadId: 1, maxOutgoingReadId: 1, maxKnownId: time % 1_000_000 + 10_000, count: count + 1, markedUnread: false)]])
            for group in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                for hole in transaction.allChatListHoles(groupId: group) { transaction.replaceChatListHole(groupId: group, index: hole.index, hole: nil) }
            }
        }.start()
    }
}
#endif
