import AppKit
import FaceCheck
import LoomCore
import Postbox
import SwiftSignalKit
import TelegramCore
import TGUIKit

public struct PrivacyShieldHooks {
    public var isLocked: Signal<Bool, NoError>
    public var lock: () -> Void
    public var isInCall: () -> Bool
    public var lockWindows: () -> [NSWindow]
    public var isUncovered: (NSWindow) -> Bool
    public var hideAssistant: (Bool) -> Void
    public var cornerRadius: CGFloat

    public init(isLocked: Signal<Bool, NoError>, lock: @escaping () -> Void, isInCall: @escaping () -> Bool, lockWindows: @escaping () -> [NSWindow], isUncovered: @escaping (NSWindow) -> Bool, hideAssistant: @escaping (Bool) -> Void, cornerRadius: CGFloat) {
        self.isLocked = isLocked
        self.lock = lock
        self.isInCall = isInCall
        self.lockWindows = lockWindows
        self.isUncovered = isUncovered
        self.hideAssistant = hideAssistant
        self.cornerRadius = cornerRadius
    }
}

@available(macOS 14.0, *)
public final class PrivacyShield {
    private static let systemDialogs: Set<String> = [
        "com.apple.LocalAuthentication.UIAgent", "com.apple.UserNotificationCenter", "com.apple.SecurityAgent", "com.apple.tcc.AuthorizationPromptService",
    ]
    private static let keysThatPass: Set<UInt16> = [12, 4, 46, 37]
    private static let keysInMenu: Set<String> = ["q", "h", "m", "l"]
    private static let keysForCover: Set<UInt16> = [48, 49]
    private static let returnKeys: Set<UInt16> = [36, 76]

    private let hooks: PrivacyShieldHooks
    private let rootPath: String
    private let watch: FaceWatch
    private let state = PrivacyShieldState()
    private let disposables = DisposableSet()
    private var policy = PresencePolicy(settings: .init(), now: PrivacyShield.now())
    private var face = FaceGuard()
    private var usesTouchId = false
    private var covers = [ObjectIdentifier: PrivacyCover]()
    private var observers = [(NotificationCenter, NSObjectProtocol)]()
    private var monitor: Any?
    private var timer: Foundation.Timer?
    private var isAway = !NSApp.isActive
    private var previousKey: NSWindow?
    private var fullMenu: NSMenu?

    public init(accountManager: AccountManager<TelegramAccountManagerTypes>, hooks: PrivacyShieldHooks) {
        self.hooks = hooks
        rootPath = StrictTouchId.rootPath(accountManager)
        watch = FaceWatch(rootPath: rootPath)
        state.tryAgain = { [weak self] in self?.retry() }
        state.useTouchId = { [weak self] in self?.askForFinger() }
        state.usePasscode = { [weak self] in self?.hooks.lock() }
        let settings = combineLatest(PasscodeGuardSettings.view(accountManager), accountManager.accessChallengeData()) |> deliverOnMainQueue
        disposables.add(settings.start(next: { [weak self] settings, challenge in
            self?.change(settings, hasPasscode: challenge.data.isLockable)
        }))
        disposables.add((hooks.isLocked |> deliverOnMainQueue).start(next: { [weak self] isLocked in
            guard let self else { return }
            self.apply(isLocked ? self.policy.locked() : self.policy.unlocked(self.around))
            self.refresh()
        }))
    }

    private static func now() -> Double {
        return Double(PasscodeClock.now().seconds)
    }

