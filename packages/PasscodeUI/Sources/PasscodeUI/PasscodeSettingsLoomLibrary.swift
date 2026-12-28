import Cocoa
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
    static func record(hasPasscode: Bool, timeout: Int32?, biometric: Bool, useTouchId: Bool, macPassword: Bool, walletAvailable: Bool, walletProtection: PasscodeWalletProtection?, walletBiometricsAvailable: Bool) -> Value {
        return .record([
            "ready": .bool(true),
            "hasPasscode": .bool(hasPasscode),
            "timeout": timeout.map { .int(Int($0)) } ?? .null,
            "biometric": .bool(biometric),
            "useTouchId": .bool(useTouchId),
            "macPassword": .bool(macPassword), // ASSISTANT-HOOK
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
                update(record(hasPasscode: hasPasscode, timeout: settings.timeout, biometric: true, useTouchId: guardSettings.touchId != .off, macPassword: guardSettings.touchId == .macPassword, walletAvailable: walletAvailable, walletProtection: walletProtection, walletBiometricsAvailable: laContext.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)))
            })
            return { disposable.dispose() }
        }
        libraries.implementAction("passcodeSettings.open") { args, call in
            let mode: PasscodeMode
            switch args.first?.text {
            case "install": mode = .install
            case "change": mode = .change
            case "disable": mode = .disable
            case "walletProtection": mode = .walletProtection(enabled: args.count > 1 && args[1].isTruthy)
            case "walletBiometrics": mode = .walletBiometrics(enabled: args.count > 1 && args[1].isTruthy)
            case "touchId": mode = .strictTouchId // ASSISTANT-HOOK
            case "macPassword": mode = .macPassword // ASSISTANT-HOOK
            default: return
            }
            PasscodeLoomScreens.ensureRegistered()
            guard let controller = LoomScreens.controller(
                "settings.passcode",
                context: context,
                native: ["mode": mode, "installsForWallet": installsForWallet]
            ) as? LoomScreenController else { return }
            let navigation = (call.origin as? NSView).flatMap { LoomScreenController.owner(of: $0) }?.navigationController ?? context.bindings.rootNavigation()
            controller.popFromStack = { [weak controller, weak navigation] in
                guard let controller, let navigation, navigation.controller === controller else { return }
                navigation.back(animationStyle: .push)
            }
            navigation.push(controller)
        }
        libraries.implementAction("passcodeSettings.setTimeout") { args, _ in
            let seconds = args.first?.asInt ?? -1
            _ = updatePasscodeSettings(accountManager, {
                $0.withUpdatedTimeout(seconds < 0 ? nil : Int32(seconds))
            }).start()
        }
        libraries.implementAction("passcodeSettings.turnOffTouchId") { _, _ in // ASSISTANT-HOOK
            StrictTouchId.turnOff(accountManager)
        }
        return libraries
    }
}
