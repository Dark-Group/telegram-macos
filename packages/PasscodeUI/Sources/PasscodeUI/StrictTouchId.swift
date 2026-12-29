import BuildConfig
import Foundation
import InAppSettings
import LocalAuthentication
import Localization
import SwiftSignalKit
import TelegramCore

enum StrictTouchId {
    enum Failure: Error {
        case cancelled
        case unavailable
        case unreadable
    }

    private static let queue = Queue(name: "StrictTouchId", qos: .userInitiated)

    static func rootPath(_ accountManager: AccountManager<TelegramAccountManagerTypes>) -> String {
        return (accountManager.basePath as NSString).deletingLastPathComponent
    }

    @available(macOS 10.15, *)
    static func vault(_ rootPath: String) -> BiometricPasscodeVault {
        return BiometricPasscodeVault(url: URL(fileURLWithPath: rootPath).appendingPathComponent("passcode-touch-id"))
    }

    @available(macOS 10.15, *)
    private static func stagedVault(_ rootPath: String) -> BiometricPasscodeVault {
        return BiometricPasscodeVault(url: URL(fileURLWithPath: rootPath).appendingPathComponent("passcode-touch-id.new"))
    }

    static func isSpareKey(_ passcode: String) -> Bool {
        return passcode.count >= 10 && passcode.contains(where: { $0.isLetter }) && passcode.contains(where: { $0.isNumber })
    }

    static func context() -> LAContext {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        context.touchIDAuthenticationAllowableReuseDuration = 0
        return context
    }

    static func failure(_ error: Error) -> Failure {
        switch (error as? LAError)?.code {
        case .userCancel?, .appCancel?, .userFallback?, .authenticationFailed?, .invalidContext?:
            return .cancelled
        default:
            return .unavailable
        }
    }

    static func readFailure(_ error: Error) -> Failure {
        switch (error as? LAError)?.code {
        case .userCancel?, .appCancel?, .systemCancel?:
            return .cancelled
        default:
            return .unreadable
        }
    }

