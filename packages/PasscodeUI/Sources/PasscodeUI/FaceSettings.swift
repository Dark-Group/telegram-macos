import FaceCheck
import Foundation
import Localization
import SwiftSignalKit
import TelegramCore

enum FaceSettings {
    static func change(_ change: FaceChange, accountManager: AccountManager<TelegramAccountManagerTypes>, askPasscode: @escaping () -> Void) {
        PasscodeGuardStore(accountManager).update({ ($0.face, $0.touchId == .strict) }, completion: { face, usesTouchId in
            guard change.weakens(face) else {
                commit(change, accountManager: accountManager)
                return
            }
            guard #available(macOS 10.15, *), usesTouchId else {
                askPasscode()
                return
            }
            StrictTouchId.read(StrictTouchId.vault(StrictTouchId.rootPath(accountManager)), context: StrictTouchId.context(), reason: L.passcode.faceChangeReason) { result in
                switch result {
                case .success: commit(change, accountManager: accountManager)
                case .failure(.cancelled): break
                case .failure: askPasscode()
                }
            }
        })
    }

    static func commit(_ change: FaceChange, accountManager: AccountManager<TelegramAccountManagerTypes>, completion: @escaping () -> Void = {}) {
        PasscodeGuardStore(accountManager).update({ change.apply(to: &$0.face) }, completion: {
            guard #available(macOS 14.0, *) else {
                completion()
                return
            }
            let journal = FaceCheckAccess.journal(StrictTouchId.rootPath(accountManager))
            switch change {
            case .touchIdOff: StrictTouchId.turnOff(accountManager, completion: completion)
            case .clearHistory: journal.clear { DispatchQueue.main.async(execute: completion) }
            case let .keepDays(days):
                journal.clean(keepDays: Int(days))
                completion()
            default: completion()
            }
        })
    }

    static func learned(_ seal: Data, accountManager: AccountManager<TelegramAccountManagerTypes>) {
        PasscodeGuardStore(accountManager).update {
            $0.face.seal = seal
            $0.face.isOn = true
        }
    }

    static func forget(accountManager: AccountManager<TelegramAccountManagerTypes>) {
        PasscodeGuardStore(accountManager).update {
            $0.face.seal = nil
            $0.face.isOn = false
        }
    }

    static func turnOnIfLearned(accountManager: AccountManager<TelegramAccountManagerTypes>, otherwise learn: @escaping () -> Void) {
        PasscodeGuardStore(accountManager).update({ settings -> Bool in
            guard #available(macOS 14.0, *), !settings.face.isOn, let seal = settings.face.seal,
                  (try? FaceCheckAccess.vault(StrictTouchId.rootPath(accountManager)).open(seal: seal)) != nil else { return false }
            settings.face.isOn = true
            return true
        }, completion: { isOn in
            if !isOn { learn() }
        })
    }
}
