import ArchiveDatabase
@testable import AssistantKit
import CommonCrypto
import XCTest

final class ArchiveExclusionTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "")
    private let key = ArchiveStore.makeKey()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let week = 7 * 86_400.0
    private var startTime: Int64 { Int64(start.timeIntervalSince1970) }

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ArchiveExclusionTests-" + UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func open(_ exclusions: [ArchiveExclusion] = [], keepDays: Int? = 365, after seconds: Double = 0) throws -> ArchiveStore {
        return try ArchiveStore(directory: directory, key: key, keepDays: keepDays, exclusions: exclusions, now: start.addingTimeInterval(seconds))
    }

    private func excluded(_ chat: Int64, formerly: Int64? = nil, account: Int64 = 1, at time: Int64? = nil) -> ArchiveExclusion {
        return .init(account: account, chat: .init(chat, formerly: formerly), excludedAt: time ?? startTime)
    }

    private func message(_ number: Int32 = 1, account: Int64 = 1, chat: Int64 = 2, text: String = "text", photo: Bool = false) -> ArchivedMessage {
        return ArchivedMessage(id: .init(account: account, chat: chat, message: number), authorName: "Ann", chatTitle: "Ann", isIncoming: true, sentAt: 100, text: text, media: photo ? [.init(kind: .photo, id: "photo \(number)")] : [])
    }

    private func shown(_ store: ArchiveStore, account: Int64 = 1, chat: Int64? = nil) throws -> [Int64] {
        return try store.events(account: account, chat: chat, after: nil, limit: 1_000).map(\.message.id.chat).sorted()
    }

    private func photoFiles() -> Int {
        return (try? FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("photos").path).count) ?? 0
    }

    private func change(_ preferences: inout ArchivePreferences, _ change: ArchivePreferenceChange) {
        change.apply(to: &preferences)
    }

    func testEverybodyIsSavedExceptTheExcludedOnes() {
        var preferences = ArchivePreferences(isOn: true)
        XCTAssertTrue(preferences.saves(account: 1, chat: 5))
        change(&preferences, .changeExclusions(add: [.init(5), .init(6)], remove: [], account: 1, at: 10))
        XCTAssertFalse(preferences.saves(account: 1, chat: 5))
        XCTAssertTrue(preferences.saves(account: 1, chat: 7), "a new person")
        XCTAssertTrue(preferences.saves(account: 2, chat: 5), "the other account has its own list")
        change(&preferences, .changeExclusions(add: [.init(7)], remove: [6], account: 1, at: 20))
        XCTAssertEqual(preferences.exclusions, [excluded(5, at: 10), excluded(7, at: 20)], "the others keep their time")
        change(&preferences, .changeExclusions(add: [], remove: [5, 7], account: 2, at: 30))
        XCTAssertEqual(preferences.exclusions.count, 2)
    }

    func testTheListIsKeptWhileOnlyChosenChatsAreSaved() {
        var preferences = ArchivePreferences(isOn: true)
        change(&preferences, .changeExclusions(add: [.init(5), .init(6), .init(8, formerly: 7)], remove: [], account: 1, at: 10))
        change(&preferences, .saveOnly([9], account: 1))
        XCTAssertEqual(preferences.exclusions.count, 3)
        XCTAssertFalse(preferences.saves(account: 1, chat: 5))
        change(&preferences, .saveOnly([5, 9], account: 1))
        XCTAssertTrue(preferences.saves(account: 1, chat: 5), "the last wish counts")
        XCTAssertEqual(preferences.exclusions.map(\.chat), [6, 8])
        change(&preferences, .saveOnly([5, 7], account: 1))
        XCTAssertEqual(preferences.exclusions.map(\.chat), [6])
        change(&preferences, .saveAllChats(account: 1))
        XCTAssertFalse(preferences.saves(account: 1, chat: 6))
        XCTAssertTrue(preferences.saves(account: 1, chat: 5) && preferences.saves(account: 1, chat: 9))
    }

    func testAGroupThatBecameASupergroupStaysExcluded() {
        var preferences = ArchivePreferences(isOn: true)
        change(&preferences, .changeExclusions(add: [.init(-5)], remove: [], account: 1, at: 10))
        XCTAssertFalse(preferences.saves(account: 1, chat: -100, formerly: -5))
        XCTAssertTrue(preferences.saves(account: 1, chat: -100, formerly: -6))

        var picked = preferences
        change(&picked, .saveOnly([-100], account: 1, formerly: [-5]))
        XCTAssertTrue(picked.saves(account: 1, chat: -100, formerly: -5))
        change(&preferences, .changeExclusions(add: [], remove: [-100, -5], account: 1, at: 10))
        XCTAssertTrue(preferences.saves(account: 1, chat: -100, formerly: -5))

        change(&preferences, .changeExclusions(add: [.init(-100, formerly: -5)], remove: [], account: 1, at: 10))
        XCTAssertFalse(preferences.saves(account: 1, chat: -100) || preferences.saves(account: 1, chat: -5))
        change(&preferences, .saveOnly([-5], account: 1))
        XCTAssertTrue(preferences.saves(account: 1, chat: -100, formerly: -5), "any chosen number is enough")
    }

    func testOnlyANewExclusionMakesTheProtectionWeaker() {
        var preferences = ArchivePreferences(isOn: true)
        let add = ArchivePreferenceChange.changeExclusions(add: [.init(5)], remove: [], account: 1, at: 10)
        XCTAssertTrue(add.weakens(preferences))
        change(&preferences, add)
        XCTAssertFalse(add.weakens(preferences))
        XCTAssertTrue(ArchivePreferenceChange.changeExclusions(add: [.init(5)], remove: [], account: 1, at: ArchiveExclusion.atOnce).weakens(preferences), "deleting at once always asks")
        XCTAssertFalse(ArchivePreferenceChange.changeExclusions(add: [], remove: [5], account: 1, at: 10).weakens(preferences))
        XCTAssertTrue(ArchivePreferenceChange.changeExclusions(add: [.init(5)], remove: [], account: 2, at: 10).weakens(preferences))
    }

    func testAnExcludedChatDisappearsAtOnceAndComesBackWithinSevenDays() throws {
        let store = try open()
        try store.save([message(1), message(2, photo: true), message(3, chat: 3)], photos: [message(2).id: [.init(place: 0, width: 1, height: 1, isSmall: false) { Data([1]) }]], as: .deleted, now: start)
        try store.setImportant(true, version: 1)
        XCTAssertEqual(try store.contents(account: 1), [2: .init(records: 2, photos: 1, important: 1), 3: .init(records: 1)])

        try store.keep(days: 365, except: [excluded(2)], now: start)
        XCTAssertEqual(try shown(store), [3])
        XCTAssertEqual(try shown(store, chat: 2), [])
        XCTAssertEqual(try store.chats(), [3])
        XCTAssertEqual(try store.totals(), .init(versions: 3, deletions: 3, photos: 1))

        try store.keep(days: 365, now: start.addingTimeInterval(week - 1))
        XCTAssertEqual(try shown(store), [2, 2, 3])
        XCTAssertEqual(try store.chats(), [2, 3])
        XCTAssertEqual(photoFiles(), 1)
    }

    func testNothingIsDeletedBeforeSevenDaysAndEverythingAfterwards() throws {
        try open().save([message(1, photo: true), message(2, chat: 3)], photos: [message(1).id: [.init(place: 0, width: 1, height: 1, isSmall: false) { Data([1]) }]], as: .deleted, now: start)
        let list = [excluded(2)]
        let store = try open(list, after: week - 1)
        try store.removeExcludedChats(serverTime: startTime + Int64(week) - 1)
        XCTAssertEqual(try store.totals(), .init(versions: 2, deletions: 2, photos: 1))
        XCTAssertEqual(photoFiles(), 1)

        try store.removeExcludedChats(serverTime: startTime + Int64(week))
        XCTAssertEqual(try store.totals(), .init(versions: 1, deletions: 1, photos: 0))
        XCTAssertEqual(photoFiles(), 0)
        XCTAssertEqual(try shown(store), [3])
    }

    func testTheClockOfTheMacDeletesNothing() throws {
        try open().save([message()], as: .deleted, now: start)
        for days in [8.0, 40, 300] {
            let store = try open([excluded(2)], after: days * 86_400)
            try store.noteRunning(now: start.addingTimeInterval(days * 86_400))
            try store.save([message(9, chat: 3)], as: .deleted, now: start.addingTimeInterval(days * 86_400))
            try store.keep(days: 365, except: [excluded(2)], now: start.addingTimeInterval(days * 86_400))
            XCTAssertEqual(try store.contents(account: 1)[2]?.records, 1, "after \(days) days by the clock of the Mac")
            XCTAssertEqual(try shown(store), [3])
        }
        let store = try open([ArchiveExclusion(account: 1, chat: .init(2), excludedAt: nil)])
        try store.removeExcludedChats(serverTime: startTime * 2)
        XCTAssertEqual(try store.contents(account: 1)[2]?.records, 1, "the seven days have not begun")
    }

    func testTheSevenDaysBeginWithTheTimeOfTheServer() {
        var preferences = ArchivePreferences(isOn: true)
        change(&preferences, .changeExclusions(add: [.init(5), .init(6)], remove: [], account: 1, at: nil))
        change(&preferences, .changeExclusions(add: [.init(7)], remove: [], account: 1, at: ArchiveExclusion.atOnce))
        change(&preferences, .changeExclusions(add: [.init(5)], remove: [], account: 2, at: nil))
        change(&preferences, .renewExclusions([], account: 1, at: nil))
        XCTAssertEqual(preferences.exclusions.map(\.excludedAt), [nil, nil, 0, nil])
        change(&preferences, .renewExclusions([.init(5)], account: 1, at: 100))
        XCTAssertEqual(preferences.exclusions.map(\.excludedAt), [100, 100, 0, nil])
        change(&preferences, .renewExclusions([.init(5), .init(6), .init(7)], account: 1, at: 200))
        XCTAssertEqual(preferences.exclusions.map(\.excludedAt), [100, 100, 0, nil], "it begins only once")
    }

    func testTheOtherNumberOfAGroupIsLearnedAndGetsItsOwnSevenDays() {
        var preferences = ArchivePreferences(isOn: true)
        change(&preferences, .changeExclusions(add: [.init(-5)], remove: [], account: 1, at: 100))
        change(&preferences, .renewExclusions([.init(-100, formerly: -5)], account: 1, at: 900))
        XCTAssertEqual(preferences.exclusions, [excluded(-100, formerly: -5, at: 900)])
        change(&preferences, .renewExclusions([.init(-100)], account: 1, at: 950))
        XCTAssertEqual(preferences.exclusions, [excluded(-100, formerly: -5, at: 900)], "what was known stays known")

        change(&preferences, .changeExclusions(add: [.init(-200)], remove: [], account: 1, at: ArchiveExclusion.atOnce))
        change(&preferences, .renewExclusions([.init(-200, formerly: -6)], account: 1, at: nil))
        XCTAssertEqual(preferences.exclusions.last, ArchiveExclusion(account: 1, chat: .init(-200, formerly: -6), excludedAt: nil), "records nobody was asked about are not deleted at once")
    }

    func testOneGroupExcludedUnderBothNumbersKeepsTheLaterTime() {
        var preferences = ArchivePreferences(isOn: true, exclusions: [excluded(-5, at: 100), excluded(-100, at: 600), excluded(7, at: 50), excluded(-100, account: 2, at: 1)])
        change(&preferences, .renewExclusions([.init(-100, formerly: -5), .init(7)], account: 1, at: 700))
        XCTAssertEqual(preferences.exclusions, [excluded(-100, formerly: -5, at: 700), excluded(7, at: 50), excluded(-100, account: 2, at: 1)])
        preferences.exclusions = [excluded(-100, formerly: -5, at: 300), excluded(-100, at: 200)]
        change(&preferences, .renewExclusions([], account: 1, at: 700))
        XCTAssertEqual(preferences.exclusions, [excluded(-100, formerly: -5, at: 300)])
    }

    func testWhatThePickerChanges() {
        let known: [ArchiveChatNumbers] = [.init(5), .init(-100, formerly: -5)]
        XCTAssertEqual(ArchiveChatNumbers.compare(known, with: [5, -100]).added, [])
        XCTAssertEqual(ArchiveChatNumbers.compare(known, with: [5, -100]).removed, [])
        XCTAssertEqual(ArchiveChatNumbers.compare(known, with: [5, 6]).added, [6])
        XCTAssertEqual(ArchiveChatNumbers.compare(known, with: [5, 6]).removed, [.init(-100, formerly: -5)])
        XCTAssertEqual(ArchiveChatNumbers.compare(known, with: []).removed, known)
    }

    func testAFailedDeletionDoesNotStopTheRetentionTime() throws {
        let store = try open()
        try store.save([message(1), message(2, chat: 3)], as: .deleted, now: start)
        try store.setQuiet(true, rule: .priceChanged, account: 1, chat: 2)
        try store.database.run("CREATE TRIGGER stop BEFORE DELETE ON quiet_rule BEGIN SELECT RAISE(ABORT, 'stop'); END", with: [])
        XCTAssertThrowsError(try store.keep(days: 30, except: [excluded(2, at: 0)], now: start.addingTimeInterval(31 * 86_400)))
        XCTAssertEqual(try store.totals(), .init(versions: 0, deletions: 0))
    }

    func testWithTheBoxEverythingGoesAtOnceEveryTime() throws {
        let store = try open()
        let now = [excluded(2, at: ArchiveExclusion.atOnce)]
        for _ in 0 ..< 2 {
            try store.save([message(), message(chat: 3)], as: .deleted, now: start)
            try store.keep(days: 365, except: now, now: start)
            XCTAssertEqual(try store.totals().versions, 1)
            try store.keep(days: 365, now: start)
        }
        XCTAssertEqual(try shown(store), [3])
    }

    func testABatchThatComesLateIsNotSaved() throws {
        let store = try open()
        try store.keep(days: 365, except: [excluded(2)], now: start)
        let photo = ArchivePhotoSource(place: 0, width: 1, height: 1, isSmall: false) { XCTFail("the photo is not even read"); return nil }
        XCTAssertEqual(try store.save([message(1, photo: true), message(2, chat: 3), message(3, account: 2)], photos: [message(1).id: [photo]], as: .deleted, now: start), 2)
        XCTAssertEqual(try store.totals(), .init(versions: 2, deletions: 2))
        try store.keep(days: 365, now: start)
        XCTAssertEqual(try shown(store), [3], "what happened in between was not saved")
        XCTAssertEqual(try store.save([message(4)], as: .deleted, now: start), 1)
    }

    func testTwoAccountsWithTheSameChat() throws {
        let store = try open()
        try store.save([message(account: 1), message(account: 2)], as: .deleted, now: start)
        try store.keep(days: 365, except: [excluded(2, account: 2, at: 0)], now: start)
        XCTAssertEqual(try shown(store, account: 1), [2])
        XCTAssertEqual(try shown(store, account: 2), [])
        XCTAssertEqual(try store.chats(), [2])
        XCTAssertEqual(try store.totals(), .init(versions: 1, deletions: 1))
    }

    func testBothNumbersOfAGroupGoTogether() throws {
        let store = try open()
        try store.save([message(1, chat: -5), message(2, chat: -100), message(3, chat: -6)], as: .edited, now: start)
        try store.keep(days: 365, except: [excluded(-100, formerly: -5)], now: start)
        XCTAssertEqual(try shown(store), [-6])
        XCTAssertEqual(try store.save([message(4, chat: -5), message(5, chat: -100)], as: .deleted, now: start), 0)
        try store.removeExcludedChats(serverTime: startTime + Int64(week))
        XCTAssertEqual(try store.totals(), .init(versions: 1, deletions: 0))
    }

    func testWarningsGoAndRemindersStay() throws {
        let store = try open()
        for chat in [2, 3] as [Int64] {
            try store.save([message(chat: chat)], as: .deleted, now: start)
            try store.answer(.helped, message: message(chat: chat).id, rule: .cardChanged, now: start)
            try store.setQuiet(true, rule: .priceChanged, account: 1, chat: chat)
            try store.add(.init(message: message(chat: chat).id, note: "call", dueAt: startTime + 1_000_000))
            try store.notePlanned(chat: chat, account: 1)
        }
        try store.keep(days: 365, except: [excluded(2, at: 0)], now: start)
        XCTAssertEqual(try store.quietRules(account: 1, chat: 2), [])
        let late = RiskWarning(rule: .cardChanged, message: 5, sentAt: 1, changedAt: 1, source: 5, fact: .pressure)
        XCTAssertEqual(try store.show([late], account: 1, chat: 2, now: start), [])
        XCTAssertEqual(try store.show([late], account: 1, chat: 3, now: start).count, 1)
        XCTAssertEqual(try store.quietRules(account: 1, chat: 3), [.priceChanged])
        XCTAssertEqual(try store.riskCounts()[.cardChanged]?.shown, 2)
        XCTAssertEqual(try store.reminders(account: 1).map(\.message.chat), [2, 3])
        XCTAssertEqual(try store.plannedChats(account: 1), [2, 3])
    }

    func testAnInterruptedDeletionLeavesAllOrNothingAndIsRepeated() throws {
        let store = try open()
        try store.save([message(1, photo: true), message(2)], photos: [message(1).id: [.init(place: 0, width: 1, height: 1, isSmall: false) { Data([1]) }]], as: .deleted, now: start)
        try store.setQuiet(true, rule: .priceChanged, account: 1, chat: 2)
        try store.database.run("CREATE TRIGGER stop BEFORE DELETE ON quiet_rule BEGIN SELECT RAISE(ABORT, 'stop'); END", with: [])
        XCTAssertThrowsError(try store.keep(days: 365, except: [excluded(2, at: 0)], now: start))
        XCTAssertEqual(try store.totals(), .init(versions: 2, deletions: 2, photos: 1))
        XCTAssertEqual(try shown(store), [], "hidden all the same")
        XCTAssertEqual(photoFiles(), 1)
        try store.database.run("DROP TRIGGER stop", with: [])
        try store.noteRunning(now: start)
        XCTAssertEqual(try store.totals(), .init(versions: 0, deletions: 0))
        XCTAssertEqual(photoFiles(), 0)
    }

    func testTheAppStoppedBeforeThePhotoFilesAndTheJournal() throws {
        let store = try open()
        try store.save((1 ... 50).map { message($0, text: "SECRETPRICE \($0)", photo: true) }, photos: [message(1).id: [.init(place: 0, width: 1, height: 1, isSmall: false) { Data([1]) }]], as: .deleted, now: start)
        for table in ["photo", "message_version", "deletion"] { try store.database.run("DELETE FROM \(table)", with: []) }
        XCTAssertGreaterThan(try journal().count, 0)
        let stopped = FileManager.default.temporaryDirectory.appendingPathComponent("ArchiveExclusionTests-" + UUID().uuidString)
        try FileManager.default.copyItem(at: directory, to: stopped)
        store.database.close()
        try FileManager.default.removeItem(at: directory)
        directory = stopped
        XCTAssertEqual(photoFiles(), 1)

        let opened = try open([excluded(2, at: 0)])
        XCTAssertEqual(photoFiles(), 0)
        XCTAssertEqual(try readablePages("SECRETPRICE"), 0)
        XCTAssertEqual(try journal().count, 0)
        XCTAssertEqual(try opened.totals().versions, 0)
    }

    private func journal() throws -> Data {
        return try Data(contentsOf: directory.appendingPathComponent("archive.db-wal"))
    }

    private func readablePages(_ word: String) throws -> Int {
        let page = 4_096, reserved = 80, salt = 16, frameHeader = 24, journalHeader = 32
        func decrypt(_ bytes: [UInt8], skipping: Int) -> Data {
            let vector = Array(bytes[(page - reserved) ..< (page - reserved + 16)])
            let input = Array(bytes[skipping ..< (page - reserved)])
            var output = [UInt8](repeating: 0, count: input.count)
            var moved = 0
            CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), 0, Array(key), key.count, vector, input, input.count, &output, output.count, &moved)
            return Data(output)
        }
        let file = [UInt8](try Data(contentsOf: directory.appendingPathComponent("archive.db")))
        var pages = stride(from: 0, to: file.count, by: page).map { decrypt(Array(file[$0 ..< $0 + page]), skipping: $0 == 0 ? salt : 0) }
        let journal = [UInt8](try journal())
        pages += stride(from: journalHeader, to: journal.count, by: frameHeader + page).map { place -> Data in
            let start = place + frameHeader
            let isFirst = journal[place ..< place + 4].elementsEqual([0, 0, 0, 1])
            return decrypt(Array(journal[start ..< start + page]), skipping: isFirst ? salt : 0)
        }
        return pages.filter { $0.range(of: Data(word.utf8)) != nil }.count
    }

    func testNoTextIsLeftInTheFileOrItsJournal() throws {
        let store = try open()
        for number in 1 ... 300 as ClosedRange<Int32> {
            try store.save([message(number, chat: Int64(2 + number % 2), text: number % 2 == 0 ? "SECRETPRICE \(number)" : "OTHERTEXT \(number)")], as: .edited, now: start)
        }
        for number in 1 ... 300 as ClosedRange<Int32> where number % 3 == 0 {
            try store.save([message(number, chat: Int64(2 + number % 2), text: number % 2 == 0 ? "SECRETPRICE \(number)" : "OTHERTEXT \(number)")], as: .deleted, now: start.addingTimeInterval(1))
        }
        XCTAssertGreaterThan(try readablePages("SECRETPRICE"), 0, "the test can read the file")
        try store.keep(days: 365, except: [excluded(2, at: 0)], now: start)
        XCTAssertEqual(try readablePages("SECRETPRICE"), 0)
        XCTAssertGreaterThan(try readablePages("OTHERTEXT"), 0)
        try store.remove(message(1, chat: 3).id)
        XCTAssertEqual(try readablePages("OTHERTEXT 1\u{0}") + readablePages("OTHERTEXT 1["), 0)
    }

    func testAHundredThousandRecordsAndAThousandExcludedChats() throws {
        let store = try open()
        let text = "Narxi 4 200 000 so'm, yetkazish bepul. Ertaga soat o'nda uchrashamiz, manzil o'sha."
        for part in 0 ..< 10 as Range<Int32> {
            try store.save((1 ... 11_000).map { message(part * 11_000 + $0, chat: $0 % 11 == 0 ? Int64(1_000 + $0 % 500) : 2, text: text) }, as: .deleted, now: start)
        }
        func time(_ name: String, _ work: () throws -> Void) rethrows -> Double {
            let began = Date()
            try work()
            let spent = Date().timeIntervalSince(began)
            print("\(name): \(Int(spent * 1_000)) ms")
            return spent
        }
        let others = (0 ..< 999).map { excluded(Int64(500_000 + $0)) }
        _ = try time("110000 records counted for the question") { XCTAssertEqual(try store.contents(account: 1)[2]?.records, 100_000) }
        let hiding = try time("100000 records of one chat hidden, 1000 chats excluded") { try store.keep(days: 365, except: others + [excluded(2)], now: start) }
        XCTAssertEqual(try store.events(account: 1, chat: nil, after: nil, limit: 200).count, 200)
        _ = try time("the first page without them") { _ = try store.events(account: 1, chat: nil, after: nil, limit: 200) }
        let saving = try time("1000 messages saved with 1000 excluded chats") { try store.save((1 ... 1_000).map { message(2_000_000 + $0, chat: 3) }, as: .deleted, now: start) }
        let removing = try time("100000 records of one chat deleted") { try store.keep(days: 365, except: others + [excluded(2, at: 0)], now: start) }
        XCTAssertEqual(try store.totals().versions, 11_000)
        XCTAssertEqual(try journal().count, 0)
        XCTAssertLessThan(hiding, 10)
        XCTAssertLessThan(saving, 10)
        XCTAssertLessThan(removing, 30)
        _ = try time("opened again") { _ = try open(others + [excluded(2, at: 0)]) }
    }
}