    @available(macOS 10.15, *)
    static func read(_ vault: BiometricPasscodeVault, context: LAContext, reason: String, completion: @escaping (Result<String, Failure>) -> Void) {
        context.localizedReason = reason
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, error in
            queue.async {
                let result: Result<String, Failure>
                if success {
                    result = Result { try vault.open(context) }.mapError { error in
                        Logger.shared.log("StrictTouchId", "the saved passcode could not be read: \(error)")
                        return readFailure(error)
                    }
                } else {
                    result = .failure(error.map(failure) ?? .unavailable)
                }
                context.invalidate()
                Queue.mainQueue().async {
                    completion(result)
                }
            }
        }
    }

    private static func fingerprints() -> Data? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return context.evaluatedPolicyDomainState
    }

    @available(macOS 10.15, *)
    static func save(_ passcode: String, rootPath: String, store: PasscodeGuardStore) {
        queue.async {
            let vault = vault(rootPath)
            let current = fingerprints()
            do {
                try vault.save(passcode)
            } catch {
                Logger.shared.log("StrictTouchId", "the passcode could not be saved: \(error)")
                vault.remove()
            }
            store.update { $0.fingerprints = current }
        }
    }

    @available(macOS 10.15, *)
    static func enroll(current: String, replacement: String, rootPath: String, completion: @escaping (PasscodeCredentialSyncError?) -> Void) {
        let passcode = replacement.isEmpty ? current : replacement
        queue.async {
            let vault = stagedVault(rootPath)
            let finish: (PasscodeCredentialSyncError?) -> Void = { error in
                if error != nil { vault.remove() }
                Queue.mainQueue().async { completion(error) }
            }
            guard isSpareKey(passcode), opensDatabase(current, rootPath: rootPath) else {
                finish(.invalidCode)
                return
            }
            do {
                try vault.save(passcode)
            } catch {
                Logger.shared.log("StrictTouchId", "the key could not be created: \(error)")
                finish(.touchIdUnavailable)
                return
            }
            read(vault, context: context(), reason: L.passcode.touchIdEnrollReason) { result in
                switch result {
                case let .success(saved):
                    finish(saved == passcode ? nil : .touchIdUnavailable)
                case .failure(.cancelled):
                    finish(.touchIdCancelled)
                case .failure:
                    finish(.touchIdUnavailable)
                }
            }
        }
    }

    static func confirm(_ passcode: String, accountManager: AccountManager<TelegramAccountManagerTypes>, completion: @escaping (PasscodeCredentialSyncError?) -> Void) {
        let rootPath = rootPath(accountManager)
        PasscodeGuardStore(accountManager).update({ $0.touchId }, completion: { mode in
            if #available(macOS 10.15, *), mode == .strict {
                confirmWithFinger(passcode, rootPath: rootPath, completion: completion)
            } else {
                isRight(passcode, rootPath: rootPath) { completion($0 && mode == .off ? nil : .invalidCode) }
            }
        })
    }

    @available(macOS 10.15, *)
    private static func confirmWithFinger(_ passcode: String, rootPath: String, completion: @escaping (PasscodeCredentialSyncError?) -> Void) {
        read(vault(rootPath), context: context(), reason: L.passcode.faceSetUpReason) { result in
            switch result {
            case let .success(saved):
                completion(saved == passcode ? nil : .invalidCode)
            case .failure(.cancelled):
                completion(.touchIdCancelled)
            case .failure:
                completion(.touchIdUnavailable)
            }
        }
    }

    @available(macOS 10.15, *)
    static func turnOn(passcode: String, accountManager: AccountManager<TelegramAccountManagerTypes>, completion: @escaping (PasscodeCredentialSyncError?) -> Void) {
        let rootPath = rootPath(accountManager)
        queue.async {
            let staged = stagedVault(rootPath)
            guard opensDatabase(passcode, rootPath: rootPath), rename(staged.url.path, vault(rootPath).url.path) == 0 else {
                staged.remove()
                Queue.mainQueue().async { completion(.touchIdUnavailable) }
                return
            }
            let current = fingerprints()
            setMode(.strict, fingerprints: current, accountManager: accountManager) { completion(nil) }
        }
    }

    static func discardEnrollment(rootPath: String) {
        guard #available(macOS 10.15, *) else { return }
        queue.async { stagedVault(rootPath).remove() }
    }

    static func allowMacPassword(passcode: String, accountManager: AccountManager<TelegramAccountManagerTypes>, completion: @escaping (PasscodeCredentialSyncError?) -> Void) {
        let rootPath = rootPath(accountManager)
        queue.async {
            guard opensDatabase(passcode, rootPath: rootPath) else {
                Queue.mainQueue().async { completion(.invalidCode) }
                return
            }
            removeVault(rootPath)
            setMode(.macPassword, fingerprints: nil, accountManager: accountManager) { completion(nil) }
        }
    }

    static func turnOff(_ accountManager: AccountManager<TelegramAccountManagerTypes>, completion: @escaping () -> Void = {}) {
        let rootPath = rootPath(accountManager)
        queue.async {
            removeVault(rootPath)
            setMode(.off, fingerprints: nil, accountManager: accountManager, completion: completion)
        }
    }

    static func passcodeChanged(_ passcode: String, accountManager: AccountManager<TelegramAccountManagerTypes>) {
        guard #available(macOS 10.15, *) else { return }
        let store = PasscodeGuardStore(accountManager)
        store.update({ ($0.touchId, $0.fingerprints) }, completion: { mode, saved in
            guard mode == .strict else { return }
            let rootPath = rootPath(accountManager)
            queue.async {
                if let saved, saved == fingerprints() {
                    save(passcode, rootPath: rootPath, store: store)
                } else {
                    removeVault(rootPath)
                }
            }
        })
    }

    private static func setMode(_ mode: TouchIdMode, fingerprints: Data?, accountManager: AccountManager<TelegramAccountManagerTypes>, completion: @escaping () -> Void) {
        PasscodeGuardStore(accountManager).update({ settings in
            settings.touchId = mode
            settings.fingerprints = fingerprints
        }, completion: {
            _ = (updateAdditionalSettingsInteractively(accountManager: accountManager, { $0.withUpdatedTouchId(mode != .off) }) |> deliverOnMainQueue).start(completed: completion)
        })
    }

    private static func removeVault(_ rootPath: String) {
        guard #available(macOS 10.15, *) else { return }
        vault(rootPath).remove()
        stagedVault(rootPath).remove()
    }

    static func isRight(_ passcode: String, rootPath: String, completion: @escaping (Bool) -> Void) {
        queue.async {
            let isRight = opensDatabase(passcode, rootPath: rootPath)
            Queue.mainQueue().async { completion(isRight) }
        }
    }

    private static func opensDatabase(_ passcode: String, rootPath: String) -> Bool {
        guard !passcode.isEmpty, passcode != AppEncryptionParameters.defaultKey() else { return false }
        let encryption = AppEncryptionParameters(path: rootPath)
        encryption.applyPasscode(passcode)
        return encryption.hasPasscode() && encryption.decrypt() != nil
    }
}
