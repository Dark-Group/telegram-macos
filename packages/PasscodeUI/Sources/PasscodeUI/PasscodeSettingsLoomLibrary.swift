import Cocoa
import FaceCheck // ASSISTANT-HOOK
import InAppSettings
import InputDataUI
import LocalAuthentication
import LoomCore
import LoomTelegram
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit

enum PasscodeSettingsLoomLibrary {
    static func record(hasPasscode: Bool, timeout: Int32?, biometric: Bool, useTouchId: Bool, macPassword: Bool, face: FaceGuard, walletAvailable: Bool, walletProtection: PasscodeWalletProtection?, walletBiometricsAvailable: Bool) -> Value {
        return .record([
            "ready": .bool(true),
            "hasPasscode": .bool(hasPasscode),
            "timeout": timeout.map { .int(Int($0)) } ?? .null,
            "biometric": .bool(biometric),
            "useTouchId": .bool(useTouchId),
            "macPassword": .bool(macPassword), // ASSISTANT-HOOK
            "faceTest": .bool(FaceCheckAccess.isTestEnabled && FaceCheckAccess.isSupported), // ASSISTANT-HOOK
            "face": .record([ // ASSISTANT-HOOK
                "supported": .bool(FaceCheckAccess.isSupported),
                "models": .bool(FaceCheckAccess.hasModels),
                "on": .bool(face.isOn),
                "turn": .bool(face.asksToTurn),
                "away": .int(Int(face.away.rawValue)),
                "presence": .bool(face.checksPresence),
                "interval": .int(Int(face.interval)),
                "lockAfter": .int(Int(face.lockAfter)),
                "keepDays": .int(Int(face.keepDays)),
                "intervals": .list(FaceGuard.intervals.map { .int(Int($0)) }),
                "lockTimes": .list(FaceGuard.lockTimes.map { .int(Int($0)) }),
                "keepChoices": .list(FaceGuard.keepChoices.map { .int(Int($0)) }),
            ]),
            "walletAvailable": .bool(walletAvailable),
            "walletProtection": walletProtection.map {
                .record(["enabled": .bool($0.enabled), "biometricsEnabled": .bool($0.biometricsEnabled)])
            } ?? .null,
            "walletBiometricsAvailable": .bool(walletBiometricsAvailable),
        ])
    }

    static func make(context: any AccountContextProtocol, installsForWallet: Bool) -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.passcodeSettings])
        let accountManager = context.sharedContext.accountManager
        let walletAvailable = context.appConfiguration.getBoolValue("wallet_available", orElse: false)

        libraries.implementSource("passcodeSettings.state") { _, _, update in
            let signal = combineLatest(accountManager.accessChallengeData(), passcodeSettingsView(accountManager), PasscodeGuardSettings.view(accountManager), PasscodeCredentialHooks.shared.walletProtection())
            let disposable = (signal |> deliverOnMainQueue).start(next: { passcode, settings, guardSettings, walletProtection in // ASSISTANT-HOOK
                let hasPasscode: Bool
                switch passcode.data {
                case .none: hasPasscode = false
                default: hasPasscode = true
                }
                let laContext = LAContext()
                update(record(hasPasscode: hasPasscode, timeout: settings.timeout, biometric: true, useTouchId: guardSettings.touchId != .off, macPassword: guardSettings.touchId == .macPassword, face: guardSettings.face, walletAvailable: walletAvailable, walletProtection: walletProtection, walletBiometricsAvailable: laContext.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)))
            })
            return { disposable.dispose() }
        }
        func openFace(_ id: String, _ navigation: NavigationViewController) { // ASSISTANT-HOOK
            PasscodeLoomScreens.ensureRegistered()
            guard let controller = LoomScreens.controller(id, context: context) else { return }
            DispatchQueue.main.async { navigation.push(controller) }
        }
        func navigation(_ call: LoomCall) -> NavigationViewController { // ASSISTANT-HOOK
            return (call.origin as? NSView).flatMap { LoomScreenController.owner(of: $0) }?.navigationController ?? context.bindings.rootNavigation()
        }
        libraries.implementAction("passcodeSettings.openFaceTest") { _, call in // ASSISTANT-HOOK
            openFace("settings.face_test", navigation(call))
        }
        libraries.implementAction("passcodeSettings.openFaceHistory") { _, call in // ASSISTANT-HOOK
            openFace("settings.face_history", navigation(call))
        }
        libraries.implementAction("passcodeSettings.changeFace") { args, call in // ASSISTANT-HOOK
            let name = args.first?.text ?? ""
            let value = args.count > 1 ? args[1].asInt ?? (args[1].isTruthy ? 1 : 0) : nil
            guard let change = FaceChange(name, value: value) else { return }
            let apply = {
                FaceSettings.change(change, accountManager: accountManager, askPasscode: {
                    push(.faceChange(name, value), call)
                })
            }
            if change == .off { PasscodeCheck.beforeWeakening(context, false, apply) } else { apply() }
        }
        func push(_ mode: PasscodeMode, _ call: LoomCall) { // ASSISTANT-HOOK
            PasscodeLoomScreens.ensureRegistered()
            guard let controller = LoomScreens.controller(
                "settings.passcode",
                context: context,
                native: ["mode": mode, "installsForWallet": installsForWallet]
            ) as? LoomScreenController else { return }
            let navigation = navigation(call)
            controller.popFromStack = { [weak controller, weak navigation] in
                guard let controller, let navigation, navigation.controller === controller else { return }
                navigation.back(animationStyle: .push)
                if mode == .face {
                    FaceSettings.turnOnIfLearned(accountManager: accountManager, otherwise: { openFace("settings.face", navigation) })
                }
            }
            navigation.push(controller)
        }
        libraries.implementAction("passcodeSettings.open") { args, call in
            let mode: PasscodeMode
            switch args.first?.text {
            case "install": mode = .install
            case "change": mode = .change
            case "disable": // ASSISTANT-HOOK
                PasscodeCheck.beforeWeakening(context, true) { push(.disable, call) }
                return
            case "walletProtection": mode = .walletProtection(enabled: args.count > 1 && args[1].isTruthy)
            case "walletBiometrics": mode = .walletBiometrics(enabled: args.count > 1 && args[1].isTruthy)
            case "touchId": mode = .strictTouchId // ASSISTANT-HOOK
            case "macPassword": mode = .macPassword // ASSISTANT-HOOK
            case "face": mode = .face // ASSISTANT-HOOK
            default: return
            }
            push(mode, call) // ASSISTANT-HOOK
        }
        libraries.implementAction("passcodeSettings.setTimeout") { args, _ in
            let seconds = args.first?.asInt ?? -1
            _ = updatePasscodeSettings(accountManager, {
                $0.withUpdatedTimeout(seconds < 0 ? nil : Int32(seconds))
            }).start()
        }
        libraries.implementAction("passcodeSettings.turnOffTouchId") { _, call in // ASSISTANT-HOOK
            PasscodeCheck.beforeWeakening(context, false) {
                FaceSettings.change(.touchIdOff, accountManager: accountManager, askPasscode: { push(.faceChange("touchIdOff", nil), call) })
            }
        }
        return libraries
    }
}
