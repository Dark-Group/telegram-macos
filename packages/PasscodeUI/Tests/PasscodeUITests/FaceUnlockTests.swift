import FaceCheck
import Postbox
import SwiftSignalKit
import TelegramCore
import XCTest
@testable import PasscodeUI

final class FaceUnlockTests: XCTestCase {
    private final class Fixture {
        let model: ColdStartLockModel
        private(set) var unlock: BiometricUnlock!
        var now: TimeInterval = 100
        var isLidClosed = false
        var sightings = [FaceSighting]()
        var looks = 0
        var opened = [String]()
        var rejected = 0
        var noted = [FaceEvent.Outcome]()
        var asked = 0
        private var pending: ((FaceSighting) -> Void)?

        init(touchId: TouchIdMode = .strict, isOn: Bool = true) {
            model = ColdStartLockModel(clock: { 0 }, schedule: { _, action in action() })
            var settings = PasscodeGuardSettings()
            settings.touchId = touchId
            settings.face.isOn = isOn
            var tools = UnlockTools()
            tools.now = { [unowned self] in self.now }
            tools.isLidClosed = { [unowned self] in self.isLidClosed }
            tools.isRight = { $1($0 == "right") }
            tools.look = { [unowned self] _, _, _, completion in
                self.looks += 1
                if self.sightings.isEmpty {
                    self.pending = completion
                } else {
                    completion(self.sightings.removeFirst())
                }
            }
            tools.note = { [unowned self] event, _ in self.noted.append(event.outcome) }
            unlock = BiometricUnlock({ nil }, model: model, store: PasscodeGuardStore(nil, unsaved: settings), tools: tools)
            model.isTouchIdVisible = touchId == .strict
            model.touchIdImpl = { [unowned self] in self.asked += 1 }
            model.onValue = { [unowned self] value in
                if value == "right" {
                    self.opened.append(value)
                    self.model.unlock()
                } else {
                    self.rejected += 1
                    self.model.rejectPasscode()
                }
            }
        }

        func finish(_ sighting: FaceSighting) {
            let completion = pending
            pending = nil
            completion?(sighting)
        }
    }

    func testWithoutTheFaceCheckThePasscodeOpensAsBefore() {
        let fixture = Fixture(isOn: false)
        fixture.model.submit("right")
        XCTAssertEqual(fixture.opened, ["right"])
        XCTAssertEqual(fixture.looks, 0)
        XCTAssertEqual(fixture.noted, [])
    }

    func testAKeyOpensOnlyAfterTheFace() {
        for byFinger in [true, false] {
            let fixture = Fixture()
            if byFinger { fixture.unlock.fingerRead("right") } else { fixture.model.submit("right") }
            XCTAssertEqual(fixture.opened, [])
            XCTAssertNotNil(fixture.model.face)
            XCTAssertFalse(fixture.unlock.isCleared)
            fixture.model.submit("right")
            XCTAssertEqual(fixture.looks, 1)
            fixture.finish(.user)
            XCTAssertEqual(fixture.opened, ["right"])
            XCTAssertNil(fixture.model.face)
            XCTAssertEqual(fixture.noted, [])
        }
    }

    func testAWrongPasscodeNeverStartsTheCamera() {
        let fixture = Fixture()
        fixture.model.submit("wrong")
        XCTAssertEqual(fixture.looks, 0)
        XCTAssertEqual(fixture.rejected, 1)
        XCTAssertEqual(fixture.opened, [])
    }

    func testThreeWrongFacesNeedBothKeys() {
        let fixture = Fixture()
        fixture.sightings = [.stranger, .fake, .unclear]
        fixture.model.submit("right")
        XCTAssertEqual(fixture.looks, 3)
        XCTAssertEqual(fixture.opened, [])
        XCTAssertEqual(fixture.model.notice, .faceNeedsFinger)
        fixture.model.submit("right")
        XCTAssertEqual(fixture.opened, [])
        XCTAssertEqual(fixture.looks, 3)
        fixture.unlock.fingerRead("right")
        XCTAssertEqual(fixture.opened, ["right"])
        XCTAssertEqual(fixture.noted, [.withoutFace])
    }

    func testACoveredCameraNeedsBothKeysInEitherOrder() {
        let fixture = Fixture()
        fixture.sightings = [.blind]
        fixture.unlock.fingerRead("right")
        XCTAssertEqual(fixture.model.notice, .faceNeedsPasscode)
        XCTAssertEqual(fixture.opened, [])
        fixture.model.submit("wrong")
        XCTAssertEqual(fixture.opened, [])
        fixture.model.submit("right")
        XCTAssertEqual(fixture.opened, [])
        XCTAssertEqual(fixture.model.notice, .faceNeedsFinger)
        fixture.unlock.fingerRead("right")
        XCTAssertEqual(fixture.opened, ["right"])
    }

    func testAKeyGivenLongAgoDoesNotCount() {
        let fixture = Fixture()
        fixture.sightings = [.blind]
        fixture.unlock.fingerRead("right")
        fixture.now += 61
        fixture.model.submit("right")
        XCTAssertEqual(fixture.opened, [])
        XCTAssertEqual(fixture.model.notice, .faceNeedsFinger)
    }

