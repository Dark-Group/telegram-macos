import InputDataUI
import LoomCore
import LoomTelegram
import Postbox
import SwiftSignalKit
import TelegramContext

public struct ProtectedChatsState: Equatable {
    public struct Chat: Equatable {
        public var id: PeerId
        public var name: String

        public init(id: PeerId, name: String) {
            self.id = id
            self.name = name
        }
    }

    public var isOn: Bool
    public var minutes: Int
    public var times: [Int]
    public var count: Int
    public var hasPasscode: Bool
    public var chats: [Chat]?

    public init(isOn: Bool, minutes: Int, times: [Int], count: Int, hasPasscode: Bool, chats: [Chat]?) {
        self.isOn = isOn
        self.minutes = minutes
        self.times = times
        self.count = count
        self.hasPasscode = hasPasscode
        self.chats = chats
    }

    var record: Value {
        return .record([
            "ready": .bool(true),
            "isOn": .bool(isOn),
            "minutes": .int(minutes),
            "times": .list(times.map { .int($0) }),
            "count": .int(count),
            "hasPasscode": .bool(hasPasscode),
            "chats": chats.map { .list($0.map { .record(["id": .string("\($0.id.toInt64())"), "name": .string($0.name)]) }) } ?? .null,
        ])
    }
}

public enum ProtectedChatsChange: Equatable {
    case turnOn
    case turnOff
    case minutes(Int)
    case show
    case lock
    case takeOut(PeerId)

    init?(_ name: String, _ value: Value?) {
        switch name {
        case "on": self = .turnOn
        case "off": self = .turnOff
        case "show": self = .show
        case "lock": self = .lock
        case "minutes":
            guard let minutes = value?.asInt else { return nil }
            self = .minutes(minutes)
        case "takeOut":
            guard let chat = value.flatMap({ Int64($0.text) }) else { return nil }
            self = .takeOut(PeerId(chat))
        default: return nil
        }
    }
}

public struct ProtectedChatsHooks {
    public static var shared: ProtectedChatsHooks?

    let state: (any AccountContextProtocol) -> Signal<ProtectedChatsState, NoError>
    let change: (any AccountContextProtocol, ProtectedChatsChange) -> Void

    public init(state: @escaping (any AccountContextProtocol) -> Signal<ProtectedChatsState, NoError>, change: @escaping (any AccountContextProtocol, ProtectedChatsChange) -> Void) {
        self.state = state
        self.change = change
    }
}

enum ProtectedChatsScreen {
    static let id = "assistant.protected"

    static func register() {
        LoomScreenRegistry.register(id, bundle: .module) { context, _ in
            guard let hooks = ProtectedChatsHooks.shared else { return nil }
            let libraries = LoomLibraries([LoomTelegramLibraries.protectedChats])
            libraries.implementSource("protectedChats.state") { [weak context] _, _, update in
                guard let context else { return {} }
                let disposable = (hooks.state(context) |> deliverOnMainQueue).start(next: { update($0.record) })
                return { disposable.dispose() }
            }
            libraries.implementAction("protectedChats.change") { [weak context] args, _ in
                guard let context, let change = ProtectedChatsChange(args.first?.text ?? "", args.count > 1 ? args[1] : nil) else { return }
                hooks.change(context, change)
            }
            return libraries
        }
    }
}
