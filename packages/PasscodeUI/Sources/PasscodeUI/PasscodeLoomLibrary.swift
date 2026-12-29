import AppAnalytics
import BuildConfig
import Foundation
import LoomCore
import LoomTelegram
import LoomUI
import SwiftSignalKit
import TelegramContext
import TelegramCore

extension PasscodeMode {
    var loom: (id: String, title: String, analytics: AnalyticsScreen) {
        switch self {
        case .install:
            return ("install", "PasscodeController.Install.Title", .settingsPrivacyPasscodeSetup)
        case .change:
            return ("change", "PasscodeController.Change.Title", .settingsPrivacyPasscodeSetup)
        case .disable:
            return ("disable", "PasscodeController.Disable.Title", .settingsPrivacyPasscodeSetup)
        case .walletProtection:
            return ("walletProtection", "PasscodeController.WalletProtection.Title", .walletProtection)
        case .walletBiometrics:
            return ("walletBiometrics", "PasscodeController.WalletBiometrics.Title", .walletProtection)
        case .strictTouchId: // ASSISTANT-HOOK
            return ("touchId", "PasscodeController.TouchId.Title", .settingsPrivacyPasscodeSetup)
        case .macPassword: // ASSISTANT-HOOK
            return ("macPassword", "PasscodeController.MacPassword.Title", .settingsPrivacyPasscodeSetup)
        case .face: // ASSISTANT-HOOK
            return ("face", "PasscodeController.Face.Title", .settingsPrivacyPasscodeSetup)
        case .faceChange: // ASSISTANT-HOOK
            return ("faceChange", "PasscodeController.Face.Title", .settingsPrivacyPasscodeSetup)
        case .confirm: // ASSISTANT-HOOK
            return ("faceChange", "Passlock.EnterYourPasscode", .settingsPrivacyPasscodeSetup)
        }
    }
}