    func testWithoutTouchIdACoveredCameraLeavesThePasscode() {
        let fixture = Fixture(touchId: .off)
        fixture.sightings = [.blind]
        fixture.model.submit("right")
        XCTAssertEqual(fixture.opened, ["right"])
        XCTAssertEqual(fixture.noted, [.withoutFace])
    }

    func testAClosedLidNeedsOneKey() {
        let fixture = Fixture()
        fixture.isLidClosed = true
        fixture.unlock.fingerRead("right")
        XCTAssertEqual(fixture.opened, ["right"])
        XCTAssertEqual(fixture.looks, 0)
        XCTAssertEqual(fixture.noted, [.withoutFace])
    }

    func testStoppingTheFaceForgetsTheKey() {
        let fixture = Fixture()
        fixture.unlock.fingerRead("right")
        fixture.model.stopFace()
        XCTAssertNil(fixture.model.face)
        fixture.finish(.user)
        XCTAssertEqual(fixture.opened, [])
        fixture.model.retryFace()
        XCTAssertEqual(fixture.looks, 1)
    }

    func testTheFaceCanBeTriedAgainAfterItWasGivenUp() {
        let fixture = Fixture()
        fixture.sightings = [.blind, .user]
        fixture.model.submit("right")
        XCTAssertEqual(fixture.opened, [])
        fixture.model.retryFace()
        XCTAssertEqual(fixture.looks, 2)
        XCTAssertEqual(fixture.opened, ["right"])
        XCTAssertEqual(fixture.noted, [])
    }

    func testTheMacPasswordIsRefusedWhileTheFaceCheckIsOn() {
        let fixture = Fixture(touchId: .macPassword)
        var isAllowed = false
        fixture.unlock.request(allowingMacPassword: { isAllowed = true })
        XCTAssertFalse(isAllowed)
        Fixture(touchId: .macPassword, isOn: false).unlock.request(allowingMacPassword: { isAllowed = true })
        XCTAssertTrue(isAllowed)
    }

    func testARightPasscodeThatWasCheckedLaterStillNeedsTheFace() {
        let fixture = Fixture()
        fixture.model.submit("wrong")
        XCTAssertFalse(fixture.unlock.isCleared)
        var isOpen = false
        fixture.unlock.clear("right") { isOpen = true }
        XCTAssertFalse(isOpen)
        fixture.finish(.user)
        XCTAssertTrue(isOpen)
        XCTAssertTrue(fixture.unlock.isCleared)
    }

    func testNothingOpensBeforeTheSettingsCanBeRead() {
        let model = ColdStartLockModel()
        let unlock = BiometricUnlock({ nil }, model: model)
        var submitted = 0
        model.onValue = { _ in submitted += 1 }
        model.submit("right")
        XCTAssertEqual(submitted, 1)
        XCTAssertFalse(unlock.isCleared)
    }

    func testTheLaunchLockChecksThePasscodeOnlyAfterTheKeysAreCleared() {
        let logger = Logger(rootPath: "", basePath: "")
        logger.logToFile = false
        logger.logToConsole = false
        Logger.setSharedLogger(logger)
        var checked = 0
        let retried = expectation(description: "retried")
        let lock = ColdStartLock(accountManager: { nil }, status: .wrongPasscode, passcode: .set, checkNextValue: { _ in
            checked += 1
            return .ok
        }, retry: {
            retried.fulfill()
            return .wrongPasscode
        }, passcodeState: { .set }, quit: {}, logoutImpl: { .single(false) })
        lock.start()
        lock.lockModel.submit("right")
        wait(for: [retried], timeout: 5)
        XCTAssertEqual(checked, 0)
        lock.disappear()
    }

    func testTheFaceSettingsSurviveStorage() {
        var settings = PasscodeGuardSettings()
        XCTAssertEqual(PreferencesEntry(settings)?.get(PasscodeGuardSettings.self)?.face, FaceGuard())
        settings.face = FaceGuard(isOn: true, seal: Data([7, 8]), blursOnLeave: false, checksPresence: false, interval: 300, lockAfter: 3600, keepDays: 30)
        XCTAssertEqual(PreferencesEntry(settings)?.get(PasscodeGuardSettings.self), settings)
    }

    func testOnlyWeakerChangesNeedAKey() {
        let face = FaceGuard(isOn: true)
        let weaker: [FaceChange] = [.off, .touchIdOff, .clearHistory, .blursOnLeave(false), .checksPresence(false), .interval(120), .lockAfter(3600), .keepDays(1)]
        let stronger: [FaceChange] = [.blursOnLeave(true), .checksPresence(true), .interval(30), .interval(60), .lockAfter(300), .keepDays(30)]
        XCTAssertTrue(weaker.allSatisfy { $0.weakens(face) })
        XCTAssertFalse(stronger.contains { $0.weakens(face) })
        XCTAssertFalse(FaceChange.touchIdOff.weakens(FaceGuard()))
        XCTAssertNil(FaceChange("interval", value: 86_400))
        XCTAssertNil(FaceChange("keepDays", value: nil))
        XCTAssertEqual(FaceChange("blur", value: 0), .blursOnLeave(false))
        var changed = face
        FaceChange.keepDays(30).apply(to: &changed)
        XCTAssertEqual(changed.keepDays, 30)
    }
}
