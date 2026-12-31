import LoomCore
@testable import LoomTelegramAPI
import XCTest

final class LockedChatReadsTests: XCTestCase {
    private let locked = "peer:0:10", open = "peer:0:11", secret = "meet me at nine", other = "see you soon"

    private func message(_ peer: String, _ text: String) -> Value {
        return ["id": .string("message:\(peer.dropFirst(5)):0:5"), "peerId": .string(peer), "text": .string(text), "author": ["id": .string(peer), "title": "Someone"]]
    }

    private func arguments(_ source: TelegramReadSource, _ peer: String) -> [TelegramReadArguments] {
        let values = source.parameters.prefix { !$0.omittable || $0.kind == .peerId }.map { parameter -> Value in
            switch parameter.kind {
            case .peerId: return .string(peer)
            case .peerIds: return .list([.string(peer)])
            case .messageId: return .string("message:\(peer.dropFirst(5)):0:5")
            case .messageIds, .nonemptyMessageIds: return .list([.string("message:\(peer.dropFirst(5)):0:5")])
            case .int64: return "1"
            case .int32, .integer, .count: return 20
            case .string: return "nine"
            case let kind: return kind.choices.first.map(Value.string) ?? .null
            }
        }
        return [values, []].compactMap { TelegramReadArguments(source.parameters, $0) }
    }

    func testNoReadGivesTheTextOfALockedChat() throws {
        let policy = TelegramReadVisibility(hiddenPeerIds: [locked], isPrivate: false)
        var asked = 0, answered = 0
        for source in TelegramReadSource.allCases {
            for peer in [locked, open] {
                for arguments in arguments(source, peer) {
                    asked += 1
                    _ = policy.start(source, arguments: arguments, emit: { value in
                        XCTAssertFalse("\(value)".contains(self.secret), source.rawValue)
                        if "\(value)".contains(self.other) { answered += 1 }
                    }, complete: {}) { arguments, emit, _ in
                        XCTAssertFalse("\(arguments.rawValues)".contains(self.locked), source.rawValue)
                        emit(["items": .list([self.message(self.locked, self.secret), self.message(self.open, self.other)])])
                        return {}
                    }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(asked, TelegramReadSource.allCases.count)
        XCTAssertGreaterThan(answered, TelegramReadSource.allCases.count / 2)
    }

    func testNoEventGivesTheTextOfALockedChat() {
        let policy = TelegramReadVisibility(hiddenPeerIds: [locked], isPrivate: false)
        for kind in TelegramEventKind.allCases {
            let lockedEvent = policy.filterEventPayload(["peerId": .string(locked), "message": message(locked, secret)], kind: kind)
            XCTAssertNil(lockedEvent, "\(kind)")
            let reply = policy.filterEventPayload(["peerId": .string(open), "message": message(open, other), "quoted": message(locked, secret)], kind: kind)
            XCTAssertFalse("\(reply ?? .null)".contains(secret), "\(kind)")
            XCTAssertTrue("\(reply ?? .null)".contains(other), "\(kind)")
        }
    }
}
