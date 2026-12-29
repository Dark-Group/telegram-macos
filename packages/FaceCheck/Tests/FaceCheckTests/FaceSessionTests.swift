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
}
