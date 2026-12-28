import Foundation
import LocalAuthentication
import Localization
import SwiftSignalKit
import TelegramCore

final class BiometricUnlock {
    private enum Submission {
        case typed(String)
        case finger
    }

    private let model: ColdStartLockModel
    private let rootPath: String?
    private let store: PasscodeGuardStore
    private var submission: Submission?
    private var needsNewKey = false
    private var prompt: LAContext?

    init(_ accountManager: AccountManager<TelegramAccountManagerTypes>?, model: ColdStartLockModel) {
        self.model = model
        self.rootPath = accountManager.map { StrictTouchId.rootPath($0) }
        self.store = PasscodeGuardStore(accountManager)
        model.authorize = { [weak self] passcode, submit in
            self?.authorize(passcode, submit)
        }
        model.onRejected = { [weak self] in
            self?.rejected()
        }
        model.onAccepted = { [weak self] in
            self?.accepted()
        }
    }

    func prepare() {
        store.update({ settings in
            (settings.touchId, settings.attempts.remaining(at: .now()))
        }, completion: { [weak self] mode, wait in
            guard let self else { return }
            self.model.wait(wait)
            switch mode {
            case .off:
                self.model.isTouchIdVisible = false
            case .strict:
                if self.hasSavedPasscode {
                    self.model.isTouchIdVisible = true
                } else {
                    self.askForPasscode()
                }
            case .macPassword:
                break
            }
        })
    }

    func request(automatic: Bool = false, allowingMacPassword: @escaping () -> Void = {}) {
        store.update({ $0.touchId }, completion: { [weak self] mode in
            switch mode {
            case .off:
                break
            case .strict:
                if !automatic { self?.requestSavedPasscode() }
            case .macPassword:
                allowingMacPassword()
            }
        })
    }

    func cancel() {
        prompt?.invalidate()
        prompt = nil
        submission = nil
    }

    private var hasSavedPasscode: Bool {
        guard #available(macOS 10.15, *), let rootPath else { return false }
        return StrictTouchId.vault(rootPath).exists
    }

    private func requestSavedPasscode() {
        guard #available(macOS 10.15, *), let rootPath, prompt == nil, !model.isVerifying, !model.isShowingRecovery else { return }
        let vault = StrictTouchId.vault(rootPath)
        guard vault.exists else {
            askForPasscode()
            return
        }
        let context = StrictTouchId.context()
        prompt = context
        StrictTouchId.read(vault, context: context, reason: L.passcode.unlockTouchIdReason) { [weak self] result in
            guard let self, self.prompt === context else { return }
            self.prompt = nil
            switch result {
            case let .success(passcode):
                self.model.notice = nil
                self.submission = .finger
                self.model.onValue(passcode)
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
        store.update({ $0.attempts.remaining(at: .now()) }, completion: { [weak self] wait in
            guard let self else { return }
            self.model.wait(wait)
            if wait > 0 {
                self.model.refuse()
            } else {
                self.submission = .typed(passcode)
                submit()
            }
        })
    }

    private func rejected() {
        if case .finger = submission {
            askForPasscode()
        } else {
            store.update({ settings in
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
        store.update { $0.attempts = PasscodeAttempts() }
        if #available(macOS 10.15, *), needsNewKey, let rootPath, case let .typed(passcode) = submission {
            StrictTouchId.save(passcode, rootPath: rootPath, store: store)
        }
        needsNewKey = false
        cancel()
    }

    deinit {
        prompt?.invalidate()
    }
}
