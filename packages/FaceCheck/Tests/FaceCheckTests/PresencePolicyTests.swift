import XCTest
@testable import FaceCheck

final class PresencePolicyTests: XCTestCase {
    private var now = 0.0
    private var idle = 0.0
    private var isActive = true
    private var isInCall = false
    private var isLidClosed = false
    private var hasTouchId = true

    private var around: PresencePolicy.Surroundings {
        return .init(now: now, idle: idle, isActive: isActive, isInCall: isInCall, isLidClosed: isLidClosed, hasTouchId: hasTouchId)
    }

    private func policy(_ change: (inout PresencePolicy.Settings) -> Void = { _ in }) -> PresencePolicy {
        var settings = PresencePolicy.Settings(isOn: true, away: .blur)
        change(&settings)
        return PresencePolicy(settings: settings, now: now)
    }

    private func leave(_ policy: inout PresencePolicy) -> [PresencePolicy.Action] {
        isActive = false
        return policy.resign(around)
    }

    private func comeBack(_ policy: inout PresencePolicy) -> [PresencePolicy.Action] {
        isActive = true
        return policy.activate(around)
    }

    private func run(_ policy: inout PresencePolicy, to end: Double) -> [PresencePolicy.Action] {
        var actions = [PresencePolicy.Action]()
        while now < end {
            now += 1
            actions += policy.tick(around)
        }
        return actions
    }

    func testNothingHappensWhileTheFaceCheckIsOff() {
        var policy = PresencePolicy(settings: .init(isOn: false), now: 0)
        XCTAssertEqual(leave(&policy), [])
        XCTAssertEqual(comeBack(&policy), [])
        idle = 500
        XCTAssertEqual(run(&policy, to: 3000), [])
    }

    func testLeavingBlursAndTheFaceAloneOpens() {
        var policy = policy()
        XCTAssertEqual(leave(&policy), [.blur])
        XCTAssertEqual(comeBack(&policy), [.check(.reveal)])
        XCTAssertEqual(policy.saw(.user, around), [.reveal])
        XCTAssertEqual(policy.state, .open)
    }

    func testThirtyQuickSwitchesNeverLeaveACheckRunning() {
        var policy = policy()
        for _ in 0 ..< 30 {
            _ = leave(&policy)
            XCTAssertNil(policy.checking)
            XCTAssertEqual(comeBack(&policy), [.check(.reveal)])
            now += 0.2
        }
        XCTAssertEqual(leave(&policy), [.stopCheck])
        XCTAssertEqual(policy.saw(.user, around), [])
        XCTAssertTrue(policy.isBlurred)
    }

    func testNobodyElseOpensTheBlur() {
        for sighting in [FaceSighting.stranger, .fake, .nobody, .unclear, .dark] {
            isActive = true
            var policy = policy()
            _ = leave(&policy)
            _ = comeBack(&policy)
            XCTAssertEqual(policy.saw(sighting, around), [.check(.reveal)], "\(sighting)")
            XCTAssertEqual(policy.saw(sighting, around), [.offerAnotherWay], "\(sighting)")
            XCTAssertTrue(policy.isBlurred)
            XCTAssertEqual(policy.retry(around), [.check(.reveal)])
        }
    }

    func testABrokenCameraOffersAnotherWayAtOnce() {
        var policy = policy()
        _ = leave(&policy)
        _ = comeBack(&policy)
        XCTAssertEqual(policy.saw(.blind, around), [.offerAnotherWay])
        XCTAssertEqual(policy.passed(around), [.reveal])
    }

    func testABlurTurnsIntoALock() {
        var policy = policy()
        _ = leave(&policy)
        XCTAssertEqual(run(&policy, to: 899), [])
        XCTAssertEqual(run(&policy, to: 900), [.lock])
        XCTAssertEqual(policy.locked(), [])
        XCTAssertEqual(run(&policy, to: 5000), [])
        XCTAssertEqual(comeBack(&policy), [])
        XCTAssertEqual(policy.unlocked(around), [])
        XCTAssertEqual(policy.state, .open)
    }

    func testALockStopsARunningCheck() {
        var policy = policy()
        _ = run(&policy, to: 60)
        XCTAssertEqual(policy.checking, .presence)
        XCTAssertEqual(policy.locked(), [.stopCheck])
        XCTAssertEqual(policy.saw(.user, around), [])
        XCTAssertEqual(policy.state, .locked)
    }

    func testUnlockingWhileAnotherAppIsInFrontBlurs() {
        var policy = policy()
        _ = policy.locked()
        isActive = false
        XCTAssertEqual(policy.unlocked(around), [.blur])
    }

    func testTheUserIsLookedForOnceAMinute() {
        var policy = policy()
        XCTAssertEqual(run(&policy, to: 59), [])
        XCTAssertEqual(run(&policy, to: 60), [.check(.presence)])
        XCTAssertEqual(run(&policy, to: 70), [])
        XCTAssertEqual(policy.saw(.user, around), [])
        XCTAssertEqual(run(&policy, to: 129), [])
        XCTAssertEqual(run(&policy, to: 130), [.check(.presence)])
    }

    func testAQuietKeyboardBringsOneEarlyLook() {
        var policy = policy()
        now = 5
        idle = 20
        XCTAssertEqual(policy.tick(around), [.check(.presence)])
        XCTAssertEqual(policy.saw(.user, around), [])
        XCTAssertEqual(run(&policy, to: 64), [])
        XCTAssertEqual(run(&policy, to: 65), [.check(.presence)])
        _ = policy.saw(.user, around)
        idle = 0
        _ = run(&policy, to: 70)
        idle = 20
        XCTAssertEqual(run(&policy, to: 71), [.check(.presence)])
    }