public enum PasscodeLoomLibrary {
    public static func make() -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.passcode])
        libraries.implementAction("passcode.measure") { _, call in
            call.send("measured", [.int(PasscodeStrength(passcode: secret(call, "passcode.new")).rawValue)])
        }
        return libraries
    }

    private static func secret(_ call: LoomCall, _ name: String) -> String {
        (call.origin as? LoomView)?.secretField(name).text ?? ""
    }

    static func make(context: any AccountContextProtocol, mode: PasscodeMode, installsForWallet: Bool) -> LoomLibraries {
        let libraries = make()
        let sharedContext = context.sharedContext
        let rootPath = (sharedContext.accountManager.basePath as NSString).deletingLastPathComponent
        let verification = PasscodeVerification()
        let accountManager = sharedContext.accountManager
        var needsSpareKey = mode == .strictTouchId || mode == .face // ASSISTANT-HOOK
        if mode == .change { // ASSISTANT-HOOK
            PasscodeGuardStore(accountManager).update({ $0.touchId == .strict || $0.face.isOn }, completion: { needsSpareKey = $0 })
        }

        libraries.implementAction("passcode.checkNew") { args, call in
            let code = secret(call, "passcode.new")
            let again = secret(call, "passcode.again")
            call.send(args[0].text, [
                .bool(code.isEmpty),
                .bool(again.isEmpty),
                .bool(code != again),
                .bool(code == AppEncryptionParameters.defaultKey()),
                .bool(args[1].isTruthy),
                .bool(needsSpareKey && !StrictTouchId.isSpareKey(code)), // ASSISTANT-HOOK
            ])
        }
        libraries.implementSource("passcode.walletProtectionEnabled") { args, _, update in
            guard args.first?.isTruthy == true else { return {} }
            let disposable = (PasscodeCredentialHooks.shared.walletProtection() |> take(1) |> deliverOnMainQueue).start(next: { protection in
                update(.bool(protection?.enabled ?? false))
            })
            return { disposable.dispose() }
        }
        libraries.implementAction("passcode.verifyCurrent") { args, call in
            let event = args[0].text
            let current = secret(call, "passcode.current")
            let started = verification.run({
                guard !current.isEmpty, current != AppEncryptionParameters.defaultKey() else { return false }
                let encryption = AppEncryptionParameters(path: rootPath)
                encryption.applyPasscode(current)
                return encryption.decrypt() != nil
            }, completion: { valid in
                call.send(event, [.bool(valid), .bool(StrictTouchId.isSpareKey(current))]) // ASSISTANT-HOOK
            })
            if !started { call.send(event, [.bool(false)]) }
        }
        libraries.implementAction("passcode.apply") { args, call in
            let event = args[0].text
            let current = secret(call, "passcode.current")
            let replacement = secret(call, "passcode.new")
            let walletResetConfirmed = args[1].isTruthy
            let hooks = PasscodeCredentialHooks.shared

            let operation: (@escaping PasscodeCredentialSyncCompletion) -> Void
            switch mode {
            case .install:
                operation = { hooks.passcodeInstalled(replacement, $0) }
            case .change:
                operation = { hooks.passcodeChanged(current, replacement, $0) }
            case .disable:
                operation = { hooks.passcodeDisabled(current, $0) }
            case let .walletProtection(enabled):
                operation = { hooks.setWalletProtection(enabled, current, $0) }
            case let .walletBiometrics(enabled):
                operation = { hooks.setWalletBiometrics(enabled, current, $0) }
            case .strictTouchId: // ASSISTANT-HOOK
                operation = { completion in
                    guard #available(macOS 10.15, *) else {
                        completion(.failure(.touchIdUnavailable))
                        return
                    }
                    StrictTouchId.enroll(current: current, replacement: replacement, rootPath: rootPath) { error in
                        if let error {
                            completion(.failure(error))
                        } else if replacement.isEmpty {
                            completion(.success(()))
                        } else {
                            hooks.passcodeChanged(current, replacement) { result in
                                if case .failure = result { StrictTouchId.discardEnrollment(rootPath: rootPath) }
                                completion(result)
                            }
                        }
                    }
                }
            case .macPassword: // ASSISTANT-HOOK
                operation = { completion in
                    StrictTouchId.allowMacPassword(passcode: current, accountManager: accountManager) { error in
                        completion(error.map { .failure($0) } ?? .success(()))
                    }
                }
            case .face: // ASSISTANT-HOOK
                operation = { completion in
                    StrictTouchId.confirm(current, accountManager: accountManager) { error in
                        if let error {
                            completion(.failure(error))
                        } else if replacement.isEmpty {
                            completion(.success(()))
                        } else {
                            hooks.passcodeChanged(current, replacement, completion)
                        }
                    }
                }
            case .faceChange, .confirm: // ASSISTANT-HOOK
                operation = { completion in
                    StrictTouchId.isRight(current, rootPath: rootPath) { completion($0 ? .success(()) : .failure(.invalidCode)) }
                }
            }

            let complete: PasscodeCredentialSyncCompletion = { result in
                Queue.mainQueue().async {
                    switch result {
                    case let .failure(error):
                        let (status, seconds) = outcome(error)
                        call.send(event, [.string(status), .int(seconds)])
                    case .success:
                        switch mode {
                        case .install where installsForWallet:
                            hooks.setWalletProtection(true, replacement) { protection in
                                Queue.mainQueue().async {
                                    let status = (try? protection.get()) == nil ? "installedWithoutWalletProtection" : "saved"
                                    commit(sharedContext: sharedContext, mode: mode, replacement: replacement) {
                                        call.send(event, [.string(status), .int(0)])
                                    }
                                }
                            }
                        case .install, .change, .disable:
                            commit(sharedContext: sharedContext, mode: mode, replacement: replacement) {
                                call.send(event, [.string("saved"), .int(0)])
                            }
                        case .walletProtection, .walletBiometrics, .macPassword, .confirm: // ASSISTANT-HOOK
                            call.send(event, [.string("saved"), .int(0)])
                        case .face: // ASSISTANT-HOOK
                            if replacement.isEmpty {
                                call.send(event, [.string("saved"), .int(0)])
                            } else {
                                commit(sharedContext: sharedContext, mode: .change, replacement: replacement) {
                                    call.send(event, [.string("saved"), .int(0)])
                                }
                            }
                        case let .faceChange(name, value): // ASSISTANT-HOOK
                            guard let change = FaceChange(name, value: value) else { return }
                            FaceSettings.commit(change, accountManager: accountManager) {
                                call.send(event, [.string("saved"), .int(0)])
                            }
                        case .strictTouchId: // ASSISTANT-HOOK
                            guard #available(macOS 10.15, *) else { return }
                            let turnOn = {
                                StrictTouchId.turnOn(passcode: replacement.isEmpty ? current : replacement, accountManager: accountManager) { error in
                                    call.send(event, [.string(error.map { outcome($0).0 } ?? "saved"), .int(0)])
                                }
                            }
                            if replacement.isEmpty {
                                turnOn()
                            } else {
                                commit(sharedContext: sharedContext, mode: mode, replacement: replacement, completion: turnOn)
                            }
                        }
                    }
                }
            }
            if walletResetConfirmed {
                hooks.retryAfterWalletProtectionReset(current: mode == .install ? nil : current, operation: operation, completion: complete)
            } else {
                operation(complete)
            }
        }
        return libraries
    }

    private static func outcome(_ error: PasscodeCredentialSyncError) -> (String, Int) {
        switch error {
        case .invalidCode:
            return ("invalidCode", 0)
        case let .cooldown(seconds):
            return ("cooldown", seconds)
        case .failed:
            return ("failed", 0)
        case .recoveryRequired:
            return ("recoveryRequired", 0)
        case .walletPasscodeWithoutDatabasePasscode:
            return ("earlierWalletPasscode", 0)
        case .walletPasscodeMismatch:
            return ("differentWalletPasscode", 0)
        case .touchIdCancelled: // ASSISTANT-HOOK
            return ("touchIdCancelled", 0)
        case .touchIdUnavailable: // ASSISTANT-HOOK
            return ("touchIdUnavailable", 0)
        }
    }

    private static func commit(sharedContext: any SharedAccountContextProtocol, mode: PasscodeMode, replacement: String, completion: @escaping () -> Void) {
        let disabling = mode == .disable
        sharedContext.appEncryptionValue.applyPasscode(disabling ? AppEncryptionParameters.defaultKey() : replacement)
        let challenge: PostboxAccessChallengeData = disabling ? .none : .plaintextPassword(value: "")
        _ = (sharedContext.accountManager.transaction { transaction in
            transaction.setAccessChallengeData(challenge)
        } |> deliverOnMainQueue).start(completed: {
            switch mode {
            case .install:
                Analytics.shared.send(AnalyticsEvents.settingsChange(.privacyPasscode(.enabled)))
            case .change: // ASSISTANT-HOOK
                StrictTouchId.passcodeChanged(replacement, accountManager: sharedContext.accountManager)
            case .disable:
                StrictTouchId.turnOff(sharedContext.accountManager) // ASSISTANT-HOOK
                FaceSettings.commit(.off, accountManager: sharedContext.accountManager) // ASSISTANT-HOOK
                Analytics.shared.send(AnalyticsEvents.settingsChange(.privacyPasscode(.disabled)))
            default:
                break
            }
            completion()
        })
    }
}
