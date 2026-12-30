import AssistantKit
import XCTest

final class ServerClockTests: XCTestCase {
    private let right = 1_800_000_000.0
    private let year = 365 * 86_400.0

    private func clock(_ readings: [(time: Double, moment: Double)]) -> ServerClock {
        return readings.reduce(into: ServerClock()) { $0.read($1.time, at: $1.moment) }
    }

    func testOneReadingIsNotEnough() {
        XCTAssertNil(ServerClock().time(at: 0))
        XCTAssertNil(clock([(right, 100)]).time(at: 1_000_000))
    }

    func testTwoReadingsThatAgreeGiveTheTimeForTheWholeLaunch() {
        let clock = clock([(right, 100), (right + 300, 400)])
        XCTAssertEqual(clock.time(at: 400), Int64(right) + 300)
        XCTAssertEqual(clock.time(at: 100 + 40 * 86_400), Int64(right) + 40 * 86_400)
    }

    func testAReconnectionAfterSomeSecondsConfirmsNothing() {
        XCTAssertNil(clock([(right + year, 100), (right + year + 5, 105), (right + year + 299, 399)]).time(at: 400))
        XCTAssertEqual(clock([(right, 100), (right + 5, 105), (right + 300, 400)]).time(at: 400), Int64(right) + 300)
    }

    func testAClockThatIsSetWhileTelegramConnectsIsNoticed() {
        for wrong in [right + year, right - year, right + 120] {
            var clock = clock([(wrong, 100), (right + 300, 400)])
            XCTAssertNil(clock.time(at: 400), "the first reading was \(wrong)")
            clock.read(right + 600, at: 700)
            XCTAssertEqual(clock.time(at: 700), Int64(right) + 600)
        }
    }

    func testAConfirmedTimeNoLongerChanges() {
        XCTAssertEqual(clock([(right, 100), (right + 300, 400), (right + year, 700), (right + year + 300, 1_000)]).time(at: 1_000), Int64(right) + 900)
    }

    func testReadingsWithoutAValueAreIgnored() {
        XCTAssertEqual(clock([(0, 50), (.nan, 60), (right, 100), (.infinity, 200), (-5, 300), (right + 300, 400)]).time(at: 400), Int64(right) + 300)
    }
}