    private var around: PresencePolicy.Surroundings {
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0) ?? .mouseMoved)
        let looksFromAfar = isAway && face.isOn && face.away == .look
        return .init(
            now: Self.now(), idle: idle, isActive: !isAway, isInCall: hooks.isInCall(), isLidClosed: face.isOn && FaceCheckAccess.isLidClosed, hasTouchId: usesTouchId,
            isSeen: !looksFromAfar || NSApp.windows.contains { isCoverable($0) && $0.occlusionState.contains(.visible) }, isCameraBusy: looksFromAfar && watch.isCameraBusy
        )
    }

    private func change(_ settings: PasscodeGuardSettings, hasPasscode: Bool) {
        face = settings.face
        usesTouchId = settings.touchId == .strict
        state.hasTouchId = usesTouchId
        let isOn = hasPasscode && face.isOn
        if isOn { listen() } else { silence() }
        apply(policy.change(.init(isOn: isOn, away: face.away, checksPresence: face.checksPresence, interval: Double(face.interval), lockAfter: Double(face.lockAfter)), around))
        if isOn, isAway { apply(policy.resign(around)) }
    }

    private func listen() {
        guard observers.isEmpty else { return }
        FaceCheckAccess.journal(rootPath).clean(keepDays: Int(face.keepDays))
        isAway = !NSApp.isActive
        observe(NotificationCenter.default, NSApplication.didResignActiveNotification) { [weak self] _ in self?.left() }
        observe(NotificationCenter.default, NSApplication.didBecomeActiveNotification) { [weak self] _ in self?.returned() }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification) { [weak self] _ in
            if !NSApp.isActive { self?.left() }
        }
        observe(NotificationCenter.default, NSWindow.didChangeOcclusionStateNotification) { [weak self] _ in
            self?.tick()
            self?.refresh()
        }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            observe(NotificationCenter.default, name) { [weak self] _ in self?.refresh() }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .any) { [weak self] event in
            guard let self else { return event }
            return self.filter(event)
        }
        let timer = Foundation.Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func silence() {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        timer?.invalidate()
        timer = nil
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (Notification) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: action)))
    }

    private func left() {
        guard !isAway else { return }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        guard !Self.systemDialogs.contains(front) else { return }
        isAway = true
        apply(policy.resign(around))
    }

    private func returned() {
        guard isAway else { return }
        isAway = false
        apply(policy.activate(around))
    }

    private func tick() {
        apply(policy.tick(around))
        if policy.state != .open { refresh() }
    }

    private func retry() {
        apply(policy.retry(around))
    }

    private func askForFinger() {
        guard #available(macOS 10.15, *), policy.isBlurred, usesTouchId else { return }
        apply(policy.stopToAsk())
        StrictTouchId.read(StrictTouchId.vault(rootPath), context: StrictTouchId.context(), reason: L.passcode.shieldTouchIdReason) { [weak self] result in
            guard let self, case .success = result else { return }
            FaceCheckAccess.journal(self.rootPath).add(FaceEvent(place: .blur, outcome: .withoutFace), picture: nil, keepDays: Int(self.face.keepDays))
            self.apply(self.policy.passed(self.around))
        }
    }

    private func apply(_ actions: [PresencePolicy.Action]) {
        for action in actions {
            switch action {
            case .blur:
                state.show(.waiting)
                refresh()
            case .reveal:
                refresh()
            case let .check(kind):
                look(kind)
            case .stopCheck:
                watch.stop()
                state.show(.waiting)
            case .offerAnotherWay:
                state.show(.offering)
            case .lock:
                hooks.lock()
            }
        }
    }

    private func look(_ kind: PresencePolicy.Check) {
        let isReveal = kind == .reveal
        if isReveal { state.show(.checking(FacePrompt())) }
        let wasBlurred = policy.isBlurred
        watch.look(isReveal ? .quick : .presence, at: isReveal ? .blur : .presence, face, mayLight: !isAway, prompt: { [weak self] prompt in
            if isReveal { self?.state.show(.checking(prompt)) }
        }, completion: { [weak self] sighting in
            guard let self else { return }
            self.state.lastMiss = sighting == .user ? nil : sighting
            self.apply(self.policy.saw(sighting, self.around))
            if !isReveal, self.policy.isBlurred, !wasBlurred || sighting == .user { self.watch.noteQuietLook() }
        })
    }

    private func filter(_ event: NSEvent) -> NSEvent? {
        guard policy.isBlurred else { return event }
        let isOnCover = event.window is PrivacyCover
        switch event.type {
        case .keyDown, .keyUp:
            if event.modifierFlags.contains(.command) { return Self.keysThatPass.contains(event.keyCode) ? event : nil }
            if event.window.map(hooks.isUncovered) == true { return event }
            if event.type == .keyDown { typed(event.keyCode) }
            return isOnCover && Self.keysForCover.contains(event.keyCode) ? event : nil
        case .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .leftMouseUp, .rightMouseUp, .otherMouseUp, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .swipe, .magnify, .rotate, .smartMagnify, .pressure:
            guard let window = event.window else { return event }
            apply(policy.input(around))
            return isOnCover || hooks.isUncovered(window) ? event : nil
        default:
            return event
        }
    }

    private func typed(_ key: UInt16) {
        if policy.isOffering, Self.returnKeys.contains(key) {
            if usesTouchId { askForFinger() } else { retry() }
        } else {
            apply(policy.input(around))
        }
    }

    private func refresh() {
        let windows: [NSWindow]
        switch policy.state {
        case .open:
            windows = []
        case .blurred:
            windows = NSApp.windows.filter(isCoverable)
        case .locked:
            let lockWindows = hooks.lockWindows()
            windows = face.isOn ? NSApp.windows.filter { window in isCoverable(window) && !lockWindows.contains { $0 === window } } : []
        }
        let ids = Set(windows.map(ObjectIdentifier.init))
        let isFirst = covers.isEmpty && !windows.isEmpty
        if isFirst { previousKey = NSApp.keyWindow }
        for (id, cover) in covers where !ids.contains(id) && !(policy.isBlurred && cover.covered != nil) {
            cover.takeOff()
            covers[id] = nil
        }
        for window in windows {
            let id = ObjectIdentifier(window)
            let cover = covers[id].flatMap { $0.covered === window ? $0 : nil } ?? PrivacyCover(over: window, cornerRadius: hooks.cornerRadius, state: state)
            covers[id] = cover
            cover.fit()
        }
        shortenMenu(policy.isBlurred)
        hooks.hideAssistant(policy.state != .open)
        if policy.isBlurred, NSApp.isActive, let key = NSApp.keyWindow, let cover = covers[ObjectIdentifier(key)] {
            cover.makeKey()
        }
        if covers.isEmpty, let previousKey {
            self.previousKey = nil
            if NSApp.isActive, previousKey.isVisible, policy.state == .open { previousKey.makeKey() }
        }
    }

    private func isCoverable(_ window: NSWindow) -> Bool {
        guard window.isVisible, !(window is PrivacyCover), !FaceLight.owns(window), !hooks.isUncovered(window) else { return false }
        return window.frame.width > 60 && window.frame.height > 60 && window.alphaValue > 0
    }

    private func shortenMenu(_ isShort: Bool) {
        if isShort, fullMenu == nil, let menu = NSApp.mainMenu {
            fullMenu = menu
            NSApp.mainMenu = Self.shortMenu(menu)
        } else if !isShort, let menu = fullMenu {
            NSApp.mainMenu = menu
            fullMenu = nil
        }
    }

    static func shortMenu(_ menu: NSMenu) -> NSMenu {
        let items = NSMenu()
        for item in menu.items.flatMap({ $0.submenu?.items ?? [] }) where keysInMenu.contains(item.keyEquivalent) && item.keyEquivalentModifierMask == .command {
            (item.copy() as? NSMenuItem).map(items.addItem)
        }
        let app = NSMenuItem()
        app.submenu = items
        let short = NSMenu()
        short.addItem(app)
        return short
    }

    deinit {
        silence()
        disposables.dispose()
        watch.stop()
        covers.values.forEach { $0.takeOff() }
        shortenMenu(false)
    }
}
