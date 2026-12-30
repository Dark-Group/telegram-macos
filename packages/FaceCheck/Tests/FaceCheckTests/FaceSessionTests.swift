import XCTest
@testable import FaceCheck

final class FaceSessionTests: XCTestCase {
    private var time = 0.0

    override func setUp() {
        time = 0
    }

    private func calm(likeness: Double = 0.7, live: Double = 0.95, screen: Double = 0.02) -> FaceSample {
        time += 0.04
        var sample = FaceSample(time: time, faces: 1)
        (sample.x, sample.y, sample.width, sample.height) = (0.9, 0.5, 0.3, 0.3)
        (sample.likeness, sample.live, sample.brightness, sample.sharpness) = (likeness, live, 120, 20)
        sample.lift = 0.5
        sample.screen = Int((time / 0.04).rounded()) % 3 == 0 ? screen : nil
        return sample
    }

    private func moving(_ action: LiveAction, likeness: Double = 0.7) -> FaceSample {
        var sample = calm(likeness: likeness)
        switch action {
        case .left: sample.turn = -0.4
        case .right: sample.turn = 0.4
        case .up: sample.lift += 0.25
        }
        return sample
    }

    private func full(_ action: LiveAction = .left) -> FaceSession {
        return FaceSession(.full, limits: FaceLimits(), action: action)
    }

    private func quick() -> FaceSession {
        return FaceSession(.quick, limits: FaceLimits(), action: .left)
    }

    private func unlock() -> FaceSession {
        return FaceSession(.unlock, limits: FaceLimits(), action: .left)
    }

    private func show(_ session: inout FaceSession, _ times: Int, _ sample: () -> FaceSample) {
        for _ in 0 ..< times where session.verdict == nil { session.see(sample()) }
    }

    func testALivePersonWhoMovesAsAskedIsAccepted() {
        for action in LiveAction.allCases {
            var session = full(action)
            show(&session, 12) { calm() }
            XCTAssertNil(session.verdict)
            XCTAssertFalse(session.hasMoved)
            show(&session, 3) { moving(action) }
            XCTAssertEqual(session.verdict, .accepted, "\(action)")
        }
    }

    func testThePromptComesOnlyAfterTheFaceWasSeenStraightAndLive() {
        var session = full(.right)
        show(&session, 5) { calm() }
        XCTAssertNil(session.prompt)
        show(&session, 3) { moving(.right) }
        XCTAssertFalse(session.hasMoved)
        show(&session, 8) { calm() }
        XCTAssertEqual(session.prompt, .right)
        show(&session, 3) { moving(.right) }
        XCTAssertEqual(session.verdict, .accepted)
        XCTAssertNil(session.prompt)
    }

    func testAFakeNeverSeesAPrompt() {
        var session = full()
        while session.verdict == nil {
            session.see(calm(screen: 0.4))
            XCTAssertNil(session.prompt)
        }
    }

    func testWithoutTheMovementNothingIsAccepted() {
        var session = full()
        show(&session, 400) { calm() }
        XCTAssertEqual(session.verdict, .noAction)
    }

    func testAStrangerIsRefused() {
        var session = full()
        show(&session, 400) { calm(likeness: 0.3) }
        XCTAssertEqual(session.verdict, .stranger)
        session = quick()
        show(&session, 400) { calm(likeness: 0.3) }
        XCTAssertEqual(session.verdict, .stranger)
    }

    func testAnotherFaceWhileMovingIsRefusedOneBadFrameIsNot() {
        var session = full()
        show(&session, 12) { calm() }
        show(&session, 1) { moving(.left, likeness: 0.1) }
        show(&session, 2) { calm() }
        XCTAssertNil(session.verdict)
        show(&session, 3) { moving(.left, likeness: 0.1) }
        XCTAssertEqual(session.verdict, .stranger)
        XCTAssertFalse(session.hasMoved)
    }

    func testAPictureThatLooksFakeIsRefusedAtOnce() {
        for var session in [full(), quick()] {
            show(&session, 400) { calm(live: 0.1) }
            XCTAssertEqual(session.verdict, .lookedFake)
        }
        XCTAssertLessThan(time, 2)
    }

    func testAFewBadFramesAtTheStartAreForgiven() {
        var session = quick()
        show(&session, 5) { calm(live: 0.2) }
        show(&session, 7) { calm() }
        XCTAssertNil(session.verdict)
        show(&session, 7) { calm() }
        XCTAssertEqual(session.verdict, .accepted)
    }

