import XCTest
@testable import PasscodeUI

final class UnlockRuleTests: XCTestCase {
    func testTheFaceAloneNeverOpens() {
        for usesTouchId in [true, false] {
            for isLidClosed in [true, false] {
                for isFaceBlocked in [true, false] {
                    let rule = UnlockRule(usesTouchId: usesTouchId, usesFace: true, isLidClosed: isLidClosed, isFaceBlocked: isFaceBlocked)
                    XCTAssertEqual(rule.next(finger: false, passcode: false, face: true), .passcode)
                }
            }
        }
    }

    func testWithoutTheFaceCheckOneKeyIsEnough() {
        let rule = UnlockRule(usesTouchId: true, usesFace: false)
        XCTAssertEqual(rule.next(finger: true, passcode: false), .open)
        XCTAssertEqual(rule.next(finger: false, passcode: true), .open)
    }

    func testAKeyAndTheFaceOpen() {
        let rule = UnlockRule(usesTouchId: true, usesFace: true)
        for (finger, passcode) in [(true, false), (false, true)] {
            XCTAssertEqual(rule.next(finger: finger, passcode: passcode), .face)
            XCTAssertEqual(rule.next(finger: finger, passcode: passcode, face: true), .open)
        }
    }

    func testACoveredCameraNeedsBothKeys() {
        let rule = UnlockRule(usesTouchId: true, usesFace: true, isFaceBlocked: true)
        XCTAssertEqual(rule.next(finger: true, passcode: false), .passcode)
        XCTAssertEqual(rule.next(finger: false, passcode: true), .finger)
        XCTAssertEqual(rule.next(finger: true, passcode: true), .open)
    }

    func testACoveredCameraWithoutTouchIdLeavesThePasscode() {
        let rule = UnlockRule(usesTouchId: false, usesFace: true, isFaceBlocked: true)
        XCTAssertEqual(rule.next(finger: false, passcode: true), .open)
    }

    func testAClosedLidNeedsOneKey() {
        let rule = UnlockRule(usesTouchId: true, usesFace: true, isLidClosed: true)
        XCTAssertEqual(rule.next(finger: true, passcode: false), .open)
        XCTAssertEqual(rule.next(finger: false, passcode: true), .open)
    }
}
