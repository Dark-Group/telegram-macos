import InputDataUI
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit

public enum LockCheck {
    public static func pass(context: any AccountContextProtocol, navigation: NavigationViewController, reason: String, completion: @escaping () -> Void) {
        let accountManager = context.sharedContext.accountManager
        _ = (accountManager.accessChallengeData() |> take(1) |> deliverOnMainQueue).start(next: { challenge in
            guard challenge.data.isLockable else {
                completion()
                return
            }
            PasscodeGuardStore(accountManager).update({ $0.touchId == .strict }, completion: { usesTouchId in
                askForKey(accountManager, usesTouchId: usesTouchId, reason: reason, askPasscode: {
                    askForPasscode(context, navigation, completion)
                }, completion: completion)
            })
        })
    }

    static func askForKey(_ accountManager: AccountManager<TelegramAccountManagerTypes>, usesTouchId: Bool, reason: String, askPasscode: @escaping () -> Void, completion: @escaping () -> Void) {
        guard #available(macOS 10.15, *), usesTouchId else {
            askPasscode()
            return
        }
        StrictTouchId.read(StrictTouchId.vault(StrictTouchId.rootPath(accountManager)), context: StrictTouchId.context(), reason: reason) { result in
            switch result {
            case .success: completion()
            case .failure(.cancelled): break
            case .failure: askPasscode()
            }
        }
    }

    private static func askForPasscode(_ context: any AccountContextProtocol, _ navigation: NavigationViewController, _ completion: @escaping () -> Void) {
        PasscodeLoomScreens.ensureRegistered()
        guard let controller = LoomScreens.controller("settings.passcode", context: context, native: ["mode": PasscodeMode.confirm]) as? LoomScreenController else { return }
        controller.popFromStack = { [weak controller, weak navigation] in
            guard let controller, let navigation, navigation.controller === controller else { return }
            navigation.back(animationStyle: .push)
            completion()
        }
        navigation.push(controller)
    }
}
