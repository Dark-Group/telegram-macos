import ApiCredentials
import AppKit
import AssistantUI
import AudioPlayerCore
import BasicAlerts
import ChatListUI
import GalleryUI
import HiddenChats
import InAppSettings
import InputDataUI
import InstantPageUI
import LocalAnimations
import Localization
import LoomNative
import NotificationsCore
import PasscodeUI
import Postbox
import ProtectedChats
import Quartz
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TelegramUtils
import TGUIKit
import WidgetUI

final class ProtectedChatsDoor {
    enum Level: CaseIterable {
        case off
        case locked
        case out

        var title: String {
            switch self {
            case .off: return L.assistant.protectedLevelOff
            case .locked: return L.assistant.protectedLevelLocked
            case .out: return L.assistant.protectedLevelOut
            }
        }
    }

    static let shared = ProtectedChatsDoor()

    private static let tick: TimeInterval = 5
    private static let input: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]

    private var store: ProtectedChatsStore?
    private var session = ProtectedSession(limit: 0)
    private let unread = Atomic<(account: PeerId, count: Int)?>(value: nil)
    private let disposables = DisposableSet()
    private var check: PasscodeCheck?
    private var monitor: Any?
    private var timer: Foundation.Timer?
    private var hasEntered = false
    private var isHiding = false
    private var settingsPages = 0
    private let pages = NSMapTable<ViewController, LockedChatPage>.weakToStrongObjects()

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
        MajorNavigationController.holds = { [weak self] in self?.holds($0, $1, $2, $3, $4, $5) ?? false }
        LockedChats.holds = { [weak self] in self?.holds($0, $1, $2, $3) ?? false }
        let locked = sharedContext.activeAccounts |> mapToSignal { accounts -> Signal<[PeerId: Set<PeerId>], NoError> in
            return combineLatest(accounts.accounts.map { account in HiddenChatsContext.context(for: account.1).locked.value |> map { (account.1.peerId, $0) } }) |> map { Dictionary($0, uniquingKeysWith: { $1 }) }
        } |> distinctUntilChanged
        var known: [PeerId: Set<PeerId>]?
        disposables.add((locked |> deliverOnMainQueue).start(next: { [weak self] chats in
            let added = known.map { known in Set(chats.flatMap { $0.value.subtracting(known[$0.key] ?? []) }) } ?? []
            known = chats
            if !added.isEmpty { UNUserNotifications.current?.clearNotifies(peerIds: added.union([repliesPeerId])) }
            self?.lockedChatsChanged(hasNew: !added.isEmpty)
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

    func headerItems(_ context: any AccountContextProtocol) -> [ContextMenuItem] {
        guard let context = main(context), let store else { return [] }
        let lock = ContextMenuItem(L.assistant.protectedLock, handler: { [weak self] in self?.close(animated: true) }, itemImage: MenuAnimation.menu_lock.value)
        if isInside { return [lock] }
        var items = session.isOpen ? [lock] : []
        guard !store.chats(of: context.peerId).isEmpty, !HiddenChatsContext.context(for: context.account).isPrivate else { return items }
        let unread = unread.with { $0.flatMap { $0.account == context.peerId ? $0.count : nil } ?? 0 }
        items.insert(ContextMenuItem(unread > 0 ? "\(L.assistant.protectedTitle) · \(unread)" : L.assistant.protectedTitle, handler: { [weak self, weak context] in
            if let context { self?.open(context) }
        }, itemImage: MenuAnimation.menu_lock.value), at: 0)
        return items
    }

    func chatItem(_ context: any AccountContextProtocol, _ chat: PeerId) -> ContextMenuItem? {
        guard let context = main(context), let level = level(of: chat, context) else { return nil }
        let item = ContextMenuItem(L.assistant.protectedProtect, itemImage: MenuAnimation.menu_lock.value)
        let submenu = ContextMenu()
        for choice in Level.allCases {
            submenu.addItem(ContextMenuItem(choice.title, handler: { [weak self, weak context] in
                if let context { self?.move(chat, to: choice, context) }
            }, state: choice == level ? .on : nil))
        }
        item.submenu = submenu
        return item
    }

    private func level(of chat: PeerId, _ context: AccountContext) -> Level? {
        guard let store, store.current?.isOn == true, chat != context.peerId else { return nil }
        let hidden = HiddenChatsContext.context(for: context.account)
        if isInside { return owners(of: chat, context).isEmpty ? nil : .out }
        guard !hidden.isPrivate, !hidden.current.hiddenPeerIds.contains(chat) else { return nil }
        return store.locked(of: context.peerId).contains(chat) || !hidden.locked.owners(of: chat).isEmpty ? .locked : .off
    }

    private func owners(of chat: PeerId, _ context: AccountContext) -> [PeerId] {
        let hidden = HiddenChatsContext.context(for: context.account)
        return store?.chats(of: context.peerId).filter { hidden.withAssociated([$0]).contains(chat) } ?? []
    }

    private func move(_ chat: PeerId, to level: Level, _ context: AccountContext) {
        guard let current = self.level(of: chat, context), current != level else { return }
        let locked = HiddenChatsContext.context(for: context.account).locked.owners(of: chat)
        switch (current, level) {
        case (.out, .off): takeOut(owners(of: chat, context), context)
        case (.out, .locked): takeOut(owners(of: chat, context), context, keepsLock: true)
        case (.locked, .off): takeOut(locked.isEmpty ? [chat] : locked, context)
        case (.locked, .out): locked.isEmpty ? protect([chat], .out, context) : protect(locked, .out, context)
        default: protect([chat], level, context)
        }
    }

    func card(_ card: WidgetHiddenSpaceCard?) -> WidgetHiddenSpaceCard? {
        guard isInside, let card else { return card }
        return WidgetHiddenSpaceCard(explain: {}, hideChats: card.hideChats, leave: { [weak self] in self?.close(animated: true) }, screen: "widget.protectedspace")
    }

    func close(animated: Bool = false, keepsCheck: Bool = false) {
        let isInside = isInside
        end(keepsCheck: keepsCheck)
        if isInside { HiddenChatsCoordinator.shared.leaveAll(animated: animated) }
    }

    func end(keepsCheck: Bool = false) {
        if !keepsCheck {
            let check = check
            self.check = nil
            check?.cancel()
        }
        let showedLockedChats = session.showsLockedChats, wasOpen = session.isOpen
        session.close()
        hasEntered = false
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        timer?.invalidate()
        timer = nil
        LockedChats.isOpen = false
        closeLockedChats(dropsWaiting: showedLockedChats, overlays: wasOpen)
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
        LockedChats.isOpen = true
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: Self.input) { [weak self] event in
            guard let self, self.session.isOpen else { return event }
            let isShown = self.isShown
            guard self.session.isOver(at: Self.now()) else {
                if isShown { _ = self.session.use(at: Self.now()) }
                return event
            }
            self.close(keepsCheck: !isShown)
            return isShown ? nil : event
        }
        let timer = Foundation.Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func look() {
        if session.isOver(at: Self.now()) {
            close(keepsCheck: !isShown)
        } else if hasEntered, !isInside {
            hasEntered = false
            endUnlessNeeded()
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

    private func protect(_ chats: [PeerId], _ level: Level, _ context: AccountContext) {
        _ = (context.sharedContext.accountManager.accessChallengeData() |> take(1) |> deliverOnMainQueue).start(next: { [weak self, weak context] challenge in
            guard let self, let context, let store = self.store else { return }
            guard challenge.data.isLockable else {
                Self.askForPasscode(context)
                return
            }
            guard level == .locked else {
                self.askFirst(store.current?.count == 0, L.assistant.protectedFirstTitle, L.assistant.protectedFirstInfo, L.assistant.protectedFirstOK, context) { self.hide(chats, context) }
                return
            }
            self.unlessCommunity(chats, context) {
                self.askFirst(store.current?.lockedCount == 0, L.assistant.lockedFirstTitle, L.assistant.lockedFirstInfo, L.assistant.lockedFirstOK, context) { self.lock(chats, context) }
            }
        })
    }

    private func askFirst(_ isFirst: Bool, _ title: String, _ info: String, _ ok: String, _ context: AccountContext, _ action: @escaping () -> Void) {
        guard isFirst else {
            action()
            return
        }
        verifyAlert_button(for: context.window, header: title, information: info, ok: ok, successHandler: { _ in action() })
    }

    private func unlessCommunity(_ chats: [PeerId], _ context: AccountContext, _ action: @escaping () -> Void) {
        _ = (context.account.postbox.transaction { transaction in chats.contains { transaction.getPeer($0) is TelegramCommunity } } |> deliverOnMainQueue).start(next: { [weak context] isCommunity in
            guard isCommunity else {
                action()
                return
            }
            if let context { showModalText(for: context.window, text: L.assistant.lockedCommunity) }
        })
    }

    private func lock(_ chats: [PeerId], _ context: AccountContext) {
        guard let store, store.current?.isOn == true else { return }
        store.setLocked(store.locked(of: context.peerId) + chats, of: context.peerId)
        showModalText(for: context.window, text: L.assistant.lockedTitle)
    }

    private static func askForPasscode(_ context: AccountContext) {
        verifyAlert_button(for: context.window, header: L.assistant.protectedNoPasscodeTitle, information: L.assistant.protectedNoPasscodeInfo, ok: L.assistant.protectedNoPasscodeOK, successHandler: { [weak context] _ in
            if let context { LoomScreens.open("settings.passcode_settings", context: context, presentation: .push) }
        })
    }

    private func hide(_ chats: [PeerId], _ context: AccountContext) {
        guard let store, store.current?.isOn == true, main(context) != nil else { return }
        let hidden = HiddenChatsContext.context(for: context.account)
        guard !hidden.isPrivate else { return }
        isHiding = true
        store.set(store.chats(of: context.peerId) + chats, of: context.peerId)
        _ = (hidden.visibility |> filter { $0.hiddenPeerIds.isSuperset(of: chats) } |> take(1) |> deliverOnMainQueue).start(next: { [weak self, weak context] _ in
            self?.isHiding = false
            guard let context else { return }
            let chats = hidden.withAssociated(Set(chats))
            appDelegate?.supportAccountContextValue?.leaveChats(chats, accountId: context.account.id)
            HiddenChatsCoordinator.shared.closeHiddenOverlays(context: context, peerIds: chats)
            HiddenChatsCoordinator.shared.reconcilePins(context: context)
            if let app = appDelegate?.currentApplicationContext, app.context === context { app.updateHiddenChatsMode(false, card: nil) }
            showModalText(for: context.window, text: L.assistant.protectedDone)
        })
    }

    private func takeOut(_ chats: [PeerId], _ context: AccountContext, keepsLock: Bool = false) {
        if keepsLock {
            unlessCommunity(chats, context) { [weak self] in self?.takeOutAfterCheck(chats, context, keepsLock: true) }
        } else {
            takeOutAfterCheck(chats, context, keepsLock: false)
        }
    }

    private func takeOutAfterCheck(_ chats: [PeerId], _ context: AccountContext, keepsLock: Bool) {
        let isLocked = store?.locked(of: context.peerId).contains(where: chats.contains) == true
        pass(context, isLocked ? L.assistant.lockedCheckRemove : L.assistant.protectedCheckTakeOut, isChange: true) { [weak self] in
            guard let store = self?.store else { return }
            let hidden = HiddenChatsContext.context(for: context.account)
            if isLocked {
                store.setLocked(store.locked(of: context.peerId).filter { !chats.contains($0) }, of: context.peerId)
                return
            }
            if keepsLock { store.setLocked(store.locked(of: context.peerId) + chats, of: context.peerId) }
            if hidden.activeSlotIndex == HiddenChatsEntry.protectedSlot {
                store.permit(chats) { _ = hidden.unhide(chats).start() }
            } else {
                store.set(store.chats(of: context.peerId).filter { !chats.contains($0) }, of: context.peerId)
            }
        }
    }

    private func turnOff(_ context: AccountContext) {
        guard let store, let current = store.current, current.count + current.lockedCount > 0 else {
            store?.change { $0.isOn = false }
            return
        }
        verifyAlert_button(for: context.window, header: L.assistant.protectedOffTitle, information: L.assistant.protectedOffInfo("\(current.count)", "\(current.lockedCount)"), ok: L.assistant.protectedOffOK, successHandler: { [weak self, weak context] _ in
            guard let self, let context else { return }
            self.pass(context, L.assistant.protectedOffTitle, isChange: true) { [weak self] in
                self?.close()
                store.change { settings in
                    settings.removeAll()
                    settings.isOn = false
                }
            }
        })
    }

    private func askBeforeWeakening(_ context: any AccountContextProtocol, _ isPasscodeOff: Bool, _ weaken: @escaping () -> Void) {
        guard let context = context as? AccountContext, let count = store?.current.map({ $0.count + $0.lockedCount }), count > 0 else {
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
        return combineLatest(store.settings, LockedChats.opened, context.sharedContext.accountManager.accessChallengeData()) |> mapToSignal { settings, isOpen, challenge in
            let hidden = settings.chats(of: account.peerId.toInt64()).map { PeerId($0) }
            let locked = settings.locked(of: account.peerId.toInt64()).map { PeerId($0) }
            let names: Signal<[PeerId: String]?, NoError> = !isOpen ? .single(nil) : account.postbox.transaction { transaction in
                Dictionary((hidden + locked).map { ($0, transaction.getPeer($0)?.debugDisplayTitle ?? "") }, uniquingKeysWith: { first, _ in first })
            }
            return names |> map { names in
                let rows = { (chats: [PeerId]) in names.map { names in chats.map { ProtectedChatsState.Chat(id: $0, name: names[$0] ?? "") } } }
                return ProtectedChatsState(isOn: settings.isOn, minutes: Int(settings.minutes), times: ProtectedChatsSettings.times.map { Int($0) }, count: hidden.count + locked.count, hasPasscode: challenge.data.isLockable, chats: rows(hidden), locked: rows(locked))
            }
        } |> beforeStarted { [weak self] in
            DispatchQueue.main.async { self?.settingsPages += 1 }
        } |> afterDisposed { [weak self] in
            DispatchQueue.main.async {
                self?.settingsPages -= 1
                self?.endUnlessNeeded()
            }
        }
    }

    private func endUnlessNeeded() {
        if !session.isNeeded(insideSpace: isInside, onSettingsPage: settingsPages > 0) { end() }
    }
}

extension ProtectedChatsDoor {
    private typealias Owner = (context: AccountContext, chat: PeerId)

    private static func owner(_ controller: ViewController) -> Owner? {
        if let chat = controller as? ChatController { return (chat.context, chat.chatLocation.peerId) }
        if let info = controller as? PeerInfoController { return (info.context, info.peerId) }
        guard let list = controller as? ChatListController else { return nil }
        switch list.mode {
        case let .forum(chat, _, _), let .savedMessagesChats(chat): return (list.context, chat)
        default: return nil
        }
    }

    private static func locked(_ account: Account) -> LockedChats {
        return HiddenChatsContext.context(for: account).locked
    }

    private static func firstLocked(_ navigation: NavigationViewController) -> (index: Int, controller: ViewController, owner: Owner)? {
        var found: (Int, ViewController, Owner)?
        navigation.enumerateControllers { controller, index in
            if let owner = owner(controller), locked(owner.context.account).current.contains(owner.chat) { found = (index, controller, owner) }
            return false
        }
        return found
    }

    private static func lockedPreviews(_ context: AccountContext) -> [ModalController] {
        return activeModalControllers(for: context.window).compactMap { $0 as? ModalController }.filter { modal in
            owner(modal.controller.controller).map { locked($0.context.account).current.contains($0.chat) } ?? false
        }
    }

    private static func archiveOverlays(_ context: AccountContext) -> [LoomModalController] {
        return activeModalControllers(for: context.window).compactMap { $0 as? LoomModalController }.filter { $0.screen.screenId.map(AssistantLoomScreens.showsOneMessage) ?? false }
    }

    private static func contexts() -> [AccountContext] {
        var contexts = [AccountContext]()
        appDelegate?.enumerateAccountContexts { contexts.append($0) }
        appDelegate?.enumerateExternalChatContexts { contexts.append($0) }
        return contexts
    }

    private static func navigations(_ context: AccountContext) -> [NavigationViewController] {
        return [context.bindings.rootNavigation()] + (context.isExternal ? [] : [context.bindings.mainViewController.effectiveNavigation])
    }

    private var isShown: Bool {
        return isInside || settingsPages > 0 || Self.contexts().contains { context in
            !Self.lockedPreviews(context).isEmpty || Self.navigations(context).contains { Self.firstLocked($0) != nil }
        }
    }

    private var isUsable: Bool {
        guard session.isOpen else { return false }
        guard session.isOver(at: Self.now()) else { return true }
        close()
        return false
    }

    private func showLocked(_ context: AccountContext) {
        LockedChats.clicked = nil
        begin()
        session.showLockedChat()
        context.window.isRestorable = false
    }

    private func holds(_ navigation: MajorNavigationController, _ controller: ViewController, _ animated: Bool, _ style: ViewControllerStyle?, _ clearStack: Bool, _ shouldPresent: @escaping () -> Bool) -> Bool {
        guard let (context, chat) = Self.owner(controller), Self.locked(context.account).contains(chat) else { return false }
        guard !isUsable else {
            showLocked(context)
            return false
        }
        let replaces = clearStack || (type(of: controller) == ChatController.self && !context.isExternal)
        show(chat, context, navigation, animated: animated, style: style, clearStack: replaces, staysUntilReplaced: replaces) { [weak navigation] in
            navigation?.push(controller, animated, style: style, clearStack: clearStack, while: shouldPresent)
        }
        return true
    }

    private func holds(_ context: AnyObject, _ chat: PeerId, _ showsPage: Bool, _ retry: @escaping () -> Void) -> Bool {
        guard let context = context as? AccountContext, Self.locked(context.account).contains(chat) else { return false }
        guard !isUsable else {
            showLocked(context)
            return false
        }
        if showsPage {
            show(chat, context, context.bindings.rootNavigation(), animated: false, style: nil, clearStack: true, staysUntilReplaced: false, retry)
        } else {
            ask(context, retry)
        }
        return true
    }

    private func ask(_ context: AccountContext, _ action: @escaping () -> Void) {
        pass(context, L.assistant.protectedOpen, isChange: false) { [weak self, weak context] in
            guard let self, let context else { return }
            self.showLocked(context)
            action()
        }
    }

    private func open(_ page: LockedChatPage, _ context: AccountContext) {
        let show = { [weak self, weak context] in
            guard let self, let context else { return }
            let navigation = context.bindings.rootNavigation()
            if !page.staysUntilReplaced, navigation.stackCount > 1, self.pages.object(forKey: navigation.controller) === page {
                navigation.removeImmediately(navigation.controller)
            }
            page.action()
        }
        if Self.locked(context.account).contains(page.chat) {
            ask(context, show)
        } else {
            show()
        }
    }

    private func makePage(_ chat: PeerId, _ context: AccountContext, staysUntilReplaced: Bool, _ action: @escaping () -> Void) -> (page: LockedChatPage, controller: ViewController)? {
        let name = context.account.postbox.transaction { $0.getPeer(chat)?.debugDisplayTitle ?? "" }
        let page = LockedChatPage(chat: chat, name: name, staysUntilReplaced: staysUntilReplaced, action: action, open: { [weak self, weak context] page in
            if let context { self?.open(page, context) }
        })
        guard let controller = LoomScreens.controller(LockedChatPage.id, context: context, native: ["page": page]) else { return nil }
        pages.setObject(page, forKey: controller)
        return (page, controller)
    }

    private func show(_ chat: PeerId, _ context: AccountContext, _ navigation: MajorNavigationController, animated: Bool, style: ViewControllerStyle?, clearStack: Bool, staysUntilReplaced: Bool, _ action: @escaping () -> Void) {
        let isClicked = LockedChats.clicked == chat
        LockedChats.clicked = nil
        let page: LockedChatPage
        if let shown = pages.object(forKey: navigation.controller), shown.chat == chat {
            page = shown
            if navigation.controller !== navigation.empty {
                page.staysUntilReplaced = staysUntilReplaced
                page.action = action
            }
        } else {
            guard let made = makePage(chat, context, staysUntilReplaced: staysUntilReplaced, action) else { return }
            page = made.page
            navigation.push(made.controller, animated, style: style, clearStack: clearStack)
            context.globalPeerHandler.set(.single(.peer(chat)))
        }
        if isClicked { open(page, context) }
    }

    private func lockedChatsChanged(hasNew: Bool) {
        if !isUsable {
            closeLockedChats(dropsWaiting: hasNew, overlays: hasNew)
        } else if isShown {
            session.showLockedChat()
        }
        guard !isHiding else { return }
        for context in Self.contexts() {
            guard let page = pages.object(forKey: context.bindings.rootNavigation().controller), !Self.locked(context.account).contains(page.chat) else { continue }
            open(page, context)
        }
    }

    private func closeLockedChats(dropsWaiting: Bool, overlays: Bool) {
        var chats = Set<PeerId>()
        for context in Self.contexts() {
            let locked = Self.locked(context.account).current
            guard !locked.isEmpty else { continue }
            chats.formUnion(locked)
            let navigation = context.bindings.rootNavigation()
            if dropsWaiting { Self.navigations(context).forEach { $0.dropWaitingPush() } }
            Self.lockedPreviews(context).forEach { $0.close() }
            if overlays { Self.archiveOverlays(context).forEach { $0.close() } }
            for list in Self.navigations(context).dropFirst() {
                if let found = Self.firstLocked(list) { list.to(index: found.index - 1) }
            }
            if let found = Self.firstLocked(navigation) { close(found.controller, found.owner.chat, at: found.index, navigation, context) }
        }
        guard overlays, !chats.isEmpty else { return }
        closeInstantView()
        let mayShow = { (shown: Set<PeerId>) in shown.isEmpty || !shown.isDisjoint(with: chats) }
        if let viewer, mayShow(viewer.shownChats) { closeGalleryViewer(false) }
        if mayShow(pipVideoChats) { closePipVideo() }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().close() }
        guard let player = appDelegate?.sharedApplicationContextValue?.sharedContext, let audio = player.getAudioPlayer() else { return }
        switch audio.currentSong?.entry {
        case let .song(message) where !LockedChats.holds(message, chats): return
        case .savedMusic: return
        default: player.endInlinePlayer(animated: false)
        }
    }

    private func close(_ controller: ViewController, _ chat: PeerId, at index: Int, _ navigation: MajorNavigationController, _ context: AccountContext) {
        closeAllModals(window: context.window)
        AppMenu.closeAll()
        let isRoot = index == 0, isProfile = controller is PeerInfoController
        let isForum = (controller as? ChatController)?.chatInteraction.peer?.isForum == true
        let made = makePage(chat, context, staysUntilReplaced: !isProfile && !isForum && !context.isExternal) { [weak context, weak navigation] in
            guard let context, let navigation else { return }
            if isRoot {
                let chat = ChatController(context: context, chatLocation: .peer(chat))
                navigation.empty = chat
                navigation.defaultEmpty = chat
            } else if isProfile {
                PeerInfoController.push(navigation: navigation, context: context, peerId: chat)
            } else if isForum {
                ForumUI.open(chat, addition: false, context: context)
            } else {
                navigateToChat(navigation: navigation, context: context, chatLocation: .peer(chat))
            }
        }
        if context.isExternal { appDelegate?.supportAccountContextValue?.setForumSidebar(context: context, owner: navigation.controller, controller: nil, open: false) }
        guard isRoot else {
            navigation.to(index: index - 1)
            made.map { navigation.push($0.controller, false, style: ViewControllerStyle.none) }
            context.globalPeerHandler.set(.single(.peer(chat)))
            return
        }
        guard let made else {
            appDelegate?.supportAccountContextValue?.close(peerId: chat, accountId: context.account.id)
            return
        }
        navigation.empty = made.controller
        navigation.defaultEmpty = made.controller
        navigation.gotoEmpty(false)
    }
}

#if DEBUG
extension ProtectedChatsDoor {
    private func listenToTests() {
        guard ApiEnvironment.isolatedTestProfile != nil, ProcessInfo.processInfo.environment["MESSENGER_PROTECTED_TEST"] == "1" else { return }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.modifierFlags.contains([.command, .shift]), let context = appDelegate?.currentApplicationContext?.context else { return event }
            let shown = context.bindings.rootNavigation().controller
            let chat = (shown as? ChatController)?.chatInteraction.peerId ?? self.pages.object(forKey: shown)?.chat
            let items = (header: self.headerItems(context), level: chat.flatMap { self.level(of: $0, context) })
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "y": items.header.first?.handler?()
            case "h": items.header.last?.handler?()
            case "u": chat.map { self.move($0, to: self.isInside ? .off : .out, context) }
            case "o": chat.map { self.move($0, to: .locked, context) }
            case "e": chat.map { self.move($0, to: .off, context) }
            case "b": ChatListRowItem.previewChat(peerId: OfflineAccountSeed.friendId, peer: nil, context: context)
            case "g": PeerInfoController.push(navigation: context.bindings.rootNavigation(), context: context, peerId: OfflineAccountSeed.friendId)
            case "j": Self.receive("Test \(Int(Date().timeIntervalSince1970))", context.account)
            case "k": chat.map { appDelegate?.supportAccountContextValue?.openChat(peerId: $0, parent: context) }
            case "p": appDelegate?.enumerateExternalChatContexts { $0.bindings.rootNavigation().push(ChatController(context: $0, chatLocation: .peer(OfflineAccountSeed.friendId))) }
            case "1": self.change(context, .minutes(1))
            case "2": self.change(context, .minutes(15))
            case "r":
                NSLog("Protected test: %@", LockedRowsCheck.run(context))
                NSLog("Protected test: %@", LockedRowsCheck.search(context))
            case "q": Self.addQuotes(context.account)
            case "c": AssistantLoomScreens.openCalendar(context)
            case "v": LoomScreens.open(AssistantLoomScreens.archive, context: context, state: ["chat": .string("")], presentation: .push)
            case "n": Self.notifications(context.account).forEach { NSLog("Protected test: notification %@", $0) }
            case "m": Self.addGroups(context.account)
            case "a": _ = updatePasscodeSettings(context.sharedContext.accountManager, { $0.withUpdatedTimeout(nil) }).start()
            case "i": break
            default: return event
            }
            var windows = [String]()
            appDelegate?.enumerateExternalChatContexts { windows.append("\(($0.bindings.rootNavigation().controller as? ChatController)?.chatInteraction.peerId.id._internalGetInt64Value() ?? 0) of \($0.bindings.rootNavigation().stackCount)") }
            let stack = "\(String(describing: type(of: shown))) of \(context.bindings.rootNavigation().stackCount)"
            NSLog("Protected test: header %@ level [%@] inside %d session %d minutes %d hidden %d locked %d page %d shown [%@] windows %@", "\(items.header.map(\.title))", items.level?.title ?? "-", self.isInside ? 1 : 0, self.session.isOpen ? 1 : 0, self.store?.current?.minutes ?? 0, HiddenChatsContext.context(for: context.account).current.hiddenPeerIds.count, HiddenChatsContext.context(for: context.account).locked.current.count, self.pages.object(forKey: shown) == nil ? 0 : 1, stack, "\(windows)")
            return nil
        }
    }

    private static func notifications(_ account: Account) -> [String] {
        let chat = OfflineAccountSeed.friendId, other = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(1))
        let ids = { (prefix: String, chat: PeerId) -> [String: Any] in
            [prefix + ".message.id": Int32(1), prefix + ".message.namespace": Int32(0), prefix + ".peer.namespace": chat.namespace._internalGetInt32Value(), prefix + ".peer.id": chat.id._internalGetInt64Value()]
        }
        let story: [String: Any] = ["story.peer.id": chat.id._internalGetInt64Value(), "story.peer.namespace": chat.namespace._internalGetInt32Value()]
        let kinds: [(String, [String: Any])] = [("message", ids("reply", chat)), ("answer in Replies", ids("reply", other).merging(ids("source", chat)) { $1 }), ("story", story), ("topic", ids("reply", chat).merging(["thread_data": Data([1]), "is_thread": true]) { $1 }), ("other chat", ids("reply", other))]
        return kinds.map { name, info in
            let notification = NSUserNotification()
            notification.title = "Alice"
            notification.subtitle = "Topic"
            notification.informativeText = "meet me at nine"
            notification.contentImage = NSApp.applicationIconImage
            notification.hasReplyButton = true
            notification.userInfo = info.merging(["accountId": account.id.int64]) { $1 }
            let isShown = NotificationListener.cover(notification)
            return "\(name): shown \(isShown) [\(notification.title ?? "")|\(notification.subtitle ?? "")|\(notification.informativeText ?? "")] photo \(notification.contentImage != nil) answer \(notification.hasReplyButton) topic \(notification.userInfo?["thread_data"] != nil)"
        }
    }

    private static func addGroups(_ account: Account) {
        let time = Int32(Date().timeIntervalSince1970), sender = OfflineAccountSeed.friendId
        _ = account.postbox.transaction { transaction in
            transaction.updatePeersInternal(LockedRowsCheck.chats) { $1 }
            for (index, chat) in LockedRowsCheck.chats.enumerated() {
                transaction.updatePeerChatListInclusion(chat.id, inclusion: .ifHasMessagesOrOneOf(groupId: index == 1 ? Namespaces.PeerGroup.archive : .root, pinningIndex: nil, minTimestamp: nil))
                transaction.addMessages([StoreMessage(id: MessageId(peerId: chat.id, namespace: Namespaces.Message.Cloud, id: 1), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: time - Int32(index), flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: sender, text: "meet me at nine", attributes: [], media: [])], location: .UpperHistoryBlock)
                transaction.removeHole(peerId: chat.id, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... Int32.max)
            }
            for group in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                for hole in transaction.allChatListHoles(groupId: group) { transaction.replaceChatListHole(groupId: group, index: hole.index, hole: nil) }
            }
        }.start()
    }

    private static func addQuotes(_ account: Account) {
        let time = Int32(Date().timeIntervalSince1970), source = OfflineAccountSeed.friendId, chat = LockedRowsCheck.chats[0].id
        let part = EngineMessageReplyQuote(text: "quoted by hand", offset: 0, entities: [], media: nil)
        let replies = [
            ReplyMessageAttribute(messageId: MessageId(peerId: source, namespace: Namespaces.Message.Cloud, id: 1), threadMessageId: nil, quote: nil, isQuote: false, innerSubject: nil),
            ReplyMessageAttribute(messageId: MessageId(peerId: source, namespace: Namespaces.Message.Cloud, id: 1), threadMessageId: nil, quote: part, isQuote: true, innerSubject: nil),
            QuotedReplyMessageAttribute(peerId: source, authorName: nil, quote: part, isQuote: true),
        ] as [MessageAttribute]
        _ = account.postbox.transaction { transaction in
            transaction.addMessages(replies.enumerated().map { index, reply in
                StoreMessage(id: MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: 10 + Int32(index)), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: time + Int32(index), flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: chat, text: "answer \(index)", attributes: [reply], media: [])
            }, location: .UpperHistoryBlock)
            transaction.removeHole(peerId: chat, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... Int32.max)
        }.start()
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
