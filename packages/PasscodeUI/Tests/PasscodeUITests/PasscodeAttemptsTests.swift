import Postbox
import XCTest
@testable import PasscodeUI

final class PasscodeAttemptsTests: XCTestCase {
    private func at(_ seconds: Int64, boot: String = "one") -> PasscodeClock {
        return PasscodeClock(boot: boot, seconds: seconds)
    }

    func testTheDelaysGrowAfterFiveErrors() {
        var attempts = PasscodeAttempts()
        var now: Int64 = 100
        for expected in [0, 0, 0, 0, 60, 300, 900, 3600, 3600] {
            attempts.recordFailure(at: at(now))
            XCTAssertEqual(attempts.remaining(at: at(now)), expected)
            now += Int64(expected)
            XCTAssertEqual(attempts.remaining(at: at(now)), 0)
        }
    }

    func testARebootStartsTheWaitAgain() {
        var attempts = PasscodeAttempts()
        for _ in 0..<5 { attempts.recordFailure(at: at(1_000)) }
        XCTAssertEqual(attempts.remaining(at: at(5, boot: "two")), 60)
        XCTAssertEqual(attempts.remaining(at: at(35, boot: "two")), 30)
        XCTAssertEqual(attempts.remaining(at: at(65, boot: "two")), 0)
    }

    func testAClockThatWentBackDoesNotShortenTheWait() {
        var attempts = PasscodeAttempts()
        for _ in 0..<5 { attempts.recordFailure(at: at(1_000)) }
        XCTAssertEqual(attempts.remaining(at: at(10)), 60)
    }

    func testTheSettingsSurviveStorage() throws {
        var settings = PasscodeGuardSettings()
        settings.touchId = .strict
        settings.fingerprints = Data([1, 2, 3])
        for _ in 0..<6 { settings.attempts.recordFailure(at: at(42)) }
        XCTAssertEqual(PreferencesEntry(settings)?.get(PasscodeGuardSettings.self), settings)
        XCTAssertEqual(PreferencesEntry(PasscodeGuardSettings())?.get(PasscodeGuardSettings.self), PasscodeGuardSettings())
    }

    func testTheSystemClockIsReadable() {
        let first = PasscodeClock.now()
        XCTAssertEqual(first.boot.count, 36)
        XCTAssertGreaterThan(first.seconds, 0)
        XCTAssertEqual(PasscodeClock.now().boot, first.boot)
    }

    func testReturnInTheEmptyFieldAsksForTheFingerAndIsNeverAWrongPasscode() {
        let model = ColdStartLockModel(clock: { 0 }, schedule: { _, _ in })
        let unlock = BiometricUnlock({ nil }, model: model, store: PasscodeGuardStore(nil))
        var checked: [String] = []
        var asked = 0
        var events: [ColdStartLockModel.Event] = []
        model.onValue = { checked.append($0) }
        model.touchIdImpl = { asked += 1 }
        model.onEvent = { events.append($0) }
        model.isTouchIdVisible = true
        for _ in 0..<6 { model.submit("") }
        XCTAssertEqual(asked, 6)
        XCTAssertEqual(events, [])
        model.isTouchIdVisible = false
        model.submit("")
        XCTAssertEqual(asked, 6)
        XCTAssertEqual(events, [.rejected])
        XCTAssertEqual(checked, [])
        XCTAssertEqual(model.waitSeconds, 0)
        withExtendedLifetime(unlock) {}
    }

    func testWrongPasscodesBlockTheLockScreenAndARightOneClearsTheCount() {
        var scheduled: [() -> Void] = []
        let model = ColdStartLockModel(clock: { 0 }, schedule: { _, action in scheduled.append(action) })
        let unlock = BiometricUnlock({ nil }, model: model, store: PasscodeGuardStore(nil))
        var checked: [String] = []
        var events: [ColdStartLockModel.Event] = []
        model.onValue = { checked.append($0) }
        model.onEvent = { events.append($0) }
        for index in 0..<5 {
            model.submit("wrong\(index)")
            model.rejectPasscode()
        }
        XCTAssertEqual(checked.count, 5)
        XCTAssertGreaterThan(model.waitSeconds, 55)
        events = []
        model.submit("right")
        XCTAssertEqual(checked.count, 5)
        XCTAssertEqual(events, [.rejected])
        let shown = model.waitSeconds
        scheduled.removeLast()()
        XCTAssertEqual(model.waitSeconds, shown - 1)
        model.onAccepted()
        model.submit("right")
        XCTAssertEqual(checked.last, "right")
        XCTAssertEqual(model.waitSeconds, 0)
        withExtendedLifetime(unlock) {}
    }

    func testWrongPasscodesInACheckCountTogetherWithTheLock() {
        let store = PasscodeGuardStore(nil)
        func makeLock() -> (ColdStartLockModel, BiometricUnlock) {
            let model = ColdStartLockModel(clock: { 0 }, schedule: { _, _ in })
            let unlock = BiometricUnlock({ nil }, model: model, store: store)
            model.onValue = { [unowned model] in $0 == "right" ? model.unlock() : model.rejectPasscode() }
            return (model, unlock)
        }
        let (lock, lockUnlock) = makeLock(), (check, checkUnlock) = makeLock()
        for index in 0 ..< 5 { (index < 3 ? lock : check).submit("wrong") }
        withExtendedLifetime((lockUnlock, checkUnlock)) {
            XCTAssertEqual(check.waitSeconds, 60)
            lock.submit("right")
            XCTAssertEqual(lock.waitSeconds, 60)
        }
    }
}
