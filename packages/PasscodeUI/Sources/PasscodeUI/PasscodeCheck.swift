import Foundation
import InputDataUI
import LoomCore
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit

public final class PasscodeCheck {
    public enum Answer {
        case passed
        case cancelled
        case stuck
        case noPasscode
    }

    public static var beforeWeakening: (any AccountContextProtocol, _ isPasscodeOff: Bool, @escaping () -> Void) -> Void = { $2() }

    private weak var modal: ModalViewController?
    private var completion: ((Answer) -> Void)?

    public init(_ context: any AccountContextProtocol, heading: String, reason: String, completion: @escaping (Answer) -> Void) {
        self.completion = completion
        let accountManager = context.sharedContext.accountManager
        _ = (accountManager.accessChallengeData() |> take(1) |> deliverOnMainQueue).start(next: { [weak self] challenge in
            guard challenge.data.isLockable else {
                self?.finish(.noPasscode)
                return
            }
            PasscodeGuardStore(accountManager).update({ $0.touchId != .off }, completion: { [weak self] usesTouchId in
                self?.show(context, PasscodeLock(accountManager, useTouchId: usesTouchId, reason: reason, asksAtOnce: true, logoutImpl: { .single(false) }), heading)
            })
        })
    }

    public func cancel() {
        let modal = modal
        finish(.cancelled)
        modal?.close()
    }

    private func finish(_ answer: Answer) {
        let completion = completion
        self.completion = nil
        completion?(answer)
    }

    private func show(_ context: any AccountContextProtocol, _ lock: PasscodeLock, _ heading: String) {
        guard completion != nil else { return }
        PasscodeLoomScreens.ensureRegistered()
        var answer = Answer.cancelled
        let modal = LoomScreens.modal("passcode.check", context: context, state: ["heading": .string(heading)], native: ["lock": lock], onResult: { [weak lock] result in
            answer = result == .bool(true) ? .passed : lock?.lockModel.notice == .faceNeedsBoth ? .stuck : .cancelled
        }, onClose: { [weak self] in
            DispatchQueue.main.async { self?.finish(answer) }
        })
        guard let modal else {
            finish(.cancelled)
            return
        }
        self.modal = modal
        showModal(with: modal, for: context.window)
    }
}
