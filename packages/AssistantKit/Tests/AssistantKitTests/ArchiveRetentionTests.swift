@testable import AssistantKit
import XCTest

final class ArchiveRetentionTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "")
    private let key = ArchiveStore.makeKey()
    private let start: Int64 = 1_800_000_000
    private let day: Int64 = 86_400
    private let year: Int64 = 365 * 86_400

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ArchiveRetentionTests-" + UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func open(keepDays: Int? = 365, mac time: Int64? = nil, key: Data? = nil) throws -> ArchiveStore {
        return try ArchiveStore(directory: directory, key: key ?? self.key, keepDays: keepDays, now: date(time ?? start))
    }

    private func date(_ time: Int64) -> Date {
        return Date(timeIntervalSince1970: TimeInterval(time))
    }

    private func id(_ number: Int32 = 1) -> ArchivedMessage.ID {
        return .init(account: 1, chat: 2, message: number)
    }

    private func save(_ store: ArchiveStore, _ number: Int32 = 1, as change: ArchiveChange = .deleted, mac time: Int64) throws {
        let message = ArchivedMessage(id: id(number), authorName: "Ann", chatTitle: "Ann", isIncoming: true, sentAt: Int32(start - 100), text: "text \(number)", media: [.init(kind: .photo, id: "photo \(number)")])
        try store.save([message], photos: [id(number): [.init(place: 0, width: 1, height: 1, isSmall: false) { Data([1]) }]], as: change, now: date(time))
    }

    private func warn(_ store: ArchiveStore, mac time: Int64) throws {
        _ = try store.show([RiskWarning(rule: .cardChanged, message: 1, sentAt: 100, changedAt: 100, source: 1, fact: .pressure)], account: 1, chat: 2, now: date(time))
    }

    private func names(_ prefix: String) throws -> [String] {
        return try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix(prefix) }
    }

    func testTheClockOfTheMacDeletesNothing() throws {
        try save(try open(), mac: start)
        for time in [start + year + 40 * day, start + 20 * year, start - year - 40 * day] {
            let store = try open(mac: time)
            try store.noteRunning(now: date(time))
            try save(store, 2, mac: time)
            try store.keep(days: 30)
            try store.removeExcludedChats()
            XCTAssertEqual(try store.totals(), .init(versions: 2, deletions: 2, photos: 2), "no connection, the clock shows \(time)")
            try store.removeOld(serverTime: start + day)
            XCTAssertEqual(try store.totals(), .init(versions: 2, deletions: 2, photos: 2), "connected, the clock shows \(time)")
        }
    }

    func testARecordLivesTheWholeTermWhateverTheClockShowedWhenItWasSaved() throws {
        for time in [start, start + year + 40 * day, start - year - 40 * day, 0] {
            let store = try open()
            try save(store, mac: time)
            try store.removeOld(serverTime: start)
            for moment in [start + year - 1, start + year] {
                let store = try open()
                try store.removeOld(serverTime: moment)
                XCTAssertEqual(try store.totals(), .init(versions: 1, deletions: 1, photos: 1), "saved at \(time), looked at \(moment)")
                XCTAssertEqual(try store.deletion(of: id())?.noticedAt, time, "the date that is shown does not change")
            }
            let later = try open()
            try later.removeOld(serverTime: start + year + 1)
            XCTAssertEqual(try later.totals(), .init(versions: 0, deletions: 0, photos: 0), "saved at \(time)")
            XCTAssertNil(try later.deletion(of: id()))
        }
    }

    func testWithoutAConnectionTheTermWaitsAndThenEnds() throws {
        let store = try open(keepDays: 30)
        try save(store, 1, mac: start)
        try store.removeOld(serverTime: start)
        for days in 1 ... 100 as ClosedRange<Int64> { try store.noteRunning(now: date(start + days * day)) }
        try save(store, 2, mac: start + 100 * day)
        XCTAssertEqual(try store.totals().versions, 2)
        try store.removeOld(serverTime: start + 100 * day)
        XCTAssertEqual(try store.versions(of: id(1)), [])
        XCTAssertEqual(try store.versions(of: id(2)).count, 1)
    }

    func testTheCleanUpRunsOnceADay() throws {
        let store = try open(keepDays: 30)
        try save(store, mac: start)
        try store.removeOld(serverTime: start)
        try store.removeOld(serverTime: start + 30 * day)
        try store.removeOld(serverTime: start + 31 * day - 1)
        XCTAssertEqual(try store.totals().versions, 1)
        try store.removeOld(serverTime: start + 31 * day)
        XCTAssertEqual(try store.totals().versions, 0)
    }

    func testAShorterTermAppliesAtOnce() throws {
        let store = try open()
        try save(store, 1, mac: start)
        try store.removeOld(serverTime: start)
        try save(store, 2, mac: start)
        try store.removeOld(serverTime: start + 40 * day)
        try store.keep(days: 30)
        XCTAssertEqual(try store.totals().versions, 2, "not without the time of the server")
        try store.removeOld(serverTime: start + 40 * day)
        XCTAssertEqual(try store.versions(of: id(1)), [])
        XCTAssertEqual(try store.versions(of: id(2)).count, 1)
    }

    func testALateDeletionBeginsTheTermAgain() throws {
        let store = try open()
        try save(store, as: .edited, mac: start)
        try store.removeOld(serverTime: start)
        try save(store, as: .deleted, mac: start - year)
        try store.removeOld(serverTime: start + 300 * day)
        try store.removeOld(serverTime: start + 300 * day + year)
        XCTAssertEqual(try store.totals(), .init(versions: 1, deletions: 1, photos: 1))
        try store.removeOld(serverTime: start + 301 * day + year)
        XCTAssertEqual(try store.totals(), .init(versions: 0, deletions: 0, photos: 0))
    }

    func testWarningsAndPausesFollowTheSameRule() throws {
        let store = try open()
        let behind = start - 2 * year
        try warn(store, mac: behind)
        try store.noteRunning(now: date(behind - 10 * day))
        try store.removeOld(serverTime: start - 10 * day)
        try store.noteRunning(now: date(behind))
        try store.removeOld(serverTime: start)
        try store.removeOld(serverTime: start + year - 10 * day)
        XCTAssertEqual(try store.riskCounts()[.cardChanged]?.shown, 1)
        XCTAssertEqual(try store.pauses().count, 1)
        try store.removeOld(serverTime: start + year)
        XCTAssertEqual(try store.riskCounts(), [:])
        XCTAssertEqual(try store.pauses().count, 1, "its term began when it ended")
        try store.removeOld(serverTime: start + year + day)
        XCTAssertEqual(try store.pauses().count, 0)
        XCTAssertEqual(try store.database.run("SELECT began FROM pause WHERE ended IS NULL", with: []).count, 1, "the running one stays")
    }

    func testAReminderSetWhileTheClockWasBehindIsNotLost() throws {
        let store = try open()
        let behind = start - 2 * year
        try store.add(AssistantReminder(message: id(), note: "behind", dueAt: behind + 3_600, createdAt: behind))
        try store.add(AssistantReminder(message: id(), note: "far", dueAt: start + 3 * year, createdAt: start))
        try store.removeOld(serverTime: start)
        XCTAssertEqual(try store.reminders().map(\.note), ["behind", "far"])
        try store.postpone(reminder: XCTUnwrap(store.reminders().first).id, to: behind + 7_200)
        try store.removeOld(serverTime: start + year + day)
        XCTAssertEqual(try store.reminders().map(\.note), ["behind", "far"], "postponed, so its term began again")
        try store.removeOld(serverTime: start + 2 * year + 2 * day)
        XCTAssertEqual(try store.reminders().map(\.note), ["far"])
    }

    func testAReminderThatIsStillToComeStaysWhileTheClockIsBehind() throws {
        let store = try open(keepDays: 30)
        let behind = start - 40 * day
        try store.add(AssistantReminder(message: id(), note: "in 35 days", dueAt: behind + 35 * day, createdAt: behind))
        try store.removeOld(serverTime: start)
        try store.removeOld(serverTime: start + 65 * day)
        XCTAssertEqual(try store.reminders().count, 1)
        try store.removeOld(serverTime: start + 66 * day)
        XCTAssertEqual(try store.reminders().count, 0, "a whole term after it was due")
    }

    func testAFileThatCannotBeRemovedDoesNotStopTheCleanUp() throws {
        let store = try open(keepDays: 30)
        let name = directory.appendingPathComponent("unreadable-1-locked.db").path
        XCTAssertTrue(FileManager.default.createFile(atPath: name, contents: Data([1])))
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: name)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: name) }
        try store.removeOld(serverTime: start)
        try store.removeOld(serverTime: start + 31 * day)
        XCTAssertEqual(try names("unreadable-").count, 1)
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: name)
        try store.removeOld(serverTime: start + 32 * day)
        XCTAssertEqual(try names("unreadable-").count, 0)
    }

    func testAnArchiveThatWasSetAsideStaysForTheWholeTerm() throws {
        try save(try open(), mac: start)
        for time in [start - 2 * year, start + 2 * year] {
            let store = try open(mac: time, key: ArchiveStore.makeKey())
            XCTAssertFalse(try names("unreadable-").isEmpty)
            let before = try names("unreadable-").sorted()
            for moment in [start, start + year] {
                try store.removeOld(serverTime: moment)
                XCTAssertEqual(try names("unreadable-").sorted(), before, "set aside at \(time), looked at \(moment)")
            }
            try store.removeOld(serverTime: start + year + day)
            XCTAssertEqual(try names("unreadable-"), [])
            XCTAssertEqual(try store.database.run("SELECT name FROM set_aside", with: []).count, 0)
        }
    }

    func testAnArchiveOfTheEarlierBuildOpensAndItsTermBegins() throws {
        var store: ArchiveStore? = try open()
        try save(XCTUnwrap(store), mac: start - 2 * year)
        try warn(XCTUnwrap(store), mac: start - 2 * year)
        try store?.add(AssistantReminder(message: id(), note: "old", dueAt: start - 2 * year))
        for table in ["message_version", "pause", "warning", "reminder"] { try store?.database.run("ALTER TABLE \(table) DROP COLUMN counted_from", with: []) }
        try store?.database.run("DROP TABLE set_aside", with: [])
        store = nil

        for _ in 0 ..< 2 {
            let opened = try open()
            try opened.removeOld(serverTime: start)
            XCTAssertEqual(try opened.totals(), .init(versions: 1, deletions: 1, photos: 1))
            XCTAssertEqual(try opened.riskCounts()[.cardChanged]?.shown, 1)
            XCTAssertEqual(try opened.reminders().map(\.note), ["old"])
        }
        XCTAssertEqual(try names("unreadable-"), [])
        let later = try open()
        try later.removeOld(serverTime: start + year + 1)
        XCTAssertEqual(try later.totals(), .init(versions: 0, deletions: 0, photos: 0))
        XCTAssertEqual(try later.reminders(), [])
    }
}
