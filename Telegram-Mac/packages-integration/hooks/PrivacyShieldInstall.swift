import AIAssistantUI
import AppKit
import CallVideoLayer
import PasscodeUI
import SwiftSignalKit

private var privacyShield: Any?

func installPrivacyShield() {
    guard #available(macOS 14.0, *) else { return }
    var observer: NSObjectProtocol?
    observer = NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { _ in
        observer.map(NotificationCenter.default.removeObserver)
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        _ = (delegate.isPasscodeLocked |> take(1) |> deliverOnMainQueue).start(next: { _ in
            guard privacyShield == nil, let context = delegate.sharedApplicationContextValue else { return }
            privacyShield = PrivacyShield(accountManager: context.sharedContext.accountManager, hooks: privacyShieldHooks(delegate, context))
        })
    }
}

@available(macOS 14.0, *)
private func privacyShieldHooks(_ delegate: AppDelegate, _ context: SharedApplicationContext) -> PrivacyShieldHooks {
    let sharedContext = context.sharedContext
    return PrivacyShieldHooks(isLocked: delegate.isPasscodeLocked, lock: {
        context.notificationManager.updatePasslock(.single(true))
    }, isInCall: {
        sharedContext.hasActiveCall
    }, lockWindows: {
        var windows = [NSWindow]()
        delegate.enumerateAccountContexts { windows.append($0.window) }
        delegate.enumerateExternalChatContexts { windows.append($0.window) }
        return windows
    }, isUncovered: { window in
        let calls = [sharedContext.peerCall?.window, sharedContext.getCrossAccountGroupCall()?.window.window]
        let kind = String(describing: type(of: window))
        let isSystemMenu = kind.hasPrefix("NS") && (kind.contains("Menu") || kind.contains("StatusBar"))
        return isSystemMenu || calls.contains { $0 === window } || ["PictureInPicture", "CallTransition", "AIFloatingOverlay"].contains(where: kind.contains)
    }, hideAssistant: { isHidden in
        AIFloatingAssistant.isLocked = isHidden
        if isHidden { HiddenChatsCoordinator.shared.leaveAll() }
    }, cornerRadius: CallWindowTransition.windowCornerRadius)
}