    func testOnceLiveAPersonStaysLiveWhileTheSameFaceIsSeen() {
        var session = full()
        show(&session, 12) { calm() }
        show(&session, 20) { calm(live: 0.5) }
        XCTAssertNil(session.verdict)
        XCTAssertTrue(session.isLive)
        show(&session, 3) { moving(.left) }
        XCTAssertEqual(session.verdict, .accepted)
    }

    func testAPhoneAroundTheFaceIsRefusedEvenWhenTheFaceLooksLive() {
        for var session in [full(), quick()] {
            show(&session, 400) { calm(screen: 0.4) }
            XCTAssertEqual(session.verdict, .lookedFake)
        }
    }

    func testAPhoneThatIsSeenLaterTakesTheAnswerBack() {
        var session = full()
        show(&session, 12) { calm() }
        XCTAssertTrue(session.isLive)
        show(&session, 18) { calm(screen: 0.4) }
        XCTAssertFalse(session.isLive)
    }

    func testAFewGoodFramesDoNotSaveAFake() {
        var session = full()
        show(&session, 6) { calm() }
        show(&session, 3) { moving(.left) }
        show(&session, 14) { calm(live: 0.3) }
        XCTAssertEqual(session.verdict, .lookedFake)
    }

    func testARecordedVideoThatMovesInItsOwnOrderIsRefused() {
        for (asked, shown) in [(LiveAction.left, LiveAction.right), (.right, .up), (.up, .left)] {
            var session = full(asked)
            show(&session, 12) { calm() }
            show(&session, 4) { moving(shown) }
            XCTAssertEqual(session.verdict, .wrongAction, "\(asked) \(shown)")
        }
    }

    func testAHeadThatIsAlreadyTurnedMustComeBackFirst() {
        var watcher = ActionWatcher(.left, straightLift: 0.5, limits: FaceLimits())
        for _ in 0 ..< 5 { XCTAssertFalse(watcher.see(moving(.left))) }
        XCTAssertFalse(watcher.see(calm()))
        XCTAssertFalse(watcher.see(moving(.left)))
        XCTAssertTrue(watcher.see(moving(.left)))
    }

    func testASwapOfTheFaceAndASecondFaceStartEverythingAgain() {
        var session: FaceSession
        for change: (inout FaceSample) -> Void in [{ $0.x = 0.2 }, { $0.faces = 2 }] {
            session = full()
            show(&session, 12) { calm() }
            XCTAssertTrue(session.isLive)
            var other = calm()
            change(&other)
            session.see(other)
            XCTAssertFalse(session.isLive)
            show(&session, 3) { moving(.left) }
            XCTAssertNil(session.verdict)
            show(&session, 12) { calm() }
            show(&session, 3) { moving(.left) }
            XCTAssertEqual(session.verdict, .accepted)
        }
    }

    func testALostFaceIsForgivenForAMomentAndASlowFrameAlways() {
        var continuity = FaceContinuity()
        func sample(_ time: Double, _ faces: Int) -> FaceSample {
            var sample = FaceSample(time: time, faces: faces)
            sample.height = 0.3
            return sample
        }
        XCTAssertTrue(continuity.holds(sample(0, 1)))
        XCTAssertTrue(continuity.holds(sample(0.2, 0)))
        XCTAssertTrue(continuity.holds(sample(0.3, 1)))
        XCTAssertTrue(continuity.holds(sample(0.9, 1)))
        XCTAssertFalse(continuity.holds(sample(1.3, 0)))
    }

    func testTheFirstBlackFramesOfTheCameraDoNotCount() {
        for var session in [full(), quick()] {
            show(&session, 2) {
                var black = calm(likeness: 0.1)
                (black.brightness, black.height, black.turn) = (1, 0.15, -3)
                return black
            }
            show(&session, 15) { calm() }
            show(&session, 3) { moving(.left) }
            XCTAssertEqual(session.verdict, .accepted)
        }
    }

    func testDarknessAndAnEmptyChairAreReported() {
        var session = full()
        show(&session, 400) {
            var sample = calm()
            sample.brightness = 10
            return sample
        }
        XCTAssertEqual(session.verdict, .tooDark)
        session = quick()
        show(&session, 400) {
            time += 0.04
            var sample = FaceSample(time: time, faces: 0)
            sample.brightness = 100
            return sample
        }
        XCTAssertEqual(session.verdict, .nobody)
    }