    func testNobodyInTwoLooksBlurs() {
        var policy = policy()
        _ = run(&policy, to: 60)
        XCTAssertEqual(policy.saw(.nobody, around), [])
        XCTAssertEqual(run(&policy, to: 62), [])
        XCTAssertEqual(run(&policy, to: 63), [.check(.presence)])
        XCTAssertEqual(policy.saw(.nobody, around), [.blur])
    }

    func testOneMissIsForgottenWhenTheUserIsSeen() {
        var policy = policy()
        _ = run(&policy, to: 60)
        _ = policy.saw(.nobody, around)
        _ = run(&policy, to: 63)
        XCTAssertEqual(policy.saw(.user, around), [])
        _ = run(&policy, to: 123)
        XCTAssertEqual(policy.saw(.nobody, around), [])
        XCTAssertEqual(policy.state, .open)
    }

    func testATurnedHeadGetsAThirdLook() {
        var policy = policy()
        _ = run(&policy, to: 60)
        XCTAssertEqual(policy.saw(.unclear, around), [])
        _ = run(&policy, to: 63)
        XCTAssertEqual(policy.saw(.unclear, around), [])
        _ = run(&policy, to: 66)
        XCTAssertEqual(policy.saw(.unclear, around), [.blur])
    }

    func testAStrangerBlursAtOnce() {
        var policy = policy()
        _ = run(&policy, to: 60)
        XCTAssertEqual(policy.saw(.stranger, around), [.blur])
    }

    func testAfterAnAbsenceTheFirstInputStartsTheCheck() {
        var policy = policy()
        _ = run(&policy, to: 60)
        _ = policy.saw(.stranger, around)
        idle = 30
        XCTAssertEqual(run(&policy, to: 90), [])
        idle = 0
        XCTAssertEqual(policy.input(around), [.check(.reveal)])
        XCTAssertEqual(policy.input(around), [])
        _ = policy.saw(.stranger, around)
        XCTAssertEqual(policy.saw(.stranger, around), [.offerAnotherWay])
        XCTAssertEqual(policy.input(around), [])
        idle = 20
        XCTAssertEqual(run(&policy, to: 91), [])
        idle = 0
        XCTAssertEqual(policy.input(around), [.check(.reveal)])
    }

    func testDarknessIsTrustedOnlyAfterAPassedCheckAndWhileTheUserWorks() {
        var policy = policy()
        _ = run(&policy, to: 60)
        XCTAssertEqual(policy.saw(.dark, around), [])
        _ = run(&policy, to: 120)
        idle = 60
        XCTAssertEqual(policy.saw(.dark, around), [.blur])
    }

    func testCoveringTheCameraInALitRoomBlurs() {
        for sighting in [FaceSighting.dark, .blind] {
            now = 0
            var policy = policy()
            _ = run(&policy, to: 60)
            _ = policy.saw(.user, around)
            _ = run(&policy, to: 120)
            XCTAssertEqual(policy.saw(sighting, around), [.blur], "\(sighting)")
        }
    }

    func testNoLooksDuringACallOrWithTheLidClosedOrInTheBackground() {
        var policy = policy { $0.away = .off }
        idle = 100
        isInCall = true
        XCTAssertEqual(run(&policy, to: 300), [])
        isInCall = false
        isLidClosed = true
        XCTAssertEqual(run(&policy, to: 600), [])
        isLidClosed = false
        XCTAssertEqual(leave(&policy), [])
        XCTAssertEqual(run(&policy, to: 900), [])
        _ = comeBack(&policy)
        XCTAssertEqual(run(&policy, to: 901), [.check(.presence)])
    }

    func testACallDoesNotStopTheBlur() {
        var policy = policy()
        isInCall = true
        XCTAssertEqual(leave(&policy), [.blur])
    }

    func testWithTheLidClosedTheFingerOpensTheBlur() {
        var policy = policy()
        isLidClosed = true
        XCTAssertEqual(leave(&policy), [.blur])
        XCTAssertEqual(comeBack(&policy), [.offerAnotherWay])
        XCTAssertEqual(policy.passed(around), [.reveal])
        hasTouchId = false
        XCTAssertEqual(leave(&policy), [])
    }

    func testEachPartCanBeSwitchedOff() {
        var policy = policy { $0.checksPresence = false }
        idle = 100
        XCTAssertEqual(run(&policy, to: 1000), [])
        XCTAssertEqual(leave(&policy), [.blur])
        XCTAssertEqual(policy.change(.init(isOn: false), around), [.reveal])
        XCTAssertEqual(policy.state, .open)
    }

    func testWhatWasSeen() {
        XCTAssertEqual(FaceSighting(.accepted, likeness: 0.8, sawFace: true), .user)
        XCTAssertEqual(FaceSighting(.stranger, likeness: 0.1, sawFace: true), .stranger)
        XCTAssertEqual(FaceSighting(.stranger, likeness: 0.45, sawFace: true), .unclear)
        XCTAssertEqual(FaceSighting(.lookedFake, likeness: 0.9, sawFace: true), .fake)
        XCTAssertEqual(FaceSighting(.nobody, likeness: 0, sawFace: false), .nobody)
        XCTAssertEqual(FaceSighting(.nobody, likeness: 0, sawFace: true), .unclear)
        XCTAssertEqual(FaceSighting(.tooDark, likeness: 0, sawFace: false), .dark)
    }
}
