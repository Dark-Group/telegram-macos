import FaceCheck
import Foundation
import LocalAuthentication
import Localization
import SwiftSignalKit
import TelegramCore

struct UnlockTools {
    var now: () -> TimeInterval = { TimeInterval(PasscodeClock.now().seconds) }
    var isLidClosed: () -> Bool = { false }
    var isRight: (String, @escaping (Bool) -> Void) -> Void = { _, completion in completion(false) }
    var hasFinger: () -> Bool = { false }
    var readFinger: (LAContext, @escaping (Result<String, StrictTouchId.Failure>) -> Void) -> Void = { _, completion in completion(.failure(.unavailable)) }
    var look: (FaceEvent.Place, FaceGuard, Bool, @escaping (FacePrompt) -> Void, @escaping (FaceSighting) -> Void) -> Void = { _, _, _, _, completion in completion(.blind) }
    var keepHeldLook: () -> Void = {}
    var stopLooking: () -> Void = {}
    var note: (FaceEvent, FaceGuard) -> Void = { _, _ in }

    static func live(_ rootPath: String?, reason: String) -> UnlockTools {
        guard let rootPath else { return UnlockTools() }
        var tools = UnlockTools()
        tools.isLidClosed = { FaceCheckAccess.isLidClosed }
        tools.isRight = { StrictTouchId.isRight($0, rootPath: rootPath, completion: $1) }
        if #available(macOS 10.15, *) {
            let vault = StrictTouchId.vault(rootPath)
            tools.hasFinger = { vault.exists }
            tools.readFinger = { StrictTouchId.read(vault, context: $0, reason: reason, completion: $1) }
        }
        if #available(macOS 14.0, *) {
            let watch = FaceWatch(rootPath: rootPath)
            tools.look = { watch.look($1.asksToTurn ? .full : .unlock, at: $0, $1, isHeld: $2, prompt: $3, completion: $4) }
            tools.keepHeldLook = { watch.keepHeldLook() }
            tools.stopLooking = { watch.stop() }
            tools.note = { FaceCheckAccess.journal(rootPath).add($0, picture: nil, keepDays: Int($1.keepDays)) }
        }
        return tools
    }
}

final class BiometricUnlock {
    private enum Submission {
        case typed(String)
        case finger
    }

    private struct Keys {
        var typed: String?
        var read: String?
        var givenAt: TimeInterval = 0
    }

    private final class Look {
        let isEarly: Bool
        var prompt = FacePrompt()
        var seen: (sighting: FaceSighting, at: TimeInterval)?
        var onChange: () -> Void = {}

        init(isEarly: Bool) {
            self.isEarly = isEarly
        }
    }

    private static let keysLast: TimeInterval = 60
    private static let earlyLookLasts: TimeInterval = 10
    private static let mostMisses = 3

    private let model: ColdStartLockModel
    private let accountManager: () -> AccountManager<TelegramAccountManagerTypes>?
    private var rootPath: String?
    private var store: PasscodeGuardStore?
    private var tools: UnlockTools
    private let reason: String
    private var isPrepared = false
    private var submission: Submission?
    private var needsNewKey = false
    private var prompt: LAContext?
    private var keys = Keys()
    private var misses = 0
    private var isFaceBlocked = false
    private var hasPassedFace = false
    private var look: Look?
    private(set) var isCleared = false

    init(_ accountManager: @escaping () -> AccountManager<TelegramAccountManagerTypes>?, model: ColdStartLockModel, store: PasscodeGuardStore? = nil, tools: UnlockTools = UnlockTools(), reason: String = L.passcode.unlockTouchIdReason) {
        self.model = model
        self.reason = reason
        self.accountManager = accountManager
        self.store = store
        self.tools = tools
        model.authorize = { [weak self] passcode, submit in
            self?.authorize(passcode, submit)
        }
        model.onRejected = { [weak self] in
            self?.rejected()
        }
        model.onAccepted = { [weak self] in
            self?.accepted()
        }
        model.stopFace = { [weak self] in
            self?.stopFace()
        }
        model.retryFace = { [weak self] in
            self?.retryFace()
        }
        _ = connect()
    }

    private func connect() -> PasscodeGuardStore? {
        if let store { return store }
        guard let accountManager = accountManager() else { return nil }
        let rootPath = StrictTouchId.rootPath(accountManager)
        let store = PasscodeGuardStore(accountManager)
        self.rootPath = rootPath
        self.store = store
        tools = .live(rootPath, reason: reason)
        return store
    }