    func testTheQuickCheckNeedsHalfASecondAndAllowsATurnedHead() {
        var session = quick()
        show(&session, 12) { calm() }
        XCTAssertNil(session.verdict)
        show(&session, 3) { calm() }
        XCTAssertEqual(session.verdict, .accepted)
        session = quick()
        show(&session, 20) { moving(.right) }
        XCTAssertEqual(session.verdict, .accepted)
    }

    func testPresenceIsEasierToMatchThanAnUnlockButStillWantsALiveFace() {
        for (likeness, live, screen, expected) in [(0.45, 0.95, 0.02, FaceVerdict.accepted), (0.45, 0.1, 0.02, .lookedFake), (0.45, 0.95, 0.6, .lookedFake), (0.2, 0.95, 0.02, .stranger)] {
            var session = FaceSession(.presence, limits: FaceLimits(), action: .left)
            show(&session, 100) { calm(likeness: likeness, live: live, screen: screen) }
            XCTAssertEqual(session.verdict, expected)
            time = 0
        }
        var quick = quick()
        show(&quick, 100) { calm(likeness: 0.45) }
        XCTAssertEqual(quick.verdict, .stranger)
    }

    func testAnUnlockNeedsALongerLookThanTheBlurAndNoMovement() {
        var session = unlock()
        show(&session, 20) { calm() }
        XCTAssertNil(session.verdict)
        XCTAssertNil(session.prompt)
        show(&session, 3) { calm() }
        XCTAssertEqual(session.verdict, .accepted)
        XCTAssertLessThan(time, 1)
        time = 0
        session = unlock()
        show(&session, 30) { moving(.right) }
        XCTAssertEqual(session.verdict, .accepted)
    }

    func testAnUnlockRefusesPicturesAndPhonesAtOnce() {
        for (live, screen) in [(0.1, 0.02), (0.95, 0.4)] {
            time = 0
            var session = unlock()
            show(&session, 400) { calm(live: live, screen: screen) }
            XCTAssertEqual(session.verdict, .lookedFake)
            XCTAssertLessThan(time, 1)
        }
    }

    func testAnUnlockEndsEarlyOnlyForAFaceThatIsSurelyAnother() {
        var session = unlock()
        show(&session, 400) { calm(likeness: 0.2) }
        XCTAssertEqual(session.verdict, .stranger)
        XCTAssertLessThan(time, 2)
        time = 0
        session = unlock()
        show(&session, 400) { calm(likeness: 0.45) }
        XCTAssertEqual(session.verdict, .stranger)
        XCTAssertGreaterThan(time, 10)
        XCTAssertEqual(FaceSighting(.stranger, likeness: session.likeness, sawFace: true), .unclear)
    }

    func testAnUnlockGoesOnWhileTheFaceIsNotSeenOrNotClear() {
        var session = unlock()
        show(&session, 100) {
            time += 0.04
            var sample = FaceSample(time: time, faces: 0)
            sample.brightness = 100
            return sample
        }
        show(&session, 50) { calm(likeness: 0.4) }
        XCTAssertNil(session.verdict)
        show(&session, 30) { calm() }
        XCTAssertEqual(session.verdict, .accepted)
    }

    func testAnotherFaceInTheMiddleOfAnUnlockStartsItAgain() {
        var session = unlock()
        show(&session, 15) { calm() }
        show(&session, 3) { calm(likeness: 0.1) }
        XCTAssertNil(session.verdict)
        XCTAssertFalse(session.isLive)
        show(&session, 15) { calm() }
        XCTAssertNil(session.verdict)
        show(&session, 10) { calm() }
        XCTAssertEqual(session.verdict, .accepted)
        time = 0
        session = unlock()
        show(&session, 15) { calm() }
        show(&session, 400) { calm(likeness: 0.1) }
        XCTAssertEqual(session.verdict, .stranger)
    }

