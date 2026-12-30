import ArchiveDatabase
@testable import AssistantKit
import XCTest

final class ArchivePhotoTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "")
    private let key = ArchiveStore.makeKey()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day = 86_400.0
    private var photosFolder: URL { directory.appendingPathComponent("photos") }

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ArchivePhotoTests-" + UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func open(_ key: Data? = nil, keepDays: Int? = nil, mostPhotoBytes: Int64 = ArchiveStore.mostPhotoBytes, now: Date? = nil) throws -> ArchiveStore {
        return try ArchiveStore(directory: directory, key: key ?? self.key, keepDays: keepDays, mostPhotoBytes: mostPhotoBytes, now: now ?? start)
    }

    private func message(_ number: Int32 = 1, text: String = "", photo: String = "photo 1") -> ArchivedMessage {
        return ArchivedMessage(id: .init(account: 1, chat: 2, message: number), isIncoming: true, sentAt: 100, text: text, media: [.init(kind: .photo, id: photo)])
    }

    private func picture(_ text: String, small: Bool = false, place: Int = 0) -> ArchivePhotoSource {
        return ArchivePhotoSource(place: place, width: 640, height: 480, isSmall: small) { Data(text.utf8) }
    }

    private func save(_ store: ArchiveStore, _ message: ArchivedMessage, _ sources: [ArchivePhotoSource], as change: ArchiveChange = .deleted, now: Date? = nil) throws {
        try store.save([message], photos: [message.id: sources], as: change, now: now ?? start)
    }

    private func shown(_ store: ArchiveStore) throws -> [String?] {
        return try store.events(account: 1, chat: nil, after: nil, limit: 100).map { event in
            event.message.media.first?.photo.flatMap { store.photo($0.file) }.map { String(decoding: $0, as: UTF8.self) }
        }
    }

    private func files() -> [String] {
        return (try? FileManager.default.contentsOfDirectory(atPath: photosFolder.path)) ?? []
    }

    func testAPhotoIsReadAfterReopeningAndNothingReadableIsOnTheDisk() throws {
        try save(try open(), message(), [picture("SECRETPICTURE")])
        let store = try open()
        XCTAssertEqual(try shown(store), ["SECRETPICTURE"])
        let photo = try XCTUnwrap(try store.events(account: 1, chat: 2, after: nil, limit: 1).first?.message.media.first?.photo)
        XCTAssertEqual([photo.width, photo.height], [640, 480])
        XCTAssertFalse(photo.isSmall)
        for case let file as URL in try XCTUnwrap(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)) where !file.hasDirectoryPath {
            XCTAssertNil(try Data(contentsOf: file).range(of: Data("SECRETPICTURE".utf8)), file.lastPathComponent)
        }
    }

    func testAnotherKeyOrAnotherNameReadsNothing() throws {
        let store = try open()
        try save(store, message(1), [picture("one")])
        try save(store, message(2), [picture("two")])
        let names = files()
        XCTAssertEqual(names.count, 2)
        XCTAssertNil(ArchivePhotoFiles(archive: directory, key: ArchiveStore.makeKey()).read(names[0]))
        XCTAssertNotNil(store.photo(names[0]))
        try FileManager.default.removeItem(at: photosFolder.appendingPathComponent(names[0]))
        try FileManager.default.copyItem(at: photosFolder.appendingPathComponent(names[1]), to: photosFolder.appendingPathComponent(names[0]))
        XCTAssertNil(store.photo(names[0]), "a file put under another name")
        XCTAssertNil(store.photo("../archive.db"))
    }

    func testPhotosLeaveWithTheirRecord() throws {
        let store = try open(keepDays: 7)
        try save(store, message(1), [picture("old")])
        try store.removeOld(serverTime: Int64(start.timeIntervalSince1970))
        try save(store, message(2), [picture("new")])
        try store.removeOld(serverTime: Int64(start.addingTimeInterval(5 * day).timeIntervalSince1970))
        try store.removeOld(serverTime: Int64(start.addingTimeInterval(8 * day).timeIntervalSince1970))
        XCTAssertEqual(try shown(store), ["new"])
        XCTAssertEqual(files().count, 1)
        try store.keep(days: 1)
        try store.removeOld(serverTime: Int64(start.addingTimeInterval(8 * day).timeIntervalSince1970))
        XCTAssertEqual(files(), [])
        XCTAssertEqual(try store.totals().photos, 0)
    }

    func testOneRecordCanBeRemovedWithItsPhotos() throws {
        let store = try open()
        try save(store, message(1, text: "a", photo: "A"), [picture("first")], as: .edited)
        try save(store, message(1, text: "a", photo: "B"), [picture("second")], now: start.addingTimeInterval(1))
        try save(store, message(2), [picture("other")], now: start.addingTimeInterval(2))
        XCTAssertEqual(try store.events(account: 1, chat: 2, message: 1, after: nil, limit: 10).count, 2)
        try store.remove(message(1).id)
        XCTAssertEqual(try shown(store), ["other"])
        XCTAssertEqual(files().count, 1)
        XCTAssertNil(try store.deletion(of: message(1).id))
        XCTAssertEqual(try store.chats(), [2])
    }

    func testDeleteEverythingRemovesThePhotos() throws {
        let store = try open()
        try save(store, message(), [picture("one")])
        try store.deleteEverything()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testAFileWithoutARecordIsRemovedOnOpening() throws {
        try save(try open(), message(), [picture("one")])
        let lost = try ArchivePhotoFiles(archive: directory, key: key).write(Data("the app stopped here".utf8))
        XCTAssertEqual(files().count, 2)
        let store = try open()
        XCTAssertFalse(files().contains(lost))
        XCTAssertEqual(try shown(store), ["one"])
    }

    func testAPhotoThatCannotBeStoredLosesNoTextAndLeavesNoFile() throws {
        let store = try open()
        let other = try ArchiveDatabase(path: directory.appendingPathComponent("archive.db").path, key: key)
        try other.run("CREATE TRIGGER stop BEFORE INSERT ON photo WHEN (SELECT count(*) FROM photo) > 0 BEGIN SELECT RAISE(ABORT, 'stop'); END", with: [])
        other.close()
        XCTAssertEqual(try store.save([message(1, text: "a"), message(2, text: "b"), message(3, text: "c")], photos: [message(1).id: [picture("one")], message(2).id: [picture("two")]], as: .deleted, now: start), 3)
        XCTAssertEqual(try store.totals(), ArchiveStore.Totals(versions: 3, deletions: 3, photos: 1))
        XCTAssertEqual(files().count, 1)
    }

    func testAPhotoThatCannotBeReadDoesNotLoseTheText() throws {
        let store = try open()
        try save(store, message(text: "the price"), [ArchivePhotoSource(place: 0, width: 1, height: 1, isSmall: false) { nil }])
        XCTAssertEqual(try store.versions(of: message().id).map(\.text), ["the price"])
        XCTAssertEqual(try shown(store), [nil])
        XCTAssertTrue(FileManager.default.createFile(atPath: photosFolder.path, contents: nil))
        try save(store, message(2, text: "no folder"), [picture("two")])
        XCTAssertEqual(try store.versions(of: message(2).id).map(\.text), ["no folder"])
    }

    func testTheOldestPhotosGoWhenThereIsNoRoomAndTheTextsStay() throws {
        let store = try open(mostPhotoBytes: 100)
        for number in 1 ... 5 {
            try save(store, message(Int32(number), text: "text \(number)"), [picture(String(repeating: "\(number)", count: 40))], now: start.addingTimeInterval(Double(number)))
        }
        XCTAssertEqual(try shown(store).map { $0?.first }, ["5", "4", nil, nil, nil])
        XCTAssertEqual(files().count, 2)
        XCTAssertEqual(try store.totals().versions, 5)
    }

    func testAPhotoReplacedWithTheSameCaptionAndThenDeletedKeepsBoth() throws {
        let store = try open()
        try save(store, message(text: "price", photo: "photo 1"), [picture("first")], as: .edited)
        try save(store, message(text: "price", photo: "photo 2"), [picture("second")], now: start.addingTimeInterval(1))
        XCTAssertEqual(try shown(store), ["second", "first"])
        let replaced = try XCTUnwrap(try store.events(account: 1, chat: nil, after: nil, limit: 10).last)
        XCTAssertEqual(replaced.next?.media.first?.photo.flatMap { store.photo($0.file) }, Data("second".utf8))
    }

    func testAPhotoSavedWithALaterVersionIsShownForTheEarlierOne() throws {
        let store = try open()
        try save(store, message(text: "a", photo: "A"), [picture("first")], as: .edited)
        try save(store, message(text: "b", photo: "B"), [], as: .edited, now: start.addingTimeInterval(1))
        try save(store, message(text: "c", photo: "B"), [picture("second")], now: start.addingTimeInterval(2))
        let events = try store.events(account: 1, chat: nil, after: nil, limit: 10)
        XCTAssertEqual(events.map(\.message.text), ["c", "b", "a"])
        XCTAssertEqual(events[2].next?.media.first?.photo.flatMap { store.photo($0.file) }, Data("second".utf8))
        XCTAssertNil(events[1].message.media.first?.photo, "this row is about the caption")
    }

    func testAPhotoWhoseFileIsGoneCountsAsNotSaved() throws {
        let store = try open()
        try save(store, message(), [picture("one")])
        try FileManager.default.removeItem(at: photosFolder.appendingPathComponent(files()[0]))
        XCTAssertNil(try store.events(account: 1, chat: nil, after: nil, limit: 1).first?.message.media.first?.photo)
    }

    func testTheLimitHoldsWhileOneBatchIsSaved() throws {
        let store = try open(mostPhotoBytes: 1_000)
        let messages = (1 ... 20).map { message(Int32($0)) }
        var most = 0
        let photos = Dictionary(uniqueKeysWithValues: messages.map { message in
            (message.id, [ArchivePhotoSource(place: 0, width: 1, height: 1, isSmall: false) {
                most = max(most, self.files().count)
                return Data(count: 300)
            }])
        })
        try store.save(messages, photos: photos, as: .deleted, now: start)
        XCTAssertLessThanOrEqual(most, 3)
        XCTAssertEqual(files().count, 3)
    }

    func testABetterCopyReplacesASmallOneAndNeverTheOtherWay() throws {
        let store = try open()
        try save(store, message(), [picture("small", small: true)], as: .missing)
        try save(store, message(), [picture("full")])
        XCTAssertEqual(try shown(store), ["full"])
        try save(store, message(), [picture("small", small: true)])
        XCTAssertEqual(try shown(store), ["full"])
        XCTAssertEqual(files().count, 1)
        XCTAssertEqual(try store.totals().versions, 1)
    }

    func testARecordFromBeforeThePhotosIsTheSameMessage() throws {
        let store = try open()
        let old = ArchivedMessage(id: message().id, isIncoming: true, sentAt: 100, text: "", media: [.init(kind: .photo)])
        try store.save([old], as: .deleted, now: start)
        XCTAssertEqual(try shown(store), [nil])
        let event = try XCTUnwrap(try store.events(account: 1, chat: nil, after: nil, limit: 1).first)
        XCTAssertNil(event.outcome(stored: .init(text: "", media: [.init(kind: .photo, id: "photo 1")])), "it came back")
        XCTAssertEqual(event.outcome(stored: nil), .deleted)
    }

    func testAnArchiveOfTheEarlierVersionOpensAndTakesPhotos() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = try ArchiveDatabase(path: directory.appendingPathComponent("archive.db").path, key: key)
        for sql in [
            "PRAGMA journal_mode = WAL",
            "CREATE TABLE message_version (id INTEGER PRIMARY KEY, account INTEGER NOT NULL, chat INTEGER NOT NULL, message INTEGER NOT NULL, thread INTEGER, album INTEGER, author INTEGER, author_name TEXT NOT NULL, chat_title TEXT NOT NULL, incoming INTEGER NOT NULL, sent_at INTEGER NOT NULL, edited_at INTEGER, saved_at INTEGER NOT NULL, text TEXT NOT NULL, media TEXT NOT NULL, important INTEGER NOT NULL DEFAULT 0)",
            "CREATE TABLE deletion (account INTEGER NOT NULL, chat INTEGER NOT NULL, message INTEGER NOT NULL, noticed_at INTEGER NOT NULL, missing INTEGER NOT NULL, PRIMARY KEY (account, chat, message)) WITHOUT ROWID",
            "CREATE TABLE pause (began INTEGER NOT NULL, ended INTEGER)",
            "INSERT INTO message_version VALUES (7, 1, 2, 9, NULL, NULL, NULL, 'Ann', 'Ann', 1, 100, NULL, 1800000000, 'before', '[{\"k\":\"photo\"}]', 1)",
            "INSERT INTO deletion VALUES (1, 2, 9, 1800000000, 0)",
            "PRAGMA user_version = 1",
        ] {
            _ = try old.run(sql, with: [])
        }
        old.close()
        let store = try open()
        XCTAssertFalse(ArchiveStore.hasUnreadableFile(in: directory))
        let event = try XCTUnwrap(try store.events(account: 1, chat: 2, after: nil, limit: 10).first)
        XCTAssertEqual(event.message.text, "before")
        XCTAssertEqual(event.message.media, [.init(kind: .photo)])
        XCTAssertTrue(event.isImportant)
        try save(store, message(), [picture("one")], now: start.addingTimeInterval(1))
        XCTAssertEqual(try shown(store), ["one", nil])
    }

    func testPhotosOfADamagedArchiveAreKeptAsideWithIt() throws {
        try save(try open(), message(), [picture("one")])
        let store = try open(ArchiveStore.makeKey())
        XCTAssertEqual(files(), [])
        let aside = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("unreadable-") && $0.hasSuffix(".photos") }
        XCTAssertEqual(aside.count, 1)
        try save(store, message(), [picture("two")])
        XCTAssertEqual(try shown(store), ["two"])
        let other = try open(ArchiveStore.makeKey(), keepDays: 7)
        for days in [0.0, 8] { try other.removeOld(serverTime: Int64(start.addingTimeInterval(days * day).timeIntervalSince1970)) }
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: directory.path).contains(aside[0]))
    }

    func testAThousandPhotosAtOnce() throws {
        let store = try open()
        let bytes = Data((0 ..< 200_000).map { UInt8(truncatingIfNeeded: $0) })
        let messages = (1 ... 1_000).map { message(Int32($0)) }
        let photos = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, [ArchivePhotoSource(place: 0, width: 1, height: 1, isSmall: false) { bytes }]) })
        let began = Date()
        try store.save(messages, photos: photos, as: .deleted, now: start)
        let spent = Date().timeIntervalSince(began)
        print("PHOTOTIME", Int(spent * 1_000), "ms")
        XCTAssertLessThan(spent, 10)
        XCTAssertEqual(try store.totals().photos, 1_000)
    }
}
