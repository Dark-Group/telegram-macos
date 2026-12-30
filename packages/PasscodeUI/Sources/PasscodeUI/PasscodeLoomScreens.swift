import InputDataUI
import LoomCore
import TelegramContext

public enum PasscodeLoomScreens {
    public static func register() {
        LoomScreenRegistry.registerScreen("passcode.coldstart", bundle: .module) { _, arguments in
            guard let lock = arguments.native("lock", as: (any PasscodeLockSession).self) else {
                return nil
            }
            return LoomScreenConfiguration(
                libraries: ColdStartLockLoomLibrary.make(lock),
                meta: PasscodeLockLoomLibrary.meta,
                onClose: { [weak lock] in lock?.disappear() }
            )
        }
        LoomScreenRegistry.registerScreen("passcode.check", bundle: .module) { _, arguments in // ASSISTANT-HOOK
            guard let lock = arguments.native("lock", as: (any PasscodeLockSession).self) else { return nil }
            return LoomScreenConfiguration(libraries: ColdStartLockLoomLibrary.make(lock), onClose: { [weak lock] in lock?.disappear() })
        }
        LoomScreenRegistry.registerScreen("settings.passcode", bundle: .module) { environment, arguments in
            if let context = arguments.context,
               let mode = arguments.native("mode", as: PasscodeMode.self) {
                let installsForWallet = arguments.native("installsForWallet", as: Bool.self) ?? false
                let presentation = mode.loom
                return LoomScreenConfiguration(
                    title: environment.context.localize(presentation.title),
                    state: ["mode": .string(presentation.id), "interactive": .bool(true)],
                    libraries: PasscodeLoomLibrary.make(context: context, mode: mode, installsForWallet: installsForWallet),
                    meta: ["analytics": .string(presentation.analytics.rawValue)]
                )
            }
            return LoomScreenConfiguration(libraries: PasscodeLoomLibrary.make())
        }
        LoomScreenRegistry.registerScreen("settings.passcode_settings", bundle: .module, requiresAccount: true) { _, arguments in
            guard let context = arguments.context else {
                return nil
            }
            let installsForWallet = arguments.native("installsForWallet", as: Bool.self) ?? false
            var libraries = PasscodeSettingsLoomLibrary.make(context: context, installsForWallet: installsForWallet)
            if #available(macOS 14.0, *) { // ASSISTANT-HOOK
                libraries = libraries.merged(with: FaceHistoryLoomLibrary.make(FaceCheckAccess.journal(StrictTouchId.rootPath(context.sharedContext.accountManager))))
            }
            return LoomScreenConfiguration(libraries: libraries)
        }
        if #available(macOS 14.0, *) { // ASSISTANT-HOOK
            for id in ["settings.face"] + (FaceCheckAccess.isTestEnabled ? ["settings.face_test"] : []) {
                LoomScreenRegistry.registerScreen(id, bundle: .module, requiresAccount: true) { _, arguments in
                    guard let context = arguments.context else { return nil }
                    let screen = FaceCheckScreen(accountManager: context.sharedContext.accountManager)
                    return LoomScreenConfiguration(libraries: screen.libraries, media: { screen.media($0, $1) })
                }
            }
            LoomScreenRegistry.registerScreen("settings.face_history", bundle: .module, requiresAccount: true) { _, arguments in
                guard let context = arguments.context else { return nil }
                let journal = FaceCheckAccess.journal(StrictTouchId.rootPath(context.sharedContext.accountManager))
                let libraries = PasscodeSettingsLoomLibrary.make(context: context, installsForWallet: false).merged(with: FaceHistoryLoomLibrary.make(journal))
                return LoomScreenConfiguration(libraries: libraries, media: { element, _ in FaceHistoryLoomLibrary.media(element, journal) })
            }
        }
    }

    static func ensureRegistered() {
        if LoomScreenRegistry.entry("passcode.coldstart") == nil
            || LoomScreenRegistry.entry("passcode.check") == nil // ASSISTANT-HOOK
            || LoomScreenRegistry.entry("settings.passcode") == nil
            || LoomScreenRegistry.entry("settings.passcode_settings") == nil {
            register()
        }
    }
}
