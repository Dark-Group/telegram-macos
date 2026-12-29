import Foundation
import LoomCore
import LoomTelegram
import LoomUI

enum ColdStartLockLoomBridge {
    static func make(model: ColdStartLockModel, attach: @escaping (AnyObject?) -> Void, start: @escaping () -> Void) -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.coldStartLock])
        let secret = LoomSecretField()
        secret.onSubmit = { [weak model] passcode in
            model?.submit(passcode)
        }
        libraries.implementSource("coldStartLock.state") { _, call, update in
            attach(call.origin)
            (call.origin as? LoomView)?.bindSecretField("coldStartLock.passcode", secret)
            model.onChange = { [weak model] in
                guard let model else { return }
                update(record(model))
            }
            model.onEvent = { event in
                if event == .cleared { secret.clear() }
                call.send(event.rawValue, [])
            }
            update(record(model))
            start()
            return {
                model.onChange = nil
                model.onEvent = nil
            }
        }
        libraries.implementAction("coldStartLock.submit") { _, _ in
            secret.submit()
        }
        libraries.implementAction("coldStartLock.retry") { _, _ in
            model.runRetry()
        }
        libraries.implementAction("coldStartLock.action") { args, _ in
            guard let index = args.first?.asInt else { return }
            model.runAction(at: index)
        }
        libraries.implementAction("coldStartLock.logOut") { _, _ in
            model.logoutImpl()
        }
        libraries.implementAction("coldStartLock.touchId") { _, _ in
            model.touchIdImpl()
        }
        libraries.implementAction("coldStartLock.stopFace") { _, _ in // ASSISTANT-HOOK
            model.stopFace()
        }
        libraries.implementAction("coldStartLock.retryFace") { _, _ in // ASSISTANT-HOOK
            model.retryFace()
        }
        return libraries
    }

    static func record(_ face: FacePrompt) -> Value { // ASSISTANT-HOOK
        return .record([
            "hint": .string(face.hint),
            "action": face.action.map(Value.string) ?? .null,
            "light": .bool(face.needsLight),
            "miss": face.miss.map(Value.string) ?? .null,
        ])
    }

    static func record(_ model: ColdStartLockModel) -> Value {
        return .record([
            "coldStart": .bool(model.coldStart),
            "logout": .bool(model.isLogoutVisible),
            "touchId": .bool(model.isTouchIdVisible),
            "verifying": .bool(model.isVerifying),
            "recovery": model.recovery.map { .string($0.rawValue) } ?? .null,
            "canRetry": .bool(model.retry != nil),
            "notice": model.notice.map { .string($0.rawValue) } ?? .null, // ASSISTANT-HOOK
            "wait": .int(model.waitSeconds), // ASSISTANT-HOOK
            "face": model.face.map(record) ?? .null, // ASSISTANT-HOOK
            "actions": .list(model.actions.map { .string($0.kind.rawValue) }),
        ])
    }
}
