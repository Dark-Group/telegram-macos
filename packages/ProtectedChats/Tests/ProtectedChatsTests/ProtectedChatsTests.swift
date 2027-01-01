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

    func testAChatHasOneLevelAtATime() {
        var settings = ProtectedChatsSettings()
        settings.set([5, 6], of: 1)
        settings.setLocked([6, 7, 7], of: 1)
        XCTAssertEqual(settings.chats(of: 1), [5])
        XCTAssertEqual(settings.locked(of: 1), [6, 7])
        settings.set([5, 7], of: 1)
        XCTAssertEqual(settings.chats(of: 1), [5, 7])
        XCTAssertEqual(settings.locked(of: 1), [6])
        settings.setLocked([5], of: 2)
        XCTAssertEqual(settings.chats(of: 1), [5, 7])
        XCTAssertEqual(settings.count, 2)
        XCTAssertEqual(settings.lockedCount, 2)
        settings.removeAll()
        XCTAssertEqual(settings, ProtectedChatsSettings())
    }

    func testSettingsOfAnOlderBuildAndWhatItDoesWithLockedChats() throws {
        struct OlderBuild: Codable {
            struct Account: Codable {
                var u: Int64
                var c: [Int64]
            }
            var o: Int32
            var m: Int32
            var a: [Account]
        }
        let old = try JSONDecoder().decode(ProtectedChatsSettings.self, from: Data(#"{"o":1,"m":1,"a":[{"u":3,"c":[4]}]}"#.utf8))
        XCTAssertEqual(old.chats(of: 3), [4])
        XCTAssertEqual(old.lockedCount, 0)
        var settings = old
        settings.setLocked([8], of: 3)
        let read = try JSONDecoder().decode(OlderBuild.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(read.a.first?.c, [4])
        let written = try JSONDecoder().decode(ProtectedChatsSettings.self, from: JSONEncoder().encode(read))
        XCTAssertEqual(written, old)
    }

    func testWhatKeepsAnOpenSession() {
        var session = session()
        XCTAssertFalse(session.isNeeded(insideSpace: false, onSettingsPage: false))
        XCTAssertTrue(session.isNeeded(insideSpace: true, onSettingsPage: false))
        XCTAssertTrue(session.isNeeded(insideSpace: false, onSettingsPage: true))
        session.showLockedChat()
        XCTAssertTrue(session.isNeeded(insideSpace: false, onSettingsPage: false))
        XCTAssertTrue(session.isOver(at: 1_300))
        session.close()
        XCTAssertFalse(session.isNeeded(insideSpace: true, onSettingsPage: true))
        session.showLockedChat()
        XCTAssertFalse(session.showsLockedChats)
        session.open(at: 2_000)
        XCTAssertFalse(session.isNeeded(insideSpace: false, onSettingsPage: false))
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
        settings.setLocked([.min, 12], of: .max)
        settings.setLocked([3], of: 4)
        XCTAssertEqual(try JSONDecoder().decode(ProtectedChatsSettings.self, from: JSONEncoder().encode(settings)), settings)
        let strange = try JSONDecoder().decode(ProtectedChatsSettings.self, from: Data(#"{"o":7,"m":600}"#.utf8))
        XCTAssertEqual(strange, ProtectedChatsSettings())
    }

    func testArchiveSwitchIsStoredAndCountsAsProtection() throws {
        var settings = ProtectedChatsSettings()
        XCTAssertFalse(settings.protectsSomething)
        settings.protectsArchive = true
        XCTAssertTrue(settings.protectsSomething)
        XCTAssertEqual(try JSONDecoder().decode(ProtectedChatsSettings.self, from: JSONEncoder().encode(settings)), settings)
        XCTAssertFalse(try JSONDecoder().decode(ProtectedChatsSettings.self, from: Data("{}".utf8)).protectsArchive)
        settings.removeAll()
        XCTAssertFalse(settings.protectsArchive)
        settings.setLocked([5], of: 1)
        XCTAssertTrue(settings.protectsSomething)
    }

    func testAChatThatLeavesTheArchiveStaysLockedUntilTheLockIsTakenOff() {
        var lock = ArchiveLock()
        lock.update(archived: [1, 2], stored: [])
        XCTAssertEqual(lock.left, [])
        lock.update(archived: [2], stored: [])
        XCTAssertEqual(lock.left, [1])
        XCTAssertEqual(lock.unstored, [1])
        lock.update(archived: [2], stored: [1])
        XCTAssertEqual(lock.left, [1])
        XCTAssertEqual(lock.unstored, [])
        lock.update(archived: [2], stored: [])
        XCTAssertEqual(lock.left, [])
        lock.update(archived: [], stored: [])
        XCTAssertEqual(lock.left, [2])
        lock.update(archived: [2], stored: [])
        XCTAssertEqual(lock.left, [])
        XCTAssertEqual(lock.archived, [2])
    }

    func testAChatThatWasLockedOnItsOwnIsNotStoredTwice() {
        var lock = ArchiveLock()
        lock.update(archived: [1], stored: [1])
        lock.update(archived: [], stored: [1])
        XCTAssertEqual(lock.left, [1])
        XCTAssertEqual(lock.unstored, [])
        lock.update(archived: [], stored: [])
        XCTAssertEqual(lock.left, [])
    }

    func testFileOfTheSpace() {
        let chats: [Int64] = [0, 1, -1, .max, .min, 777_000]
        XCTAssertEqual(ProtectedChatsFile.chats(ProtectedChatsFile.data(chats)), chats)
        XCTAssertEqual(ProtectedChatsFile.data([1]), Data([1, 0, 0, 0, 0, 0, 0, 0]))
        XCTAssertNil(ProtectedChatsFile.chats(Data([1, 2, 3])))
        XCTAssertEqual(ProtectedChatsFile.chats(Data()), [])
    }
}
