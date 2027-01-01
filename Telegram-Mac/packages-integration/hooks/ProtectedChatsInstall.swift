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
import LocalAgent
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
import TelegramTheme
import TelegramUtils
import TGUIKit
import WebAppUI
import WidgetUI
#if DEBUG
import LoomCore
@testable import LocalAgent
@testable import LoomTelegramAPI
#endif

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
        LockedChats.holdsArchive = { [weak self] in self?.holdsArchive($0, $1) ?? false }
        let locked = sharedContext.activeAccounts |> mapToSignal { accounts -> Signal<[PeerId: LockedNow], NoError> in
            return combineLatest(accounts.accounts.map { account in
                let locked = HiddenChatsContext.context(for: account.1).locked
                return combineLatest(locked.value, locked.archiveLock) |> map { (account.1.peerId, LockedNow(chats: $0, archive: $1)) }
            }) |> map { Dictionary($0, uniquingKeysWith: { $1 }) }
        } |> distinctUntilChanged
        var known: [PeerId: LockedNow]?
        disposables.add((locked |> deliverOnMainQueue).start(next: { [weak self] now in
            let added = known.map { known in now.map { account, now in (archive: now.archive.chats, chats: now.chats.subtracting(known[account]?.chats ?? [])) } } ?? []
            let chosen = Set(added.flatMap { $0.chats.subtracting($0.archive) }), archived = Set(added.flatMap { $0.chats.intersection($0.archive) })
            known = now
            if !chosen.isEmpty || !archived.isEmpty { UNUserNotifications.current?.clearNotifies(peerIds: chosen.union(archived).union([repliesPeerId])) }
            for (account, now) in now where !now.archive.unstored.isEmpty { store.setLocked(store.locked(of: account) + now.archive.unstored.sorted(), of: account) }
            self?.lockedChatsChanged(hasNew: !chosen.isEmpty, archived: archived)
        }))
        let unread = unread
        disposables.add((sharedContext.activeAccounts |> mapToSignal { accounts -> Signal<(account: PeerId, count: Int)?, NoError> in
            guard let account = accounts.primary else { return .single(nil) }
            return Self.unread(account, store) |> map { (account.peerId, $0) }
        }).start(next: { _ = unread.swap($0) }))
    }

    private struct LockedNow: Equatable {
        let chats: Set<PeerId>
        let archive: LockedArchive.Value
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
        if level == .locked, !isInside, isLockedWithTheArchive(chat, context) {
            submenu.addItem(ContextMenuItem(L.assistant.protectedLevelArchive, handler: { [weak context] in
                if let context { showModalText(for: context.window, text: L.assistant.archivedChatsTakeOut) }
            }, state: .on))
            item.submenu = submenu
            return item
        }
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
        return store.locked(of: context.peerId).contains(chat) || !hidden.locked.owners(of: chat).isEmpty || isLockedWithTheArchive(chat, context) ? .locked : .off
    }

    private func isLockedWithTheArchive(_ chat: PeerId, _ context: AccountContext) -> Bool {
        return Self.locked(context.account).currentArchive?.holds(chat) == true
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
        guard let store, let current = store.current, current.protectsSomething else {
            store?.change { $0.isOn = false }
            return
        }
        let archived = Self.locked(context.account).currentArchive?.archived.count ?? 0
        verifyAlert_button(for: context.window, header: L.assistant.protectedOffTitle, information: L.assistant.protectedOffInfo("\(current.count)", "\(current.lockedCount + archived)"), ok: L.assistant.protectedOffOK, successHandler: { [weak self, weak context] _ in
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
        guard let context = context as? AccountContext, let current = store?.current, current.protectsSomething else {
            weaken()
            return
        }
        let count = current.count + current.lockedCount + (Self.locked(context.account).currentArchive?.archived.count ?? 0)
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
        case .protectArchive(true):
            protectArchive(context)
        case .protectArchive(false):
            pass(context, L.assistant.archivedChatsCheckOff, isChange: true) { store.change { $0.protectsArchive = false } }
        }
    }

    private func protectArchive(_ context: AccountContext) {
        _ = (context.sharedContext.accountManager.accessChallengeData() |> take(1) |> deliverOnMainQueue).start(next: { [weak self, weak context] challenge in
            guard let self, let context, let store = self.store, store.current?.isOn == true else { return }
            guard challenge.data.isLockable else { return Self.askForPasscode(context) }
            self.askFirst(true, L.assistant.archivedChatsFirstTitle, L.assistant.archivedChatsFirstInfo, L.assistant.archivedChatsFirstOK, context) { store.change { $0.protectsArchive = true } }
        })
    }

    private func state(_ context: any AccountContextProtocol) -> Signal<ProtectedChatsState, NoError> {
        guard let store else { return .never() }
        let account = context.account
        return combineLatest(store.settings, LockedChats.opened, context.sharedContext.accountManager.accessChallengeData(), Self.locked(account).archiveLock) |> mapToSignal { settings, isOpen, challenge, archive in
            let hidden = settings.chats(of: account.peerId.toInt64()).map { PeerId($0) }
            let locked = settings.locked(of: account.peerId.toInt64()).map { PeerId($0) }
            let names: Signal<[PeerId: String]?, NoError> = !isOpen ? .single(nil) : account.postbox.transaction { transaction in
                Dictionary((hidden + locked).map { ($0, transaction.getPeer($0)?.debugDisplayTitle ?? "") }, uniquingKeysWith: { first, _ in first })
            }
            return names |> map { names in
                let rows = { (chats: [PeerId]) in names.map { names in chats.map { ProtectedChatsState.Chat(id: $0, name: names[$0] ?? "") } } }
                return ProtectedChatsState(isOn: settings.isOn, minutes: Int(settings.minutes), times: ProtectedChatsSettings.times.map { Int($0) }, count: hidden.count + locked.count, hasPasscode: challenge.data.isLockable, chats: rows(hidden), locked: rows(locked), protectsArchive: settings.protectsArchive, archived: archive.archived.count)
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
        if !session.isNeeded(insideSpace: isInside, onSettingsPage: settingsPages > 0), !Self.contexts().contains(where: Self.showsArchive) { end() }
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

    static func shownChats(_ account: Account) -> Set<PeerId> {
        return Set(contexts().filter { $0.account === account }.compactMap { ($0.bindings.rootNavigation().controller as? ChatController)?.chatLocation.peerId })
    }

    private static func navigations(_ context: AccountContext) -> [NavigationViewController] {
        return [context.bindings.rootNavigation()] + (context.isExternal ? [] : context.bindings.mainViewController.listNavigations)
    }

    private static func showsArchive(_ context: AccountContext) -> Bool {
        return archivePage(context).map { $0.navigation.isLoaded() && $0.navigation.view.window != nil } == true
    }

    static func endSearch(_ navigation: NavigationViewController) {
        if let list = navigation.controller as? ChatListController, list.isLoaded() { list.genericView.searchView.cancel(false) }
    }

    private static func archivePage(_ context: AccountContext) -> (navigation: NavigationViewController, index: Int)? {
        guard !context.isExternal, locked(context.account).currentArchive?.isOn == true else { return nil }
        for navigation in context.bindings.mainViewController.listNavigations {
            var found: Int?
            navigation.enumerateControllers { controller, index in
                if (controller as? ChatListController)?.mode.groupId == .archive { found = index }
                return false
            }
            if let found { return (navigation, found) }
        }
        return nil
    }

    private var isShown: Bool {
        return isInside || settingsPages > 0 || Self.contexts().contains { context in
            !Self.lockedPreviews(context).isEmpty || Self.showsArchive(context) || Self.navigations(context).contains { Self.firstLocked($0) != nil }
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

    private func holdsArchive(_ context: AnyObject, _ retry: @escaping () -> Void) -> Bool {
        guard let context = context as? AccountContext, Self.locked(context.account).currentArchive?.isOn != false else { return false }
        guard !isUsable else {
            showLocked(context)
            return false
        }
        ask(context, retry)
        return true
    }

    func archiveCover(_ context: AccountContext) -> ViewController? {
        let page = LockedChatPage(archive: L.peerList.titleArchive, open: { [weak self, weak context] in
            if let context { self?.ask(context) {} }
        })
        return LoomScreens.controller(LockedChatPage.id, context: context, native: ["page": page])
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

    private func lockedChatsChanged(hasNew: Bool, archived: Set<PeerId>) {
        if !isUsable {
            closeLockedChats(dropsWaiting: hasNew, overlays: hasNew)
            if !hasNew, !archived.isEmpty { closeViewers { !$0.isDisjoint(with: archived) } }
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
            if let archive = Self.archivePage(context), archive.index > 0 {
                Self.endSearch(archive.navigation)
                archive.navigation.to(index: archive.index - 1)
            }
            guard !locked.isEmpty else { continue }
            chats.formUnion(locked)
            let navigation = context.bindings.rootNavigation()
            if dropsWaiting { Self.navigations(context).forEach { $0.dropWaitingPush() } }
            Self.lockedPreviews(context).forEach { $0.close() }
            if overlays { Self.archiveOverlays(context).forEach { $0.close() } }
            for list in Self.navigations(context).dropFirst() {
                if let found = Self.firstLocked(list) {
                    Self.endSearch(list)
                    list.to(index: found.index - 1)
                }
            }
            if let found = Self.firstLocked(navigation) { close(found.controller, found.owner.chat, at: found.index, navigation, context) }
        }
        guard overlays, !chats.isEmpty else { return }
        closeInstantView()
        closeViewers { $0.isEmpty || !$0.isDisjoint(with: chats) }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().close() }
    }

    private func closeViewers(_ mayShow: (Set<PeerId>) -> Bool) {
        if let viewer, mayShow(viewer.shownChats) { closeGalleryViewer(false) }
        if mayShow(pipVideoChats) { closePipVideo() }
        guard let player = appDelegate?.sharedApplicationContextValue?.sharedContext, let audio = player.getAudioPlayer() else { return }
        switch audio.currentSong?.entry {
        case let .song(message): if mayShow(LockedChats.chats(of: message)) { player.endInlinePlayer(animated: false) }
        case .savedMusic: return
        default: if mayShow([]) { player.endInlinePlayer(animated: false) }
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

final class ArchiveTab {
    private unowned let main: MainViewController
    private let context: AccountContext
    private let watching = DisposableSet()
    private var list: ChatListController?
    private(set) var navigation: NavigationViewController?

    init(_ main: MainViewController) {
        self.main = main
        context = main.context
    }

    deinit {
        watching.dispose()
    }

    func start() {
        let hidden = HiddenChatsContext.context(for: context.account)
        let isShown = combineLatest(QuietChats.showsArchiveTab, hidden.visibility) |> map { $0 && !$1.isPrivate } |> distinctUntilChanged
        watching.add((isShown |> deliverOnMainQueue).start(next: { [weak self] isShown in self?.show(isShown) }))
        watching.add((hidden.locked.isArchiveClosed |> deliverOnMainQueue).start(next: { [weak self] isClosed in self?.cover(isClosed) }))
    }

    var isCurrent: Bool {
        return navigation != nil && main.tabController.current === navigation
    }

    private func show(_ isShown: Bool) {
        guard isShown != (navigation != nil) else { return }
        if let navigation {
            if isCurrent { main.showChatList() }
            if let index = main.tabController.index(of: navigation) { main.tabController.remove(at: index) }
            main.tabMenus.removeBadge(for: navigation)
            self.navigation = nil
            list = nil
            return
        }
        let list = ChatListController(context, mode: .folder(.archive)), navigation = NavigationViewController(list, context.window)
        navigation._frameRect = main.bounds
        navigation.applyAppearOnLoad = false
        navigation.navigationBarLeftPosition = main.navigation.navigationBarLeftPosition
        self.list = list
        self.navigation = navigation
        cover(HiddenChatsContext.context(for: context.account).locked.currentArchive?.isOn != false && !LockedChats.isOpen)
        main.tabMenus.setBadgeCount(QuietChats.archivedUnread(context.account), for: navigation, isQuiet: true)
        let icons = self.icons
        let tab = TabItem(image: icons.normal, selectedImage: icons.selected, controller: navigation)
        tab.accessibilityTitle = L.peerList.titleArchive
        main.tabController.insert(tab: tab, at: main.chatIndex + 1)
    }

    private func cover(_ isClosed: Bool) {
        guard let navigation, let list, isClosed == (navigation.empty === list) else { return }
        if isClosed {
            ProtectedChatsDoor.endSearch(navigation)
            navigation.close(animated: false)
            ProtectedChatsDoor.endSearch(navigation)
            navigation.empty = ProtectedChatsDoor.shared.archiveCover(context) ?? ViewController()
        } else {
            navigation.empty = list
        }
        guard !isCurrent else { return }
        navigation.viewWillDisappear(false)
        navigation.viewDidDisappear(false)
    }

    func resize(_ bounds: NSRect) {
        guard let navigation else { return }
        navigation._frameRect = bounds
        if navigation.isLoaded() { navigation.frame = bounds }
    }

    func updateTheme() {
        guard let navigation, let index = main.tabController.index(of: navigation) else { return }
        if let list, navigation.empty !== list, list.isLoaded() { list.updateLocalizationAndTheme(theme: theme) }
        let icons = icons
        main.tabController.replace(tab: main.tabController.tab(at: index).withUpdatedImages(icons.normal, icons.selected), at: index)
    }

    private var icons: (normal: CGImage, selected: CGImage) {
        let image = TelegramThemeHooks.shared.image(.iconFilterArchive)
        return (image.precomposed(theme.colors.text), image.precomposed(theme.colors.accentIcon))
    }
}

enum ProgramAccess {
    static func install() {
        AssistantPrograms.hides = { HiddenChatsContext.context(for: $0).isKeptFromPrograms($1) }
        MiniAppAgentBridge.keepsNewPages = { LockedChats.isOpen }
    }

    static func hides(_ chat: PeerId, _ account: Account? = nil) -> Bool {
        let contexts = account.map { [HiddenChatsContext.context(for: $0)] } ?? HiddenChatsContext.all()
        return contexts.contains { $0.isKeptFromPrograms(chat) }
    }

    static func hides(_ player: APController) -> Bool {
        switch player.currentSong?.entry {
        case let .song(message): return hides(message.id.peerId, player.account)
        case .savedMusic, nil: return false
        default: return LockedChats.isOpen
        }
    }

    static func afterListIsKnown<T>(_ account: Account) -> (Signal<T, NoError>) -> Signal<T, NoError> {
        let list = HiddenChatsContext.context(for: account).visibilityForPrograms |> take(1)
        return { signal in combineLatest(signal, list) |> map { $0.0 } |> deliverOnMainQueue }
    }

    static func whenListIsKnown(_ account: Account, _ action: @escaping () -> Void) {
        _ = (Signal<Void, NoError>.single(()) |> afterListIsKnown(account)).startStandalone(next: action)
    }

    static func startAgents(_ context: AccountContext) {
        whenListIsKnown(context.account) { [weak context] in
            if let context, context.isCurrent { LocalAgentActionService.shared.start(context: context) }
        }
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
            case "x": Self.askPrograms(context, chat ?? OfflineAccountSeed.friendId)
            case "a": _ = updatePasscodeSettings(context.sharedContext.accountManager, { $0.withUpdatedTimeout(nil) }).start()
            case "6", "7", "8": chat.map { chat in QuietChats.change { $0.isOn = true; $0.set([chat.toInt64()], to: ["6": .readsItself, "7": .showsNothing][event.charactersIgnoringModifiers ?? ""], account: context.peerId.toInt64()) } }
            case "9": QuietChatsScreen.headerItem(context)?.handler?()
            case "s", "t": Self.receiveInGroups(context.account, isMention: event.charactersIgnoringModifiers?.lowercased() == "t")
            case "w": Self.logQuietChats(context.account)
            case "l": context.window.setFrame(NSRect(x: 150, y: 150, width: context.window.frame.width > 800 ? 480 : 1150, height: 720), display: true)
            case "d", "f": Self.toggleArchive(context, event.charactersIgnoringModifiers?.lowercased() == "d" ? 1 : 2)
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

    private static func askPrograms(_ context: AccountContext, _ chat: PeerId) {
        _ = (context.account.postbox.transaction { transaction -> [String] in
            let texts = { (chat: PeerId) -> [String] in
                var texts = [String]()
                transaction.withAllMessages(peerId: chat, namespace: Namespaces.Message.Cloud) { message in
                    texts.append(message.text)
                    return true
                }
                return texts
            }
            let others = Set(([context.peerId] + LockedRowsCheck.chats.map(\.id)).filter { $0 != chat }.flatMap(texts))
            return texts(chat).filter { $0.count > 5 && !others.contains($0) }
        } |> deliverOnMainQueue).start(next: { secrets in
            let isKept = HiddenChatsContext.context(for: context.account).isKeptFromPrograms(chat)
            NSLog("Protected test: programs asked about %@ kept %d texts %d", "\(chat.toInt64())", isKept ? 1 : 0, secrets.count)
            askTools(context, chat, secrets, isKept)
            askPlugins(context, chat, secrets)
        })
    }

    private static func askTools(_ context: AccountContext, _ chat: PeerId, _ secrets: [String], _ isKept: Bool) {
        let dispatcher = LocalAgentActionDispatcher(environment: TelegramAgentEnvironment(context: context), permissions: { LocalAgentPermissions(fullAccess: true) })
        let chatKeys = ["chat", "user", "bot", "from", "to", "person", "source", "of"], tools = LocalAgentCatalog.tools
        let leftOut = ["ui_", "loom_", "addon_", "app_settings", "save_shortcut", "shortcut_screen", "reveal_download"]
        let answers = Atomic<[String: String]>(value: [:]), group = DispatchGroup(), queue = OperationQueue()
        queue.maxConcurrentOperationCount = 24
        for tool in tools where !leftOut.contains(where: tool.name.hasPrefix) {
            let isAboutChat = tool.parameters.contains(where: chatKeys.contains)
            for isAsked in [true, false] where tool.rule == .allow || (isKept && isAsked && isAboutChat) {
                var params: [String: Any] = ["_quiet": true]
                for name in tool.parameters where isAsked || !chatKeys.contains(name) {
                    switch name {
                    case "to": params[name] = "me"
                    case _ where chatKeys.contains(name): params[name] = String(chat.toInt64())
                    case "message_id": params[name] = 1
                    case "message_ids": params[name] = [1]
                    case "query": params[name] = String((secrets.first ?? "test").prefix(7))
                    case "limit": params[name] = 20
                    case "text" where tool.rule == .confirm: params[name] = "asked by the test"
                    default: break
                    }
                }
                group.enter()
                queue.addOperation {
                    let result = dispatcher.perform(action: tool.name, params: params)
                    _ = answers.modify { var answers = $0; answers[tool.name + (isAsked ? "" : " without a chat")] = "\(result)"; return answers }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            let answers = answers.with { $0 }, failed = answers.values.filter { $0.hasPrefix("failure") }.count
            let leaks = answers.filter { answer in secrets.contains { answer.value.contains($0) } }.keys.sorted()
            for name in ["screenshot", "current_screen", "player_state", "unread_chats"] { NSLog("Protected test: tool %@ %@", name, String((answers[name] ?? "-").prefix(300))) }
            NSLog("Protected test: tools %d answers %d refused %d with a text %d %@", tools.count, answers.count, failed, leaks.count, "\(leaks)")
        }
    }

    private static func askPlugins(_ context: AccountContext, _ chat: PeerId, _ secrets: [String]) {
        let backend = context.loomTelegramReadBackend(visibility: HiddenChatsContext.context(for: context.account).visibilityForPrograms)
        let peer = TelegramReadPeerID(namespace: chat.namespace._internalGetInt32Value(), id: chat.id._internalGetInt64Value()), message = TelegramReadMessageID(peer: peer, namespace: Namespaces.Message.Cloud, id: 1)
        let answers = Atomic<[String: String]>(value: [:]), reads = DisposableSet()
        var started = 0
        for source in TelegramReadSource.allCases {
            let values = source.parameters.prefix { !$0.omittable || $0.kind == .peerId }.map { parameter -> Value in
                switch parameter.kind {
                case .peerId: return .string(peer.string)
                case .peerIds: return .list([.string(peer.string)])
                case .messageId: return .string(message.string)
                case .messageIds, .nonemptyMessageIds: return .list([.string(message.string)])
                case .string: return .string(String((secrets.first ?? "test").prefix(7)))
                case .int64: return .string("1")
                case .int32, .integer, .count: return .int(20)
                case let kind: return kind.choices.first.map(Value.string) ?? .null
                }
            }
            for values in [values, []] {
                guard let arguments = TelegramReadArguments(source.parameters, values) else { continue }
                started += 1
                let stop = backend.start(source, arguments: arguments, emit: { value in
                    _ = answers.modify { var answers = $0; answers[source.rawValue, default: ""] += "\(value)"; return answers }
                }, complete: {})
                reads.add(ActionDisposable(action: stop))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            reads.dispose()
            let answers = answers.with { $0 }, leaks = answers.filter { answer in secrets.contains { answer.value.contains($0) } }.keys.sorted()
            NSLog("Protected test: plugin reads %d of %d sources, answered %d, with a text %d %@", started, TelegramReadSource.allCases.count, answers.count, leaks.count, "\(leaks)")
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

    private static func addTopics(_ chat: PeerId, _ time: Int32, _ sender: PeerId, _ transaction: Transaction) {
        for (thread, title) in [(Int64(1), "General"), (Int64(2), "Secret Topic")] {
            let topic = MessageHistoryThreadData(creationDate: time, isOwnedByMe: false, author: sender, info: EngineMessageHistoryThread.Info(title: title, icon: nil, iconColor: 0x6FB9F0), incomingUnreadCount: 0, isMarkedUnread: false, maxIncomingReadId: 0, maxKnownMessageId: 0, maxOutgoingReadId: 0, isClosed: false, isHidden: false, notificationSettings: .defaultSettings, isMessageFeeRemoved: false)
            guard let data = CodableEntry(topic) else { continue }
            transaction.setMessageHistoryThreadInfo(peerId: chat, threadId: thread, info: StoredMessageHistoryThreadInfo(data: data, summary: .init(totalUnreadCount: 0, isMarkedUnread: false, mutedUntil: nil, maxOutgoingReadId: 0)))
            transaction.addMessages([StoreMessage(id: MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: Int32(thread) + 10), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: thread, timestamp: time, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: sender, text: "only in \(title)", attributes: [], media: [])], location: .UpperHistoryBlock)
        }
        if let data = CodableEntry([String: Int32]()) {
            transaction.setPeerThreadCombinedState(peerId: chat, state: StoredPeerThreadCombinedState(data: data, validIndexBoundary: .init(timestamp: 0, threadId: 0, messageId: 1)))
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
            for chat in LockedRowsCheck.chats where (chat as? TelegramChannel)?.flags.contains(.isForum) == true { addTopics(chat.id, time, sender, transaction) }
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

    private static func receiveInGroups(_ account: Account, isMention: Bool) {
        let time = Int32(Date().timeIntervalSince1970), id = time % 1_000_000 + 10_000
        _ = account.postbox.transaction { transaction in
            for chat in LockedRowsCheck.chats.map(\.id) {
                let isForum = (transaction.getPeer(chat) as? TelegramChannel)?.flags.contains(.isForum) == true, topic: Int64? = isForum ? 2 : nil
                for topic in Set([nil, topic]) {
                    let key = MessageCounterKey(peerId: chat, threadId: topic, kind: .mention)
                    if transaction.getMessageCounterStats(key) == nil { transaction.resetMessageCounter(key, holeUpperBound: 20, count: 0, confirmed: true, answerMessageIds: []) }
                }
                transaction.addMessages([StoreMessage(id: MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: topic, timestamp: time, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: OfflineAccountSeed.friendId, text: isMention ? "you, look at this" : "check something in mobile", attributes: isMention ? [ConsumablePersonalMentionMessageAttribute(consumed: false, pending: false)] : [], media: [])], location: .UpperHistoryBlock)
                if isForum, var data = transaction.getMessageHistoryThreadInfo(peerId: chat, threadId: 2)?.data.get(MessageHistoryThreadData.self) {
                    data.incomingUnreadCount += 1
                    if let entry = CodableEntry(data) { transaction.setMessageHistoryThreadInfo(peerId: chat, threadId: 2, info: StoredMessageHistoryThreadInfo(data: entry, summary: .init(totalUnreadCount: data.incomingUnreadCount, isMarkedUnread: false, mutedUntil: nil, maxOutgoingReadId: 0))) }
                }
                if transaction.getPeerReadStates(chat)?.isEmpty ?? true { transaction.resetIncomingReadStates([chat: [Namespaces.Message.Cloud: .idBased(maxIncomingReadId: 1, maxOutgoingReadId: 1, maxKnownId: id, count: 1, markedUnread: false)]]) }
            }
        }.start(completed: { DispatchQueue.main.async { logQuietChats(account) } })
    }

    private static func toggleArchive(_ context: AccountContext, _ index: Int) {
        let chat = LockedRowsCheck.chats[index].id
        _ = (context.account.postbox.transaction { $0.getPeerChatListIndex(chat)?.0 == Namespaces.PeerGroup.archive } |> mapToSignal { isArchived in
            context.engine.peers.updatePeersGroupIdInteractively(peerIds: [chat], groupId: isArchived ? .root : .archive)
        }).start()
    }

    private static func logQuietChats(_ account: Account) {
        _ = account.postbox.transaction { transaction in
            for chat in LockedRowsCheck.chats.map(\.id) + [OfflineAccountSeed.friendId] {
                let level = QuietChats.current.level(of: chat.toInt64(), account: account.peerId.toInt64()).map { "\($0)" } ?? "-", plan = QuietPlan(transaction, [chat])
                let mentions = transaction.getMessageCounterStats(MessageCounterKey(peerId: chat, threadId: nil, kind: .mention))?.count ?? -1
                NSLog("Protected test: quiet %@ %@ unread %d mentions %d steps %d held %d", transaction.getPeer(chat)?.debugDisplayTitle ?? "-", level, transaction.getCombinedPeerReadState(chat)?.count ?? 0, mentions, plan.steps.count, plan.held)
            }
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
