import XCTest
@testable import FaceCheck

final class LookFirstTests: XCTestCase {
    private var around = PresencePolicy.Surroundings(now: 0)

    private func policy(_ change: (inout PresencePolicy.Settings) -> Void = { _ in }) -> PresencePolicy {
        around = .init(now: 0)
        var settings = PresencePolicy.Settings(isOn: true)
        change(&settings)
        return PresencePolicy(settings: settings, now: 0)
    }

    private func leave(_ policy: inout PresencePolicy, at now: Double) -> [PresencePolicy.Action] {
        around.now = now
        around.isActive = false
        return policy.resign(around) + policy.tick(around)
    }

    private func comeBack(_ policy: inout PresencePolicy) -> [PresencePolicy.Action] {
        around.isActive = true
        return policy.activate(around)
    }

    private func see(_ sighting: FaceSighting, _ policy: inout PresencePolicy) -> [PresencePolicy.Action] {
        return policy.saw(sighting, around)
    }

    private func run(_ policy: inout PresencePolicy, to end: Double, isQuiet: Bool = false) -> [PresencePolicy.Action] {
        var actions = [PresencePolicy.Action]()
        while around.now < end {
            around.now += 1
            if isQuiet { around.idle += 1 }
            actions += policy.tick(around)
        }
        return actions
    }

    func testLookingFirstIsTheDefault() {
        XCTAssertEqual(PresencePolicy.Settings().away, .look)
    }

    func testSeenAMomentAgoNothingHappensAndTheCameraStaysOff() {
        var policy = policy()
        XCTAssertEqual(leave(&policy, at: 14), [])
        XCTAssertEqual(run(&policy, to: 59), [])
        XCTAssertEqual(run(&policy, to: 60), [.check(.presence)])
        XCTAssertEqual(policy.state, .open)
    }

    func testSeenLongerAgoOneLookStartsAtOnceAndTheWindowStaysOpen() {
        var policy = policy()
        XCTAssertEqual(leave(&policy, at: 15), [.check(.presence)])
        XCTAssertEqual(policy.state, .open)
        XCTAssertEqual(run(&policy, to: 18), [])
        XCTAssertEqual(see(.user, &policy), [])
        XCTAssertEqual(policy.state, .open)
        XCTAssertEqual(run(&policy, to: 77), [])
        XCTAssertEqual(run(&policy, to: 78), [.check(.presence)])
    }

    func testThirtyQuickSwitchesNeverBlurAndLookOnce() {
        var policy = policy()
        var actions = [PresencePolicy.Action]()
        for step in 0 ..< 30 {
            actions += leave(&policy, at: 20 + Double(step) * 0.4)
            actions += comeBack(&policy)
        }
        XCTAssertEqual(actions, [.check(.presence)])
        XCTAssertEqual(see(.user, &policy), [])
        XCTAssertEqual(policy.state, .open)
    }