    func prepare() {
        guard !isPrepared, let store = connect() else { return }
        isPrepared = true
        store.update({ settings in
            (settings.touchId, settings.attempts.remaining(at: .now()), settings.face.isOn)
        }, completion: { [weak self] mode, wait, usesFace in
            guard let self else { return }
            self.model.wait(wait)
            switch mode {
            case .off:
                self.model.isTouchIdVisible = false
            case .strict:
                if self.tools.hasFinger() {
                    self.model.isTouchIdVisible = true
                } else {
                    self.askForPasscode()
                }
            case .macPassword:
                if usesFace { self.model.isTouchIdVisible = false }
            }
        })
    }

    func request(automatic: Bool = false, allowingMacPassword: @escaping () -> Void = {}) {
        store?.update({ ($0.touchId, $0.face) }, completion: { [weak self] mode, face in
            switch mode {
            case .off:
                break
            case .strict:
                if !automatic { self?.requestSavedPasscode(face) }
            case .macPassword:
                if !face.isOn { allowingMacPassword() }
            }
        })
    }

    private func closePrompt() {
        prompt?.invalidate()
        prompt = nil
    }

    func cancel() {
        closePrompt()
        submission = nil
        stopFace()
    }

    private func requestSavedPasscode(_ face: FaceGuard) {
        guard prompt == nil, model.face == nil, !model.isVerifying, !model.isShowingRecovery else { return }
        guard tools.hasFinger() else {
            askForPasscode()
            return
        }
        let context = StrictTouchId.context()
        prompt = context
        if face.isOn, !face.asksToTurn, !isFaceBlocked, !tools.isLidClosed() { startLook(face, isEarly: true) }
        tools.readFinger(context) { [weak self] result in
            guard let self, self.prompt === context else { return }
            self.prompt = nil
            if case .failure = result { self.dropLook() }
            switch result {
            case let .success(passcode):
                self.fingerRead(passcode)
            case .failure(.cancelled):
                self.model.notice = nil
                self.model.focusInput()
            case .failure(.unavailable):
                self.model.notice = .touchIdUnavailable
                self.model.focusInput()
            case .failure(.unreadable):
                self.askForPasscode()
            }
        }
    }

    func fingerRead(_ passcode: String) {
        model.notice = nil
        submission = .finger
        isCleared = false
        remember { $0.read = passcode }
        advance { [weak self] in
            self?.model.onValue(passcode)
        }
    }

    private func askForPasscode() {
        needsNewKey = true
        model.isTouchIdVisible = false
        model.notice = .touchIdNeedsPasscode
        model.focusInput()
    }

    private func authorize(_ passcode: String, _ submit: @escaping () -> Void) {
        guard !passcode.isEmpty else {
            if model.isTouchIdVisible {
                model.touchIdImpl()
            } else {
                model.refuse()
            }
            return
        }
        guard let store else {
            isCleared = false
            submit()
            return
        }
        store.update({ ($0.attempts.remaining(at: .now()), $0.face.isOn) }, completion: { [weak self] wait, usesFace in
            guard let self else { return }
            self.model.wait(wait)
            if wait > 0 {
                self.model.refuse()
                return
            }
            self.submission = .typed(passcode)
            self.isCleared = !usesFace
            guard usesFace else {
                submit()
                return
            }
            self.model.setVerifying(true, animated: true)
            self.tools.isRight(passcode) { [weak self] isRight in
                guard let self else { return }
                self.model.setVerifying(false, animated: true)
                if isRight {
                    self.remember { $0.typed = passcode }
                    self.advance(submit)
                } else {
                    submit()
                }
            }
        })
    }

    func clear(_ passcode: String, then open: @escaping () -> Void) {
        remember { $0.typed = passcode }
        advance(open)
    }

    private func remember(_ change: (inout Keys) -> Void) {
        let now = tools.now()
        if now - keys.givenAt > Self.keysLast { keys = Keys() }
        change(&keys)
        keys.givenAt = now
    }

    private func advance(_ submit: @escaping () -> Void) {
        store?.update({ ($0.touchId == .strict, $0.face) }, completion: { [weak self] usesTouchId, face in
            guard let self else { return }
            let step = UnlockRule(usesTouchId: usesTouchId, usesFace: face.isOn, isLidClosed: face.isOn && self.tools.isLidClosed(), isFaceBlocked: self.isFaceBlocked).next(finger: self.keys.read != nil, passcode: self.keys.typed != nil)
            if step != .face { self.dropLook() }
            if step != .finger { self.closePrompt() }
            switch step {
            case .open:
                self.open(submit)
            case .face:
                self.lookAtFace(face, miss: nil, submit)
            case .finger:
                self.model.notice = self.model.isTouchIdVisible ? .faceNeedsFinger : .faceNeedsBoth
            case .passcode:
                self.model.notice = .faceNeedsPasscode
                self.model.focusInput()
            }
        })
    }

