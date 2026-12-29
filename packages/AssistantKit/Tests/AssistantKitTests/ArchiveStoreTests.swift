import ArchiveDatabase
@testable import AssistantKit
import XCTest

final class ArchiveStoreTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "")
    private let key = ArchiveStore.makeKey()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ArchiveStoreTests-" + UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func open(_ key: Data? = nil, keepDays: Int? = nil, now: Date? = nil) throws -> ArchiveStore {
        return try ArchiveStore(directory: directory, key: key ?? self.key, keepDays: keepDays, now: now ?? start)
    }

    private func message(_ number: Int32 = 1, account: Int64 = 1, chat: Int64 = 2, text: String = "first", media: [ArchivedMedia] = []) -> ArchivedMessage {
        return ArchivedMessage(id: .init(account: account, chat: chat, message: number), author: 5, authorName: "Ann", chatTitle: "Ann", isIncoming: true, sentAt: 100, text: text, media: media)
    }

    private func files() throws -> [String] {
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
    }

    func testEditedTwiceThenDeletedKeepsEveryVersionInOrder() throws {
        let store = try open()
        try store.save([message(text: "4 200 000")], as: .edited, now: start)
        XCTAssertNil(try store.deletion(of: message().id))
        try store.save([message(text: "4.2 mln")], as: .edited, now: start)
        try store.save([message(text: "cancelled")], as: .deleted, now: start)

        XCTAssertEqual(try store.versions(of: message().id).map(\.text), ["4 200 000", "4.2 mln", "cancelled"])
        XCTAssertEqual(try store.deletion(of: message().id), ArchiveStore.Deletion(noticedAt: 1_800_000_000, wasFoundMissing: false))
    }

    func testTheSameContentIsNotSavedTwice() throws {
        let store = try open()
        XCTAssertEqual(try store.save([message()], as: .deleted, now: start), 1)
        XCTAssertEqual(try store.save([message()], as: .missing, now: start.addingTimeInterval(5)), 0)
        XCTAssertEqual(try store.totals(), ArchiveStore.Totals(versions: 1, deletions: 1))
        XCTAssertEqual(try store.deletion(of: message().id), ArchiveStore.Deletion(noticedAt: 1_800_000_005, wasFoundMissing: true))
    }

    func testAccountsAndChatsAreKeptApart() throws {
        let store = try open()
        try store.save([message(account: 1), message(account: 2), message(chat: 3)], as: .deleted, now: start)
        XCTAssertEqual(try store.totals(), ArchiveStore.Totals(versions: 3, deletions: 3))
        XCTAssertEqual(try store.versions(of: message(account: 2).id).count, 1)
    }

    func testEveryFieldSurvivesReopening() throws {
        let full = ArchivedMessage(id: .init(account: .max, chat: .min, message: .max), thread: 7, album: -9, author: -5, authorName: "Aʼzam Ў", chatTitle: "Гуруҳ", isIncoming: false, sentAt: 100, editedAt: 200, text: "Oʻn 🙂\0 so'm\n'); DROP TABLE deletion; --", media: [.init(kind: .photo), .init(kind: .file, name: "шартнома.pdf")])
        try open().save([full], as: .deleted, now: start)
        XCTAssertEqual(try open().versions(of: full.id), [full])
        try open().save([message(text: "")], as: .edited, now: start)
        XCTAssertEqual(try open().versions(of: message().id), [message(text: "")])
    }

    func testOldRecordsAreRemovedOnOpeningAndOnceADayWhileRunning() throws {
        let day = 86_400.0
        try open().save([message(1)], as: .deleted, now: start)
        try open().save([message(2)], as: .deleted, now: start.addingTimeInterval(5 * day))

        let store = try open(keepDays: 7, now: start.addingTimeInterval(8 * day))
        XCTAssertEqual(try store.versions(of: message(1).id), [])
        XCTAssertNil(try store.deletion(of: message(1).id))
        XCTAssertEqual(try store.totals(), ArchiveStore.Totals(versions: 1, deletions: 1))

        try store.save([], as: .deleted, now: start.addingTimeInterval(13 * day))
        XCTAssertEqual(try store.totals(), ArchiveStore.Totals(versions: 0, deletions: 0))
    }

    func testTheTextOfALateDeletionLivesAsLongAsTheDeletion() throws {
        let day = 86_400.0
        try open().save([message()], as: .edited, now: start)
        try open().save([message()], as: .deleted, now: start.addingTimeInterval(300 * day))
        let store = try open(keepDays: 365, now: start.addingTimeInterval(400 * day))
        XCTAssertEqual(try store.versions(of: message().id).count, 1)
        XCTAssertNotNil(try store.deletion(of: message().id))
    }

    func testAFileWithANameIsNotSavedTwice() throws {
        let file = message(media: [.init(kind: .file, name: "a.pdf"), .init(kind: .photo)])
        for _ in 0 ..< 20 {
            try open().save([file], as: .deleted, now: start)
        }
        XCTAssertEqual(try open().totals().versions, 1)
    }

    func testADamagedFileIsKeptAsideAndSavingGoesOn() throws {
        try open().save((1 ... 500).map { message($0, text: String(repeating: "text", count: 50)) }, as: .deleted, now: start)
        let path = directory.appendingPathComponent("archive.db")
        var data = try Data(contentsOf: path)
        for index in data.count / 2 ..< data.count / 2 + 64 { data[index] ^= 0xff }
        try data.write(to: path)

        XCTAssertFalse(ArchiveStore.hasUnreadableFile(in: directory))
        let store = try open()
        XCTAssertTrue(ArchiveStore.hasUnreadableFile(in: directory))
        XCTAssertEqual(try store.save([message(1_000)], as: .deleted, now: start), 1)
        XCTAssertEqual(try store.totals().versions, 1)
        XCTAssertEqual(try files().filter { $0.hasPrefix("unreadable-") }.count, 1)

        _ = try open(keepDays: 7, now: start.addingTimeInterval(8 * 86_400))
        XCTAssertEqual(try files().filter { $0.hasPrefix("unreadable-") }, [])
    }

    func testWithoutALimitNothingIsRemoved() throws {
        try open().save([message()], as: .deleted, now: start)
        XCTAssertEqual(try open(now: start.addingTimeInterval(20 * 365 * 86_400)).totals().versions, 1)
    }

    func testTheFileShowsNeitherTextNorNames() throws {
        let store = try open()
        try store.save([message(text: "SECRETPRICE")], as: .deleted, now: start)
        for name in try files() {
            let data = try Data(contentsOf: directory.appendingPathComponent(name))
            for word in ["SECRETPRICE", "Ann", "message_version", "SQLite format"] {
                XCTAssertNil(data.range(of: Data(word.utf8)), name)
            }
        }
    }

    func testTheFormatDoesNotDependOnWhatTelegramSetsForItsOwnDatabase() throws {
        let telegram = try ArchiveDatabase(path: ":memory:", key: key)
        func setTelegramHeader(_ size: Int) throws {
            try telegram.run("PRAGMA cipher_default_plaintext_header_size = \(size)", with: [])
        }
        defer { try? setTelegramHeader(0) }

        try open().save([message(1)], as: .deleted, now: start)
        try setTelegramHeader(32)
        try open().save([message(2)], as: .deleted, now: start)
        XCTAssertEqual(try open().totals().versions, 2)
        try setTelegramHeader(0)
        XCTAssertEqual(try open().totals().versions, 2)
        XCTAssertEqual(try files().filter { $0.hasPrefix("unreadable-") }, [])
        XCTAssertNil(try Data(contentsOf: directory.appendingPathComponent("archive.db")).range(of: Data("SQLite format".utf8)))
    }

    func testAWrongKeyReadsNothingAndTheOldFileIsKeptAside() throws {
        try open().save([message()], as: .deleted, now: start)
        XCTAssertEqual(try open(ArchiveStore.makeKey()).totals(), ArchiveStore.Totals(versions: 0, deletions: 0))
        let aside = try XCTUnwrap(try files().first { $0.hasPrefix("unreadable-") && $0.hasSuffix(".db") })

        for name in try files() where name.hasPrefix("archive.db") {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
        try FileManager.default.moveItem(at: directory.appendingPathComponent(aside), to: directory.appendingPathComponent("archive.db"))
        XCTAssertEqual(try open().totals().versions, 1)
    }

    func testAKeyOfTheWrongLengthIsRefused() {
        XCTAssertThrowsError(try open(Data([1, 2, 3])))
        XCTAssertNotEqual(ArchiveStore.makeKey(), ArchiveStore.makeKey())
        XCTAssertEqual(ArchiveStore.makeKey().count, 32)
    }

    func testDeleteEverythingLeavesNoFile() throws {
        try open().save([message()], as: .deleted, now: start)
        let store = try open(ArchiveStore.makeKey())
        try store.deleteEverything()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertThrowsError(try store.save([message()], as: .deleted, now: start))
        XCTAssertEqual(try open().totals().versions, 0)
    }

    func testAThousandDeletionsAtOnce() throws {
        let store = try open()
        let began = Date()
        XCTAssertEqual(try store.save((1 ... 1_000).map { message($0, text: "text \($0)") }, as: .deleted, now: start), 1_000)
        print("1000 deletions saved in \(Int(Date().timeIntervalSince(began) * 1_000)) ms")
        XCTAssertEqual(try store.totals(), ArchiveStore.Totals(versions: 1_000, deletions: 1_000))
    }

    private func events(_ store: ArchiveStore, account: Int64 = 1, chat: Int64? = nil, after last: ArchiveEvent.Position? = nil, limit: Int = 100) throws -> [ArchiveEvent] {
        return try store.events(account: account, chat: chat, after: last, limit: limit)
    }

    func testEveryChangeIsOneEventNewestFirst() throws {
        let store = try open()
        try store.save([message(1, text: "4 200 000")], as: .edited, now: start)
        try store.save([message(2, text: "gone")], as: .missing, now: start.addingTimeInterval(1))
        try store.save([message(1, text: "4 800 000")], as: .deleted, now: start.addingTimeInterval(2))
        try store.save([message(3, account: 9, text: "other account")], as: .deleted, now: start)

        let found = try events(store)
        XCTAssertEqual(found.map(\.message.text), ["4 800 000", "gone", "4 200 000"])
        XCTAssertEqual(found.map(\.next?.text), [nil, nil, "4 800 000"])
        XCTAssertEqual(found.map(\.deletion?.wasFoundMissing), [false, true, nil])
        XCTAssertEqual(found.map(\.position.noticedAt), [1_800_000_002, 1_800_000_001, 1_800_000_000])
        XCTAssertEqual(found.first?.message, message(1, text: "4 800 000"))
    }

    func testPagesNeitherRepeatNorSkipAndAChatCanBeShownAlone() throws {
        let store = try open()
        try store.save((1 ... 25).map { message($0, chat: Int64($0 % 2)) }, as: .deleted, now: start)
        var seen = [Int32]()
        var last: ArchiveEvent.Position?
        repeat {
            let page = try events(store, after: last, limit: 10)
            seen += page.map(\.message.id.message)
            last = page.count == 10 ? page.last?.position : nil
        } while last != nil
        XCTAssertEqual(seen, (1 ... 25).reversed())
        XCTAssertEqual(try events(store, chat: 0).count, 12)
    }

    func testTheImportantMarkSurvivesReopening() throws {
        let store = try open()
        try store.save([message(1), message(2)], as: .deleted, now: start)
        try store.setImportant(true, version: XCTUnwrap(events(store).first).position.version)
        XCTAssertEqual(try events(open()).map(\.isImportant), [true, false])
        try store.setImportant(false, version: XCTUnwrap(events(store).first).position.version)
        XCTAssertEqual(try events(store).map(\.isImportant), [false, false])
    }

    func testAnArchiveOfTheFirstVersionGetsTheMark() throws {
        try open().save([message()], as: .deleted, now: start)
        let database = try ArchiveDatabase(path: directory.appendingPathComponent("archive.db").path, key: key)
        try database.run("ALTER TABLE message_version DROP COLUMN important", with: [])
        try database.run("DROP TABLE pause", with: [])
        database.close()

        let store = try open()
        XCTAssertEqual(try events(store).map(\.isImportant), [false])
        XCTAssertEqual(try store.pauses(), [])
        XCTAssertEqual(try files().filter { $0.hasPrefix("unreadable-") }, [])
    }

    func testOnlyLongPausesAreKept() throws {
        let store = try open()
        let found = try [0, 300, 900, 900 + 601, 5_000, 5_100].map { try store.noteRunning(now: start.addingTimeInterval($0)) }
        XCTAssertEqual(found, [false, false, false, true, true, false])
        let zero = Int64(start.timeIntervalSince1970)
        XCTAssertEqual(try open().pauses(), [.init(began: zero + 1_501, ended: zero + 5_000), .init(began: zero + 900, ended: zero + 1_501)])
    }

    func testAShorterTimeRemovesOldRecordsAtOnce() throws {
        let store = try open(keepDays: 365)
        try store.save([message(1)], as: .deleted, now: start)
        try store.save([message(2)], as: .deleted, now: start.addingTimeInterval(40 * 86_400))
        try store.keep(days: 30, now: start.addingTimeInterval(41 * 86_400))
        XCTAssertEqual(try events(store).map(\.message.id.message), [2])
    }

    func testReadingAndSearchingTenThousandRecords() throws {
        let store = try open()
        try store.save((1 ... 10_000).map { message($0, chat: Int64($0 % 40), text: "Narxi \($0) so'm, yetkazish bepul. Ertaga soat o'nda uchrashamiz.") }, as: .deleted, now: start)
        let began = Date()
        let search = ArchiveSearch("9999 yetkazish")
        var found = 0
        var read = 0
        var last: ArchiveEvent.Position?
        repeat {
            let page = try events(store, after: last, limit: 500)
            read += page.count
            found += page.filter(search.matches).count
            last = page.count == 500 ? page.last?.position : nil
        } while last != nil
        print("10000 records read and searched in \(Int(Date().timeIntervalSince(began) * 1_000)) ms")
        XCTAssertEqual(read, 10_000)
        XCTAssertEqual(found, 1)
    }
}