    func testAStrangerBlursAtOnceAndLocksAfterOneMinute() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        XCTAssertEqual(see(.stranger, &policy), [.blur])
        XCTAssertEqual(run(&policy, to: 50), [.check(.presence)])
        XCTAssertEqual(see(.stranger, &policy), [])
        XCTAssertEqual(run(&policy, to: 70), [.check(.presence)])
        XCTAssertEqual(see(.nobody, &policy), [])
        XCTAssertEqual(run(&policy, to: 89), [])
        XCTAssertEqual(run(&policy, to: 90), [.lock])
    }

    func testTheUserWhoComesBackAfterAStrangerGetsTheUsualTimeAndClicks() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        _ = see(.stranger, &policy)
        XCTAssertEqual(run(&policy, to: 50), [.check(.presence)])
        XCTAssertEqual(see(.user, &policy), [])
        XCTAssertTrue(policy.isBlurred)
        XCTAssertEqual(run(&policy, to: 949), [])
        XCTAssertTrue(policy.isBlurred)
        XCTAssertEqual(comeBack(&policy), [.check(.reveal)])
        XCTAssertEqual(see(.user, &policy), [.reveal])
    }

    func testTheUserWhoClicksAfterAStrangerStopsTheLock() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        _ = see(.stranger, &policy)
        _ = run(&policy, to: 50)
        XCTAssertEqual(comeBack(&policy), [.stopCheck, .check(.reveal)])
        XCTAssertEqual(see(.user, &policy), [.reveal])
        XCTAssertEqual(leave(&policy, at: 51), [])
        XCTAssertEqual(run(&policy, to: 109), [])
        XCTAssertEqual(policy.state, .open)
    }

    func testAStrangerWhoClicksIsLockedOutAfterTheSameMinute() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        _ = see(.stranger, &policy)
        XCTAssertEqual(comeBack(&policy), [.check(.reveal)])
        _ = see(.stranger, &policy)
        XCTAssertEqual(see(.stranger, &policy), [.offerAnotherWay])
        XCTAssertEqual(run(&policy, to: 89), [])
        XCTAssertEqual(run(&policy, to: 90), [.lock])
    }

    func testAShorterLockTimeWinsOverTheMinute() {
        var policy = policy { $0.lockAfter = 30 }
        _ = leave(&policy, at: 30)
        _ = see(.stranger, &policy)
        XCTAssertEqual(run(&policy, to: 60).last, .lock)
    }

    func testNobodyGetsASecondLookAndThenBlurs() {
        for sighting in [FaceSighting.nobody, .fake] {
            var policy = policy()
            _ = leave(&policy, at: 30)
            XCTAssertEqual(see(sighting, &policy), [])
            XCTAssertEqual(run(&policy, to: 32), [])
            XCTAssertEqual(run(&policy, to: 33), [.check(.presence)])
            XCTAssertEqual(see(sighting, &policy), [.blur])
            XCTAssertEqual(run(&policy, to: 932), [], "no looks and no lock before 15 minutes")
            XCTAssertEqual(run(&policy, to: 933), [.lock])
        }
    }

    func testATurnedFaceWhileTheUserWorksBlursOnlyAfterThreeMinutes() {
        var policy = policy()
        _ = leave(&policy, at: 100)
        var looks = 0
        while around.now < 279 {
            XCTAssertEqual(see(.unclear, &policy), [], "\(around.now)")
            looks += 1
            XCTAssertEqual(run(&policy, to: around.now + 19), [])
            XCTAssertEqual(run(&policy, to: around.now + 1), [.check(.presence)])
        }
        XCTAssertEqual(looks, 9)
        XCTAssertEqual(see(.unclear, &policy), [.blur])
    }

    func testATurnedFaceIsForgottenWhenTheUserIsSeen() {
        var policy = policy()
        _ = leave(&policy, at: 100)
        for _ in 0 ..< 8 {
            _ = see(.unclear, &policy)
            _ = run(&policy, to: around.now + 20)
        }
        XCTAssertEqual(see(.user, &policy), [])
        _ = run(&policy, to: around.now + 60)
        XCTAssertEqual(see(.unclear, &policy), [])
        XCTAssertEqual(policy.state, .open)
    }

    func testATurnedFaceWithoutInputBlursAfterThreeLooks() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        around.idle = 25
        XCTAssertEqual(see(.unclear, &policy), [])
        XCTAssertEqual(run(&policy, to: 33), [.check(.presence)])
        XCTAssertEqual(see(.unclear, &policy), [])
        XCTAssertEqual(run(&policy, to: 36), [.check(.presence)])
        XCTAssertEqual(see(.unclear, &policy), [.blur])
    }

    func testLaterLooksComeWithTheIntervalAndWithoutInput() {
        var policy = policy()
        _ = leave(&policy, at: 5)
        XCTAssertEqual(run(&policy, to: 24, isQuiet: true), [])
        XCTAssertEqual(run(&policy, to: 25, isQuiet: true), [.check(.presence)])
        XCTAssertEqual(see(.user, &policy), [])
        XCTAssertEqual(run(&policy, to: 84, isQuiet: true), [])
        XCTAssertEqual(run(&policy, to: 85, isQuiet: true), [.check(.presence)])
    }

    func testTheFirstInputAfterAPauseStartsALook() {
        var policy = policy()
        _ = leave(&policy, at: 5)
        _ = run(&policy, to: 25, isQuiet: true)
        _ = see(.user, &policy)
        XCTAssertEqual(run(&policy, to: 50, isQuiet: true), [])
        around.idle = 0
        XCTAssertEqual(run(&policy, to: 51), [.check(.presence)])
        XCTAssertEqual(see(.user, &policy), [])
        XCTAssertEqual(run(&policy, to: 110), [])
    }

    func testWhoWasSeenAMomentAgoCanReadWithoutTheCamera() {
        var policy = policy()
        _ = leave(&policy, at: 5)
        _ = run(&policy, to: 25, isQuiet: true)
        _ = see(.user, &policy)
        _ = run(&policy, to: 38, isQuiet: true)
        around.idle = 0
        XCTAssertEqual(run(&policy, to: 41), [])
    }

    func testWalkingAwayIsNoticedInAboutHalfAMinute() {
        var policy = policy()
        _ = leave(&policy, at: 5)
        XCTAssertEqual(run(&policy, to: 25, isQuiet: true), [.check(.presence)])
        around.now += 4
        _ = see(.nobody, &policy)
        XCTAssertEqual(run(&policy, to: 32, isQuiet: true), [.check(.presence)])
        around.now += 4
        XCTAssertEqual(see(.nobody, &policy), [.blur])
    }

    func testACoveredOrDarkCameraBlursAtOnce() {
        for sighting in [FaceSighting.dark, .blind] {
            var policy = policy()
            _ = leave(&policy, at: 30)
            XCTAssertEqual(see(sighting, &policy), [.blur], "\(sighting)")
        }
    }

    func testAClosedLidAnotherAppAtTheCameraAndACallBlurAtOnceWithoutALook() {
        for change: (inout PresencePolicy.Surroundings) -> Void in [{ $0.isLidClosed = true }, { $0.isCameraBusy = true }, { $0.isInCall = true }] {
            var policy = policy()
            change(&around)
            XCTAssertEqual(leave(&policy, at: 5), [.blur], "also when the user was seen a moment ago")
            XCTAssertEqual(run(&policy, to: 600), [])

            policy = self.policy()
            _ = leave(&policy, at: 5)
            change(&around)
            XCTAssertEqual(run(&policy, to: 6), [.blur])

            policy = self.policy()
            _ = leave(&policy, at: 30)
            change(&around)
            XCTAssertEqual(run(&policy, to: 31), [.stopCheck, .blur])
        }
    }

    func testWithoutTouchIdAClosedLidCoversNothing() {
        var policy = policy()
        around.isLidClosed = true
        around.hasTouchId = false
        XCTAssertEqual(leave(&policy, at: 30), [])
        XCTAssertEqual(run(&policy, to: 300), [])
    }

    func testAWindowNobodyCanSeeNeedsNoCameraAndIsCoveredAfterTheInterval() {
        var policy = policy()
        around.isSeen = false
        XCTAssertEqual(leave(&policy, at: 30), [])
        XCTAssertEqual(run(&policy, to: 59), [])
        XCTAssertEqual(run(&policy, to: 60), [.blur])
        XCTAssertEqual(run(&policy, to: 959), [])
        XCTAssertEqual(run(&policy, to: 960), [.lock])
    }

    func testHidingTheWindowSwitchesTheCameraOff() {
        var policy = policy()
        XCTAssertEqual(leave(&policy, at: 30), [.check(.presence)])
        around.isSeen = false
        XCTAssertEqual(run(&policy, to: 31), [.stopCheck])
        XCTAssertEqual(see(.nobody, &policy), [])
    }

    func testAWindowShownAgainWithinTheIntervalIsStillOpen() {
        var policy = policy()
        around.isSeen = false
        _ = leave(&policy, at: 5)
        _ = run(&policy, to: 40)
        around.isSeen = true
        XCTAssertEqual(run(&policy, to: 59), [])
        XCTAssertEqual(run(&policy, to: 60), [.check(.presence)])
    }

    func testAWindowShownAgainIsOpenedByTheQuickCheckAlsoWithoutFocus() {
        var policy = policy()
        around.isSeen = false
        _ = leave(&policy, at: 30)
        _ = run(&policy, to: 100)
        XCTAssertTrue(policy.isBlurred)
        around.isSeen = true
        XCTAssertEqual(run(&policy, to: 101), [.check(.reveal)])
        around.isSeen = false
        XCTAssertEqual(run(&policy, to: 102), [.stopCheck])
        around.isSeen = true
        XCTAssertEqual(run(&policy, to: 103), [.check(.reveal)])
        XCTAssertEqual(see(.user, &policy), [.reveal])
        XCTAssertEqual(policy.state, .open)
    }

    func testAWindowShownToNobodyStaysBlurredUntilTheClick() {
        var policy = policy()
        around.isSeen = false
        _ = leave(&policy, at: 30)
        _ = run(&policy, to: 100)
        around.isSeen = true
        _ = run(&policy, to: 101)
        XCTAssertEqual(see(.nobody, &policy), [.check(.reveal)])
        XCTAssertEqual(see(.nobody, &policy), [.stopCheck])
        XCTAssertEqual(run(&policy, to: 900), [])
        XCTAssertFalse(policy.isOffering)
        XCTAssertEqual(comeBack(&policy), [.check(.reveal)])
    }

    func testAWindowShownToAStrangerLocksAfterAMinute() {
        var policy = policy()
        around.isSeen = false
        _ = leave(&policy, at: 30)
        _ = run(&policy, to: 500)
        around.isSeen = true
        _ = run(&policy, to: 501)
        XCTAssertEqual(see(.stranger, &policy), [.stopCheck])
        XCTAssertEqual(run(&policy, to: 521), [.check(.presence)])
        _ = see(.stranger, &policy)
        XCTAssertEqual(run(&policy, to: 561).last, .lock)
    }

    func testAWindowShownWhileAnotherAppUsesTheCameraWaitsForTheClick() {
        var policy = policy()
        around.isSeen = false
        _ = leave(&policy, at: 30)
        around.isCameraBusy = true
        XCTAssertEqual(run(&policy, to: 31), [.blur])
        around.isSeen = true
        XCTAssertEqual(run(&policy, to: 40), [])
        around.isCameraBusy = false
        XCTAssertEqual(run(&policy, to: 100), [])
    }

    func testABlurSeenByTheUserStaysUntilTheClick() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        _ = see(.nobody, &policy)
        _ = run(&policy, to: 33)
        _ = see(.nobody, &policy)
        XCTAssertTrue(policy.isBlurred)
        XCTAssertEqual(run(&policy, to: 600), [])
        XCTAssertEqual(comeBack(&policy), [.check(.reveal)])
        XCTAssertEqual(see(.user, &policy), [.reveal])
    }

    func testTheLockAndUnlockingInTheBackgroundWorkAsBefore() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        XCTAssertEqual(policy.locked(), [.stopCheck])
        XCTAssertEqual(see(.user, &policy), [])
        XCTAssertEqual(run(&policy, to: 500), [])
        XCTAssertEqual(policy.unlocked(around), [])
        XCTAssertEqual(policy.state, .open)
        XCTAssertEqual(run(&policy, to: 560), [.check(.presence)])
    }

    func testTheLooksInFocusCanBeOffWhileMessengerIsStillWatchedFromAfar() {
        var policy = policy { $0.checksPresence = false }
        XCTAssertEqual(run(&policy, to: 300), [])
        XCTAssertEqual(leave(&policy, at: 300), [.check(.presence)])
        XCTAssertEqual(comeBack(&policy), [])
        XCTAssertEqual(see(.user, &policy), [])
        XCTAssertEqual(run(&policy, to: 600), [])
        XCTAssertEqual(policy.state, .open)
    }

    func testAClickNeverEndsALookThatHasBegun() {
        for checksPresence in [true, false] {
            var policy = policy { $0.checksPresence = checksPresence }
            _ = leave(&policy, at: 30)
            _ = see(.nobody, &policy)
            XCTAssertEqual(comeBack(&policy), [])
            XCTAssertEqual(run(&policy, to: 33), [.check(.presence)])
            XCTAssertEqual(see(.nobody, &policy), [.blur])
        }
    }

    func testALookThatWasCutOffIsRepeatedAsSoonAsTheWindowIsSeen() {
        for idle in [0.0, 25] {
            var policy = policy { $0.interval = 300 }
            around.idle = idle
            XCTAssertEqual(leave(&policy, at: 30), [.check(.presence)])
            around.isSeen = false
            XCTAssertEqual(run(&policy, to: 31), [.stopCheck])
            XCTAssertEqual(run(&policy, to: 40), [])
            around.isSeen = true
            XCTAssertEqual(run(&policy, to: 41), [.check(.presence)])
        }
    }

    func testAnInputWhileTheWindowIsHiddenIsNotForgotten() {
        var policy = policy { $0.interval = 300 }
        around.isSeen = false
        _ = leave(&policy, at: 5)
        _ = run(&policy, to: 40, isQuiet: true)
        around.idle = 0
        XCTAssertEqual(run(&policy, to: 47), [])
        around.isSeen = true
        XCTAssertEqual(run(&policy, to: 48), [.check(.presence)])
    }

    func testAnInputThatBringsMessengerToTheFrontStartsALook() {
        for checksPresence in [true, false] {
            var policy = policy { $0.checksPresence = checksPresence }
            _ = leave(&policy, at: 5)
            _ = run(&policy, to: 25, isQuiet: true)
            _ = see(.user, &policy)
            _ = run(&policy, to: 55, isQuiet: true)
            around.idle = 0
            XCTAssertEqual(comeBack(&policy), [])
            XCTAssertEqual(run(&policy, to: 56), [.check(.presence)])
        }
    }

    func testAQuickSwitchToAWindowThatCoversMessengerNeedsNoCamera() {
        var policy = policy()
        around.now = 30
        around.isActive = false
        XCTAssertEqual(policy.resign(around), [])
        around.isSeen = false
        XCTAssertEqual(run(&policy, to: 59), [])
    }

    func testACoveredCameraThatWasTrustedInFocusIsNoSureLook() {
        var policy = policy()
        XCTAssertEqual(run(&policy, to: 60), [.check(.presence)])
        XCTAssertEqual(see(.dark, &policy), [])
        XCTAssertEqual(leave(&policy, at: 65), [.check(.presence)])
        XCTAssertEqual(see(.dark, &policy), [.blur])
    }

    func testAfterSleepAHiddenWindowIsCoveredBeforeAnybodySeesIt() {
        for isClicked in [true, false] {
            var policy = policy()
            around.isSeen = false
            _ = leave(&policy, at: 6)
            around.now = 4000
            around.isSeen = true
            if isClicked {
                XCTAssertEqual(comeBack(&policy), [.blur, .check(.reveal)])
            } else {
                XCTAssertEqual(policy.tick(around), [.blur])
                XCTAssertEqual(run(&policy, to: 4001), [.check(.reveal)])
            }
            XCTAssertEqual(see(.user, &policy), [.reveal])
        }
    }

    func testALookThatEndsInFocusFollowsTheRulesOfTheFocus() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        XCTAssertEqual(comeBack(&policy), [])
        XCTAssertEqual(see(.stranger, &policy), [.blur])
        XCTAssertEqual(run(&policy, to: 929), [])
        XCTAssertEqual(run(&policy, to: 930), [.lock])
    }

    func testACoveredCameraIsNotTrustedAfterALookFromAfarSawTheUser() {
        var policy = policy()
        _ = leave(&policy, at: 30)
        _ = see(.user, &policy)
        _ = comeBack(&policy)
        _ = run(&policy, to: 90)
        XCTAssertEqual(policy.checking, .presence)
        XCTAssertEqual(see(.dark, &policy), [.blur])
    }

    func testOffLooksAtNothing() {
        var policy = policy { $0.away = .off }
        XCTAssertEqual(leave(&policy, at: 30), [])
        XCTAssertEqual(run(&policy, to: 2000), [])
        XCTAssertEqual(policy.state, .open)
    }

    func testTheOrderOfTheChoices() {
        XCTAssertTrue(PresencePolicy.Away.look.isWeaker(than: .blur))
        XCTAssertTrue(PresencePolicy.Away.off.isWeaker(than: .look))
        XCTAssertFalse(PresencePolicy.Away.blur.isWeaker(than: .look))
        XCTAssertFalse(PresencePolicy.Away.look.isWeaker(than: .look))
    }
}
