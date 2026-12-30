import FaceCheck
import Foundation

struct FaceGuard: Equatable {
    static let intervals: [Int32] = [30, 60, 120, 300]
    static let lockTimes: [Int32] = [300, 900, 3600]
    static let keepChoices: [Int32] = [1, 3, 7, 14, 30]

    var isOn = false
    var seal: Data?
    var asksToTurn = false
    var away = PresencePolicy.Away.look
    var checksPresence = true
    var interval: Int32 = 60
    var lockAfter: Int32 = 900
    var keepDays: Int32 = 7
}

enum FaceChange: Equatable {
    case off
    case touchIdOff
    case clearHistory
    case asksToTurn(Bool)
    case away(PresencePolicy.Away)
    case checksPresence(Bool)
    case interval(Int32)
    case lockAfter(Int32)
    case keepDays(Int32)

    init?(_ name: String, value: Int?) {
        let number = value.flatMap { Int32(exactly: $0) }
        switch name {
        case "off": self = .off
        case "touchIdOff": self = .touchIdOff
        case "clearHistory": self = .clearHistory
        case "turn": self = .asksToTurn(value == 1)
        case "away":
            guard let away = number.flatMap(PresencePolicy.Away.init) else { return nil }
            self = .away(away)
        case "presence": self = .checksPresence(value == 1)
        case "interval":
            guard let number, FaceGuard.intervals.contains(number) else { return nil }
            self = .interval(number)
        case "lockAfter":
            guard let number, FaceGuard.lockTimes.contains(number) else { return nil }
            self = .lockAfter(number)
        case "keepDays":
            guard let number, FaceGuard.keepChoices.contains(number) else { return nil }
            self = .keepDays(number)
        default: return nil
        }
    }

    func weakens(_ face: FaceGuard) -> Bool {
        switch self {
        case .off, .touchIdOff: return face.isOn
        case .clearHistory: return true
        case let .asksToTurn(isOn): return !isOn && face.asksToTurn
        case let .away(away): return away.isWeaker(than: face.away)
        case let .checksPresence(isOn): return !isOn && face.checksPresence
        case let .interval(seconds): return seconds > face.interval
        case let .lockAfter(seconds): return seconds > face.lockAfter
        case let .keepDays(days): return days < face.keepDays
        }
    }

    func apply(to face: inout FaceGuard) {
        switch self {
        case .off: face.isOn = false
        case .touchIdOff, .clearHistory: break
        case let .asksToTurn(isOn): face.asksToTurn = isOn
        case let .away(away): face.away = away
        case let .checksPresence(isOn): face.checksPresence = isOn
        case let .interval(seconds): face.interval = seconds
        case let .lockAfter(seconds): face.lockAfter = seconds
        case let .keepDays(days): face.keepDays = days
        }
    }
}