    func testALiveFaceThatIsSwappedForAPictureProvesNothing() {
        let own: [() -> FaceSample] = [
            { self.calm(likeness: 0.35) },
            { self.calm(likeness: 0.1) },
            { self.calm(likeness: 0.48) },
            {
                var far = self.calm(likeness: 0.7)
                far.height = 0.15
                return far
            },
        ]
        for (index, face) in own.enumerated() {
            for frames in [5, 10, 15, 25, 60] {
                for (live, screen) in [(0.05, 0.6), (0.05, 0.02), (0.6, 0.6)] {
                    time = 0
                    var session = unlock()
                    show(&session, frames, face)
                    if session.verdict == .stranger { continue }
                    XCTAssertNil(session.verdict)
                    show(&session, 400) { calm(live: live, screen: screen) }
                    XCTAssertEqual(session.verdict, .lookedFake, "\(index) \(frames) \(live) \(screen)")
                }
            }
        }
    }

    func testALiveStrangerWhoThenHoldsUpAPhotoStaysBlurred() {
        for kind in [FaceCheckKind.quick, .presence] {
            for likeness in [0.1, 0.2, 0.35, 0.39] {
                for frames in [3, 5, 10, 15, 25, 40, 60, 70] {
                    for (live, screen) in [(0.05, 0.6), (0.05, 0.02), (0.6, 0.6)] {
                        time = 0
                        var session = FaceSession(kind, limits: FaceLimits(), action: .left)
                        show(&session, frames) { calm(likeness: likeness) }
                        show(&session, 400) { calm(live: live, screen: screen) }
                        XCTAssertNotNil(session.verdict)
                        XCTAssertNotEqual(session.verdict, .accepted, "\(kind) \(likeness) \(frames) \(live) \(screen)")
                        XCTAssertFalse(session.isLive)
                    }
                }
            }
        }
    }

    func testAPictureAndALiveFaceInTurnsAreNeverTheUser() {
        for kind in [FaceCheckKind.unlock, .quick, .presence] {
            for likeness in [0.1, 0.35, 0.45, 0.49] where kind != .presence || likeness < FaceLimits().matchForPresence {
                for (pictures, faces) in [(3, 12), (5, 5), (2, 2), (1, 3), (8, 2)] {
                    time = 0
                    var session = FaceSession(kind, limits: FaceLimits(), action: .left)
                    var count = 0
                    show(&session, 400) {
                        count += 1
                        return count % (pictures + faces) < pictures ? calm(live: 0.05, screen: 0.6) : calm(likeness: likeness)
                    }
                    XCTAssertNotEqual(session.verdict, .accepted, "\(kind) \(likeness) \(pictures) \(faces)")
                }
            }
        }
    }

    func testTheUserWhoLooksDownAtTheSensorFirstIsStillAccepted() {
        for frames in [5, 11, 17, 19, 30, 38, 39] {
            time = 0
            var session = unlock()
            show(&session, frames) { calm(likeness: 0.2) }
            show(&session, 30) { calm(likeness: 0.75) }
            XCTAssertEqual(session.verdict, .accepted, "\(frames)")
            XCTAssertLessThan(time, Double(frames) * 0.04 + 1)
        }
    }

    func testTheUserAtTheEdgeOfTheLimitIsAcceptedALittleLater() {
        var session = unlock()
        var count = 0
        show(&session, 60) {
            count += 1
            return calm(likeness: count % 4 == 0 ? 0.42 : 0.56)
        }
        XCTAssertEqual(session.verdict, .accepted)
        XCTAssertLessThan(time, 1.2)
    }

    func testTheUserIsNoFakeWhileThePhoneWasNotLookedForOftenEnough() {
        var session = unlock()
        show(&session, 40) {
            var sample = calm(likeness: 0.55)
            if sample.screen != nil { sample.likeness = 0.45 }
            return sample
        }
        XCTAssertNil(session.verdict)
        show(&session, 12) { calm(likeness: 0.55) }
        XCTAssertEqual(session.verdict, .accepted)
    }

    func testAnUnlockInTheDarkOrWithoutAnybodyEndsAfterTenSeconds() {
        for (faces, brightness, expected) in [(1, 10.0, FaceVerdict.tooDark), (0, 100, .nobody), (2, 100, .nobody)] {
            time = 0
            var session = unlock()
            show(&session, 400) {
                var sample = calm()
                (sample.faces, sample.brightness) = (faces, brightness)
                return sample
            }
            XCTAssertEqual(session.verdict, expected)
            XCTAssertEqual(time, 10, accuracy: 0.2)
        }
    }
}
