import XCTest
@testable import ProtectedChats

final class QuietChatsTests: XCTestCase {
    private func settings() -> QuietChatsSettings {
        var settings = QuietChatsSettings()
        settings.isOn = true
        settings.set([5, 6, 5], to: .readsItself, account: 1)
        settings.set([7], to: .showsNothing, account: 1)
        settings.set([5], to: .showsNothing, account: 2)
        return settings
    }

    func testOffAndEmptyAtFirst() {
        let settings = QuietChatsSettings()
        XCTAssertFalse(settings.isOn)
        XCTAssertFalse(settings.hasChats(.readsItself))
        XCTAssertNil(settings.level(of: 5, account: 1))
    }

    func testOneLevelPerChatAndAccount() {
        var settings = settings()
        XCTAssertEqual(settings.chats(of: 1, .readsItself), [5, 6])
        XCTAssertEqual(settings.level(of: 5, account: 1), .readsItself)
        XCTAssertEqual(settings.level(of: 5, account: 2), .showsNothing)
        settings.set([5], to: .showsNothing, account: 1)
        XCTAssertEqual(settings.chats(of: 1, .readsItself), [6])
        XCTAssertEqual(settings.chats(of: 1, .showsNothing), [7, 5])
        settings.set([5, 6, 7], to: nil, account: 1)
        XCTAssertFalse(settings.hasChats(.readsItself))
        XCTAssertEqual(settings.chats(of: 2, .showsNothing), [5])
    }

    func testSwitchedOffKeepsTheListsButNothingIsQuiet() {
        var settings = settings()
        settings.isOn = false
        XCTAssertEqual(settings.chats(of: 1, .readsItself), [])
        XCTAssertNil(settings.level(of: 7, account: 1))
        XCTAssertEqual(settings.chosen(of: 1, .readsItself), [5, 6])
        XCTAssertTrue(settings.hasChats(.showsNothing))
    }

    func testStoredAndReadAgain() throws {
        var settings = settings()
        settings.showsArchiveTab = true
        XCTAssertEqual(try JSONDecoder().decode(QuietChatsSettings.self, from: JSONEncoder().encode(settings)), settings)
        XCTAssertEqual(try JSONDecoder().decode(QuietChatsSettings.self, from: Data("{}".utf8)), QuietChatsSettings())
    }

    func testAGroupThatBecameASupergroupKeepsItsLevel() {
        var settings = settings()
        settings.replace(6, with: 60, account: 1)
        XCTAssertEqual(settings.chats(of: 1, .readsItself), [5, 60])
        settings.replace(60, with: 7, account: 1)
        XCTAssertEqual(settings.chats(of: 1, .readsItself), [5])
        XCTAssertEqual(settings.chats(of: 1, .showsNothing), [7])
        settings.replace(7, with: nil, account: 1)
        XCTAssertEqual(settings.chats(of: 1, .showsNothing), [])
        settings.replace(99, with: 100, account: 1)
        XCTAssertNil(settings.level(of: 100, account: 1))
    }

    func testReadsToTheTopWithoutAMention() {
        XCTAssertEqual(QuietRead.target(read: 10, top: 20, mention: nil, gaps: []), 20)
        XCTAssertNil(QuietRead.target(read: 20, top: 20, mention: nil, gaps: []))
        XCTAssertNil(QuietRead.target(read: 21, top: 20, mention: nil, gaps: []))
    }

    func testStopsBeforeTheFirstMention() {
        XCTAssertEqual(QuietRead.target(read: 10, top: 20, mention: 15, gaps: []), 14)
        XCTAssertNil(QuietRead.target(read: 10, top: 20, mention: 11, gaps: []))
        XCTAssertEqual(QuietRead.target(read: 10, top: 20, mention: 20, gaps: []), 19)
    }

    func testAMentionThatWasPassedDoesNotStopTheReading() {
        XCTAssertEqual(QuietRead.target(read: 10, top: 20, mention: 9, gaps: []), 20)
        XCTAssertEqual(QuietRead.target(read: 10, top: 20, mention: 10, gaps: [1 ... 10]), 20)
    }

    func testStopsWhereAMentionCanBe() {
        XCTAssertNil(QuietRead.target(read: 10, top: 20, mention: nil, gaps: [1 ... 20]))
        XCTAssertEqual(QuietRead.target(read: 10, top: 20, mention: 18, gaps: [14 ... 16]), 13)
        XCTAssertEqual(QuietRead.target(read: 10, top: 20, mention: 12, gaps: [14 ... 16]), 11)
    }

    func testPassesKeepTheirDistance() {
        XCTAssertEqual(QuietRead.wait(now: 100, last: nil, first: 2, pause: 10), 2)
        XCTAssertEqual(QuietRead.wait(now: 101, last: 100, first: 2, pause: 10), 9)
        XCTAssertEqual(QuietRead.wait(now: 109, last: 100, first: 2, pause: 10), 2)
        XCTAssertEqual(QuietRead.wait(now: 500, last: 100, first: 2, pause: 10), 2)
        XCTAssertEqual(QuietRead.wait(now: 50, last: 100, first: 2, pause: 10), 2)
    }
}