    private func open(_ submit: @escaping () -> Void) {
        isCleared = true
        if let typed = keys.typed, keys.read != nil {
            submission = .typed(typed)
            model.onValue(typed)
        } else {
            submit()
        }
    }

    @discardableResult
    private func startLook(_ face: FaceGuard, isEarly: Bool) -> Look {
        dropLook()
        let look = Look(isEarly: isEarly)
        self.look = look
        tools.look(model.coldStart ? .launch : .lock, face, isEarly, { prompt in
            look.prompt = prompt
            look.onChange()
        }, { [tools] sighting in
            look.seen = (sighting, tools.now())
            look.onChange()
        })
        return look
    }

    private func dropLook() {
        guard look != nil else { return }
        look = nil
        tools.stopLooking()
    }

    private func takeEarlyLook() -> Look? {
        guard let look, look.isEarly else { return nil }
        if let seen = look.seen, !Self.isCertain(seen.sighting) || tools.now() - seen.at > Self.earlyLookLasts {
            dropLook()
            return nil
        }
        tools.keepHeldLook()
        return look
    }

    private static func isCertain(_ sighting: FaceSighting) -> Bool {
        switch sighting {
        case .user, .stranger, .fake: return true
        case .nobody, .unclear, .dark, .blind: return false
        }
    }

    private func lookAtFace(_ face: FaceGuard, miss: String?, _ submit: @escaping () -> Void) {
        model.notice = nil
        let look = takeEarlyLook() ?? startLook(face, isEarly: false)
        look.onChange = { [weak self, weak look] in
            guard let self, let look, self.look === look else { return }
            if let seen = look.seen {
                self.look = nil
                if look.isEarly, !Self.isCertain(seen.sighting) {
                    self.lookAtFace(face, miss: miss, submit)
                } else {
                    self.judge(seen.sighting, face, submit)
                }
            } else {
                var prompt = look.prompt
                prompt.miss = miss
                self.model.face = prompt
            }
        }
        look.onChange()
    }

    private func judge(_ sighting: FaceSighting, _ face: FaceGuard, _ submit: @escaping () -> Void) {
        if sighting == .user {
            model.face = nil
            hasPassedFace = true
            open(submit)
            return
        }
        if Self.isCertain(sighting) || (face.asksToTurn && sighting != .blind) {
            misses += 1
            isFaceBlocked = misses >= Self.mostMisses
        } else {
            isFaceBlocked = true
        }
        if isFaceBlocked {
            model.face = nil
            advance(submit)
        } else {
            lookAtFace(face, miss: sighting.rawValue, submit)
        }
    }

    private func stopFace() {
        look = nil
        tools.stopLooking()
        keys = Keys()
        model.face = nil
    }

    private func retryFace() {
        guard model.face == nil, !model.isVerifying else { return }
        isFaceBlocked = false
        misses = 0
        model.notice = nil
        if tools.now() - keys.givenAt > Self.keysLast { keys = Keys() }
        guard let passcode = keys.typed ?? keys.read else {
            model.focusInput()
            return
        }
        submission = keys.typed == nil ? .finger : .typed(passcode)
        advance { [weak self] in
            self?.model.onValue(passcode)
        }
    }

    private func rejected() {
        keys = Keys()
        if case .finger = submission {
            askForPasscode()
        } else {
            if store == nil { prepare() }
            store?.update({ settings in
                let now = PasscodeClock.now()
                settings.attempts.recordFailure(at: now)
                return settings.attempts.remaining(at: now)
            }, completion: { [weak self] wait in
                self?.model.wait(wait)
            })
        }
        submission = nil
    }

    private func accepted() {
        let event = FaceEvent(place: model.coldStart ? .launch : .lock, outcome: .withoutFace)
        let hasPassedFace = hasPassedFace
        store?.update({ settings -> FaceGuard in
            settings.attempts = PasscodeAttempts()
            return settings.face
        }, completion: { [tools] face in
            if face.isOn, !hasPassedFace { tools.note(event, face) }
        })
        if #available(macOS 10.15, *), needsNewKey, let rootPath, let store, case let .typed(passcode) = submission {
            StrictTouchId.save(passcode, rootPath: rootPath, store: store)
        }
        needsNewKey = false
        self.hasPassedFace = false
        cancel()
    }

    deinit {
        prompt?.invalidate()
        tools.stopLooking()
    }
}
