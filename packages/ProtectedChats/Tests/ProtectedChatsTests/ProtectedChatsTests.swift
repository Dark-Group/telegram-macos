import XCTest
@testable import ProtectedChats

final class ProtectedChatsTests: XCTestCase {
    private func session(minutes: Double = 5) -> ProtectedSession {
        var session = ProtectedSession(limit: minutes * 60)
        session.open(at: 1_000)
        return session
    }

    func testClosedUntilOpened() {
        var session = ProtectedSession(limit: 300)
        XCTAssertFalse(session.isOpen)
        XCTAssertFalse(session.isOver(at: 0))
        XCTAssertFalse(session.use(at: 1))
        XCTAssertFalse(session.isOpen)
    }

    func testEndsAfterTheChosenTimeWithoutInput() {
        for minutes in ProtectedChatsSettings.times.map(Double.init) {
            let session = session(minutes: minutes)
            XCTAssertFalse(session.isOver(at: 1_000 + minutes * 60 - 1))
            XCTAssertTrue(session.isOver(at: 1_000 + minutes * 60))
        }
    }

    func testInputStartsTheTimeAgain() {
        var session = session()
        XCTAssertTrue(session.use(at: 1_299))
        XCTAssertFalse(session.isOver(at: 1_598))
        XCTAssertTrue(session.isOver(at: 1_599))
    }

    func testInputThatComesTooLateDoesNotKeepItOpen() {
        var session = session()
        XCTAssertFalse(session.use(at: 1_300))
        XCTAssertTrue(session.isOver(at: 1_300))
    }

    func testClosesAtOnce() {
        var session = session()
        session.close()
        XCTAssertFalse(session.isOpen)
        XCTAssertFalse(session.use(at: 1_001))
        XCTAssertEqual(session, ProtectedSession(limit: 300))
    }

    func testShorterTimeCountsForAnOpenSession() {
        var session = session(minutes: 15)
        session.limit = 60
        XCTAssertTrue(session.isOver(at: 1_060))
    }

    func testClockThatWentBackEndsIt() {
        XCTAssertTrue(session().isOver(at: 999))
    }

    func testListPerAccount() {
        var settings = ProtectedChatsSettings()
        settings.set([5, 6, 5], of: 1)
        settings.set([7], of: 2)
        XCTAssertEqual(settings.chats(of: 1), [5, 6])
        XCTAssertEqual(settings.chats(of: 2), [7])
        XCTAssertEqual(settings.chats(of: 3), [])
        XCTAssertEqual(settings.count, 3)
        settings.set([], of: 1)
        XCTAssertEqual(settings.accountIds, [2])
    }

    func testOnlyKnownTimes() {
        var settings = ProtectedChatsSettings()
        XCTAssertEqual(settings.minutes, 5)
        XCTAssertFalse(settings.setMinutes(600))
        XCTAssertTrue(settings.setMinutes(1))
        XCTAssertEqual(settings.minutes, 1)
    }

    func testRoundTripAndDamagedValues() throws {
        var settings = ProtectedChatsSettings()
        settings.isOn = true
        settings.setMinutes(15)
        settings.set([.max, -9, 1 << 40], of: .max)
        XCTAssertEqual(try JSONDecoder().decode(ProtectedChatsSettings.self, from: JSONEncoder().encode(settings)), settings)
        let strange = try JSONDecoder().decode(ProtectedChatsSettings.self, from: Data(#"{"o":7,"m":600}"#.utf8))
        XCTAssertEqual(strange, ProtectedChatsSettings())
    }

    func testFileOfTheSpace() {
        let chats: [Int64] = [0, 1, -1, .max, .min, 777_000]
        XCTAssertEqual(ProtectedChatsFile.chats(ProtectedChatsFile.data(chats)), chats)
        XCTAssertEqual(ProtectedChatsFile.data([1]), Data([1, 0, 0, 0, 0, 0, 0, 0]))
        XCTAssertNil(ProtectedChatsFile.chats(Data([1, 2, 3])))
        XCTAssertEqual(ProtectedChatsFile.chats(Data()), [])
    }
}
