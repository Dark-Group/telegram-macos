@testable import FaceCheck
import LocalAuthentication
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
        var kinds = [String]()
        var isCameraOn = false
        var prompts: ((FacePrompt) -> Void)?
        private var pending: ((FaceSighting) -> Void)?
        private var finger: ((Result<String, StrictTouchId.Failure>) -> Void)?

        init(touchId: TouchIdMode = .strict, isOn: Bool = true, asksToTurn: Bool = false) {
            model = ColdStartLockModel(clock: { 0 }, schedule: { _, action in action() })
            var settings = PasscodeGuardSettings()
            settings.touchId = touchId
            settings.face.isOn = isOn
            settings.face.asksToTurn = asksToTurn
            var tools = UnlockTools()
            tools.now = { [unowned self] in self.now }
            tools.isLidClosed = { [unowned self] in self.isLidClosed }
            tools.isRight = { $1($0 == "right") }
            tools.hasFinger = { true }
            tools.readFinger = { [unowned self] _, completion in self.finger = completion }
            tools.keepHeldLook = { [unowned self] in self.kinds.append("kept") }
            tools.stopLooking = { [weak self] in
                self?.isCameraOn = false
                self?.pending = nil
            }
            tools.look = { [unowned self] _, _, isHeld, prompt, completion in
                self.looks += 1
                self.kinds.append(isHeld ? "early" : "look")
                self.prompts = prompt
                if self.sightings.isEmpty {
                    self.isCameraOn = true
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
            isCameraOn = false
            completion?(sighting)
        }

        func touch(_ result: Result<String, StrictTouchId.Failure>) {
            let completion = finger
            finger = nil
            completion?(result)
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
        fixture.sightings = [.stranger, .fake, .stranger]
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

    func testAFaceThatWasNotSeenAsksForTheOtherKeyAtOnce() {
        for sighting in [FaceSighting.nobody, .unclear, .dark] {
            let fixture = Fixture()
            fixture.sightings = [sighting]
            fixture.unlock.fingerRead("right")
            XCTAssertEqual(fixture.looks, 1)
            XCTAssertEqual(fixture.opened, [])
            XCTAssertNil(fixture.model.face)
            XCTAssertEqual(fixture.model.notice, .faceNeedsPasscode)
            fixture.sightings = [.fake, .stranger, .user]
            fixture.model.retryFace()
            XCTAssertEqual(fixture.opened, ["right"])
        }
    }

    func testWithTheTurnEveryFailureIsAMissAsBefore() {
        let fixture = Fixture(asksToTurn: true)
        fixture.sightings = [.unclear, .nobody, .dark]
        fixture.unlock.fingerRead("right")
        XCTAssertEqual(fixture.looks, 3)
        XCTAssertEqual(fixture.model.notice, .faceNeedsPasscode)
        XCTAssertEqual(fixture.opened, [])
    }

    func testTheCameraStartsTogetherWithTheFingerAndTellsNothing() {
        let fixture = Fixture()
        fixture.unlock.request()
        XCTAssertEqual(fixture.kinds, ["early"])
        XCTAssertTrue(fixture.isCameraOn)
        fixture.prompts?(FacePrompt(hint: "closer"))
        XCTAssertNil(fixture.model.face)
        fixture.finish(.user)
        XCTAssertNil(fixture.model.face)
        XCTAssertNil(fixture.model.notice)
        XCTAssertEqual(fixture.opened, [])
        XCTAssertFalse(fixture.unlock.isCleared)
        fixture.touch(.success("right"))
        XCTAssertEqual(fixture.opened, ["right"])
        XCTAssertEqual(fixture.kinds, ["early", "kept"])
        XCTAssertEqual(fixture.noted, [])
    }

    func testTheFingerCanBeFasterThanTheFace() {
        let fixture = Fixture()
        fixture.unlock.request()
        fixture.prompts?(FacePrompt(hint: "closer"))
        fixture.touch(.success("right"))
        XCTAssertEqual(fixture.model.face?.hint, "closer")
        XCTAssertEqual(fixture.opened, [])
        fixture.finish(.user)
        XCTAssertEqual(fixture.opened, ["right"])
        XCTAssertEqual(fixture.looks, 1)
    }

    func testWithoutTheFingerTheEarlyLookIsForgotten() {
        for failure in [StrictTouchId.Failure.cancelled, .unavailable, .unreadable] {
            for sighting in [nil, FaceSighting.user, .fake] {
                let fixture = Fixture()
                fixture.unlock.request()
                sighting.map(fixture.finish)
                fixture.touch(.failure(failure))
                XCTAssertFalse(fixture.isCameraOn)
                XCTAssertNil(fixture.model.face)
                XCTAssertEqual(fixture.opened, [])
                fixture.model.submit("right")
                XCTAssertEqual(fixture.looks, 2)
                XCTAssertEqual(fixture.opened, [])
                fixture.finish(.user)
                XCTAssertEqual(fixture.opened, ["right"])
            }
        }
    }

    func testAFakeBeforeTheFingerIsAMissOnlyAfterTheFinger() {
        let fixture = Fixture()
        for _ in 0 ..< 5 {
            fixture.unlock.request()
            fixture.finish(.fake)
            fixture.touch(.failure(.cancelled))
        }
        fixture.unlock.request()
        fixture.finish(.fake)
        fixture.touch(.success("right"))
        XCTAssertEqual(fixture.opened, [])
        XCTAssertEqual(fixture.model.face?.miss, "fake")
        fixture.finish(.fake)
        XCTAssertNotNil(fixture.model.face)
        fixture.finish(.stranger)
        XCTAssertNil(fixture.model.face)
        XCTAssertEqual(fixture.model.notice, .faceNeedsPasscode)
        XCTAssertEqual(fixture.opened, [])
    }

    func testAnOldOrUnclearEarlyLookIsDoneAgain() {
        for (sighting, wait) in [(FaceSighting.user, 11.0), (.nobody, 1), (.unclear, 1), (.blind, 1)] {
            let fixture = Fixture()
            fixture.unlock.request()
            fixture.finish(sighting)
            fixture.now += wait
            fixture.touch(.success("right"))
            XCTAssertEqual(fixture.kinds, ["early", "look"])
            XCTAssertEqual(fixture.opened, [])
            XCTAssertNotNil(fixture.model.face)
            fixture.finish(.user)
            XCTAssertEqual(fixture.opened, ["right"])
        }
        let fixture = Fixture()
        fixture.unlock.request()
        fixture.touch(.success("right"))
        fixture.finish(.nobody)
        XCTAssertEqual(fixture.kinds, ["early", "kept", "look"])
        fixture.finish(.user)
        XCTAssertEqual(fixture.opened, ["right"])
    }

    func testTheCameraStaysOffWhenTheFaceIsNotNeeded() {
        let closed = Fixture()
        closed.isLidClosed = true
        let blocked = Fixture()
        blocked.sightings = [.blind]
        blocked.model.submit("right")
        for fixture in [closed, blocked, Fixture(isOn: false), Fixture(asksToTurn: true)] {
            let before = fixture.looks
            fixture.unlock.request()
            XCTAssertEqual(fixture.looks, before)
            XCTAssertFalse(fixture.isCameraOn)
        }
        let automatic = Fixture()
        automatic.unlock.request(automatic: true)
        XCTAssertEqual(automatic.looks, 0)
    }

    func testClosingTheLidOrTheLockDropsTheEarlyLook() {
        let fixture = Fixture()
        fixture.unlock.request()
        fixture.isLidClosed = true
        fixture.touch(.success("right"))
        XCTAssertFalse(fixture.isCameraOn)
        XCTAssertEqual(fixture.opened, ["right"])
        let closed = Fixture()
        closed.unlock.request()
        closed.unlock.cancel()
        XCTAssertFalse(closed.isCameraOn)
        closed.touch(.success("right"))
        XCTAssertEqual(closed.opened, [])
    }

    func testAPasscodeTypedWhileTheFingerIsAskedUsesTheSameLook() {
        let fixture = Fixture()
        fixture.unlock.request()
        fixture.model.submit("wrong")
        XCTAssertNil(fixture.model.face)
        XCTAssertEqual(fixture.opened, [])
        fixture.model.submit("right")
        XCTAssertEqual(fixture.looks, 1)
        fixture.finish(.user)
        XCTAssertEqual(fixture.opened, ["right"])
        fixture.touch(.success("right"))
        XCTAssertEqual(fixture.opened, ["right"])
    }

    func testCheckingTheFaceAgainClosesTheQuestionForTheFinger() {
        for asksToTurn in [false, true] {
            let fixture = Fixture(asksToTurn: asksToTurn)
            fixture.sightings = [.blind]
            fixture.model.submit("right")
            XCTAssertEqual(fixture.model.notice, .faceNeedsFinger)
            fixture.unlock.request()
            fixture.model.retryFace()
            XCTAssertNotNil(fixture.model.face)
            fixture.touch(.failure(.cancelled))
            XCTAssertTrue(fixture.isCameraOn)
            fixture.finish(.user)
            XCTAssertEqual(fixture.opened, ["right"])
        }
    }

    func testAPasscodeTypedWhileTheFaceIsGivenUpKeepsTheQuestionForTheFinger() {
        let fixture = Fixture()
        fixture.sightings = [.blind]
        fixture.model.submit("right")
        fixture.unlock.request()
        fixture.model.submit("right")
        XCTAssertEqual(fixture.opened, [])
        fixture.touch(.success("right"))
        XCTAssertEqual(fixture.opened, ["right"])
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

    func testAHeldLookIsSavedOnlyWithTheFingerOrWhenItIsSuspicious() throws {
        guard #available(macOS 14.0, *) else { return }
        for (verdict, likeness, isKept, expected) in [("accepted", 0.8, false, 0), ("nobody", 0, false, 0), ("lookedFake", 0.7, false, 1), ("stranger", 0.1, false, 1), ("accepted", 0.8, true, 1), ("nobody", 0, true, 1)] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let journal = FaceCheckAccess.journal(folder.path)
            func events() -> [FaceEvent] {
                let done = expectation(description: "events")
                var result = [FaceEvent]()
                journal.events {
                    result = $0
                    done.fulfill()
                }
                wait(for: [done], timeout: 5)
                return result
            }
            let watch = FaceWatch(rootPath: folder.path)
            var seen = [FaceSighting]()
            watch.expect(.lock, FaceGuard(isOn: true), isHeld: true, completion: { seen.append($0) })
            watch.finished(.init(kind: "unlock", verdict: verdict, seconds: 1, firstFrame: 0.4, likeness: likeness, live: 0.9, action: nil, samples: [], run: watch.run), Data([1]))
            XCTAssertEqual(seen.count, 1)
            XCTAssertEqual(events().count, 0, verdict)
            if isKept { watch.keepHeldLook() } else { watch.stop() }
            watch.stop()
            XCTAssertEqual(events().count, expected, verdict)
            XCTAssertTrue(events().allSatisfy { $0.hasPicture && $0.reason == verdict && $0.seconds == 0 })
        }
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
        settings.face = FaceGuard(isOn: true, seal: Data([7, 8]), asksToTurn: true, away: .blur, checksPresence: false, interval: 300, lockAfter: 3600, keepDays: 30)
        XCTAssertEqual(PreferencesEntry(settings)?.get(PasscodeGuardSettings.self), settings)
    }

    func testSettingsFromBeforeTheSwitchStayReadable() throws {
        struct Old: Codable {
            let m = Int32(1), f = Int32(0), b = "", s = Int64(0), fo = Int32(1), fs = Data([7]), fb = Int32(1), fp = Int32(1), fi = Int32(60), fl = Int32(900), fk = Int32(7)

            private enum CodingKeys: String, CodingKey { case m, f, b, s, fo, fs, fb, fp, fi, fl, fk }
        }
        let face = try XCTUnwrap(PreferencesEntry(Old())?.get(PasscodeGuardSettings.self)).face
        XCTAssertEqual(face, FaceGuard(isOn: true, seal: Data([7])))
        XCTAssertFalse(face.asksToTurn)
        XCTAssertEqual(face.away, .look)
    }

    func testAnOldOffStaysOffAndAnUnknownChoiceIsTheStrictOne() throws {
        struct Stored: Codable {
            let m = Int32(1), f = Int32(0), b = "", s = Int64(0), fo = Int32(1)
            var fb: Int32?
            var fw: Int32?

            private enum CodingKeys: String, CodingKey { case m, f, b, s, fo, fb, fw }
        }
        func away(_ fb: Int32?, _ fw: Int32?) throws -> PresencePolicy.Away {
            return try XCTUnwrap(PreferencesEntry(Stored(fb: fb, fw: fw))?.get(PasscodeGuardSettings.self)).face.away
        }
        XCTAssertEqual(try away(0, nil), .off)
        XCTAssertEqual(try away(1, nil), .look)
        XCTAssertEqual(try away(nil, nil), .look)
        XCTAssertEqual(try away(1, 1), .blur)
        XCTAssertEqual(try away(1, 2), .look)
        XCTAssertEqual(try away(0, 0), .off)
        XCTAssertEqual(try away(1, 9), .blur)
        for away in PresencePolicy.Away.allCases {
            var settings = PasscodeGuardSettings()
            settings.face.away = away
            XCTAssertEqual(PreferencesEntry(settings)?.get(PasscodeGuardSettings.self)?.face.away, away)
        }
    }

    func testOnlyWeakerChangesNeedAKey() {
        let face = FaceGuard(isOn: true, asksToTurn: true)
        let weaker: [FaceChange] = [.off, .touchIdOff, .clearHistory, .asksToTurn(false), .away(.off), .checksPresence(false), .interval(120), .lockAfter(3600), .keepDays(1)]
        let stronger: [FaceChange] = [.asksToTurn(true), .away(.look), .away(.blur), .checksPresence(true), .interval(30), .interval(60), .lockAfter(300), .keepDays(30)]
        XCTAssertTrue(weaker.allSatisfy { $0.weakens(face) })
        XCTAssertFalse(stronger.contains { $0.weakens(face) })
        XCTAssertFalse(FaceChange.touchIdOff.weakens(FaceGuard()))
        XCTAssertNil(FaceChange("interval", value: 86_400))
        XCTAssertNil(FaceChange("keepDays", value: nil))
        XCTAssertTrue(FaceChange.away(.look).weakens(FaceGuard(isOn: true, away: .blur)))
        XCTAssertFalse(FaceChange.away(.look).weakens(FaceGuard(isOn: true, away: .off)))
        XCTAssertEqual(FaceChange("away", value: 0), .away(.off))
        XCTAssertEqual(FaceChange("away", value: 2), .away(.look))
        XCTAssertNil(FaceChange("away", value: 3))
        XCTAssertNil(FaceChange("away", value: nil))
        XCTAssertEqual(FaceChange("turn", value: 1), .asksToTurn(true))
        XCTAssertFalse(FaceChange.asksToTurn(false).weakens(FaceGuard(isOn: true)))
        var changed = face
        FaceChange.keepDays(30).apply(to: &changed)
        XCTAssertEqual(changed.keepDays, 30)
    }
}
