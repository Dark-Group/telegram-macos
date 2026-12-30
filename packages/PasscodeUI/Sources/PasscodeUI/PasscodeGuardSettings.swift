import Darwin
import FaceCheck
import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore

struct PasscodeClock: Equatable {
    let boot: String
    let seconds: Int64

    static func now() -> PasscodeClock {
        var size = 0
        sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0)
        var bytes = [UInt8](repeating: 0, count: size)
        sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0)
        return PasscodeClock(boot: String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self), seconds: Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1_000_000_000))
    }
}

struct PasscodeAttempts: Equatable {
    var failures: Int32 = 0
    var boot = ""
    var failedAt: Int64 = 0

    static func delay(afterFailures failures: Int32) -> Int64 {
        switch failures {
        case ..<5: return 0
        case 5: return 60
        case 6: return 5 * 60
        case 7: return 15 * 60
        default: return 60 * 60
        }
    }

    mutating func recordFailure(at now: PasscodeClock) {
        failures = min(failures, 1_000) + 1
        boot = now.boot
        failedAt = now.seconds
    }

    mutating func remaining(at now: PasscodeClock) -> Int {
        let delay = Self.delay(afterFailures: failures)
        guard delay > 0 else { return 0 }
        if boot != now.boot || failedAt > now.seconds {
            boot = now.boot
            failedAt = now.seconds
        }
        return Int(max(0, failedAt + delay - now.seconds))
    }
}

enum TouchIdMode: Int32 {
    case off
    case strict
    case macPassword
}

struct PasscodeGuardSettings: Codable, Equatable {
    var touchId = TouchIdMode.off
    var fingerprints: Data?
    var attempts = PasscodeAttempts()
    var face = FaceGuard()

    init() {
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        touchId = TouchIdMode(rawValue: try container.decode(Int32.self, forKey: "m")) ?? .off
        fingerprints = try container.decodeIfPresent(Data.self, forKey: "p")
        attempts.failures = max(0, try container.decode(Int32.self, forKey: "f"))
        attempts.boot = try container.decode(String.self, forKey: "b")
        attempts.failedAt = try container.decode(Int64.self, forKey: "s")
        face.isOn = try container.decodeIfPresent(Int32.self, forKey: "fo") == 1
        face.seal = try container.decodeIfPresent(Data.self, forKey: "fs")
        face.asksToTurn = try container.decodeIfPresent(Int32.self, forKey: "ft") == 1
        let blursOnLeave = try container.decodeIfPresent(Int32.self, forKey: "fb") != 0
        let away = try container.decodeIfPresent(Int32.self, forKey: "fw")
        face.away = away.map { PresencePolicy.Away(rawValue: $0) ?? .blur } ?? (blursOnLeave ? .look : .off)
        face.checksPresence = try container.decodeIfPresent(Int32.self, forKey: "fp") != 0
        face.interval = try container.decodeIfPresent(Int32.self, forKey: "fi") ?? face.interval
        face.lockAfter = try container.decodeIfPresent(Int32.self, forKey: "fl") ?? face.lockAfter
        face.keepDays = try container.decodeIfPresent(Int32.self, forKey: "fk") ?? face.keepDays
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(touchId.rawValue, forKey: "m")
        try container.encodeIfPresent(fingerprints, forKey: "p")
        try container.encode(attempts.failures, forKey: "f")
        try container.encode(attempts.boot, forKey: "b")
        try container.encode(attempts.failedAt, forKey: "s")
        try container.encode(Int32(face.isOn ? 1 : 0), forKey: "fo")
        try container.encodeIfPresent(face.seal, forKey: "fs")
        try container.encode(Int32(face.asksToTurn ? 1 : 0), forKey: "ft")
        try container.encode(Int32(face.away == .off ? 0 : 1), forKey: "fb")
        try container.encode(face.away.rawValue, forKey: "fw")
        try container.encode(Int32(face.checksPresence ? 1 : 0), forKey: "fp")
        try container.encode(face.interval, forKey: "fi")
        try container.encode(face.lockAfter, forKey: "fl")
        try container.encode(face.keepDays, forKey: "fk")
    }

    static let key = applicationSpecificPreferencesKey(1001)

    static func view(_ accountManager: AccountManager<TelegramAccountManagerTypes>) -> Signal<PasscodeGuardSettings, NoError> {
        return accountManager.sharedData(keys: [key]) |> map { $0.entries[key]?.get(PasscodeGuardSettings.self) ?? PasscodeGuardSettings() }
    }
}

final class PasscodeGuardStore {
    private let accountManager: AccountManager<TelegramAccountManagerTypes>?
    private var unsaved: PasscodeGuardSettings

    init(_ accountManager: AccountManager<TelegramAccountManagerTypes>?, unsaved: PasscodeGuardSettings = PasscodeGuardSettings()) {
        self.accountManager = accountManager
        self.unsaved = unsaved
    }

    func update<Result>(_ change: @escaping (inout PasscodeGuardSettings) -> Result, completion: @escaping (Result) -> Void = { _ in }) {
        guard let accountManager else {
            completion(change(&unsaved))
            return
        }
        _ = (accountManager.transaction { transaction -> Result in
            let current = transaction.getSharedData(PasscodeGuardSettings.key)?.get(PasscodeGuardSettings.self) ?? PasscodeGuardSettings()
            var updated = current
            let result = change(&updated)
            if updated != current {
                transaction.updateSharedData(PasscodeGuardSettings.key, { _ in PreferencesEntry(updated) })
            }
            return result
        } |> take(1) |> deliverOnMainQueue).start(next: completion)
    }
}
