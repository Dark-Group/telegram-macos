import ArchiveDatabase
@testable import AssistantKit
import XCTest

final class AssistantRecordsTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "")
    private let key = ArchiveStore.makeKey()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("AssistantRecordsTests-" + UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func open(keepDays: Int? = 365, now: Date? = nil) throws -> ArchiveStore {
        return try ArchiveStore(directory: directory, key: key, keepDays: keepDays, now: now ?? start)
    }

    private func warning(_ message: Int32 = 1, _ rule: RiskRule = .cardChanged, changedAt: Int32 = 1_799_999_000) -> RiskWarning {
        return RiskWarning(rule: rule, message: message, sentAt: 1, changedAt: changedAt, source: 1, fact: .otherMeaning)
    }

    private func id(_ message: Int32 = 1, chat: Int64 = 2) -> ArchivedMessage.ID {
        return .init(account: 1, chat: chat, message: message)
    }

    func testAnAnsweredWarningStaysAwayUntilTheMessageChangesAgain() throws {
        let store = try open()
        XCTAssertEqual(try store.show([warning(1), warning(2), warning(3)], account: 1, chat: 2, now: start).map(\.warning.message), [1, 2, 3])
        try store.answer(.falseAlarm, message: id(1), rule: .cardChanged, now: start)
        try store.answer(.helped, message: id(2), rule: .cardChanged, now: start)
        try store.answer(.dismissed, message: id(3), rule: .cardChanged, now: start)
        XCTAssertEqual(try store.show([warning(1), warning(2), warning(3)], account: 1, chat: 2), [ShownWarning(warning: warning(2), hasHelped: true)])
        XCTAssertEqual(try store.show([warning(1, changedAt: 1_800_000_060)], account: 1, chat: 2).count, 1)
        XCTAssertEqual(try store.show([warning(1)], account: 1, chat: 9).count, 1, "another chat")
        XCTAssertEqual(try store.show([warning(1, .priceChanged)], account: 1, chat: 2).count, 1, "another rule")
        XCTAssertEqual(try store.riskCounts(), [.cardChanged: RiskCounts(shown: 4, helped: 1, falseAlarms: 1), .priceChanged: RiskCounts(shown: 1)])
    }

    func testARuleCanBeSilencedInOneChat() throws {
        let store = try open()
        try store.setQuiet(true, rule: .cardChanged, account: 1, chat: 2)
        XCTAssertEqual(try store.quietRules(account: 1, chat: 2), [.cardChanged])
        XCTAssertEqual(try store.quietRules(account: 1, chat: 3), [])
        XCTAssertEqual(try store.quietRules(account: 2, chat: 2), [])
        try store.setQuiet(false, rule: .cardChanged, account: 1, chat: 2)
        XCTAssertEqual(try store.quietRules(account: 1, chat: 2), [])
    }

    func testRetentionAndDeletingEverything() throws {
        let store = try open(keepDays: 30)
        _ = try store.show([warning()], account: 1, chat: 2, now: start)
        for due in [1_800_000_100, 1_900_000_000] as [Int64] { try store.add(AssistantReminder(message: id(), note: "\(due)", dueAt: due)) }
        try store.finish(reminder: XCTUnwrap(store.reminders().first).id, now: start)
        for days in [0.0, 31] { try store.removeOld(serverTime: Int64(start.addingTimeInterval(days * 86_400).timeIntervalSince1970)) }
        XCTAssertEqual(try store.riskCounts(), [:])
        XCTAssertEqual(try store.database.run("SELECT note FROM reminder", with: []).count, 1)
        XCTAssertEqual(try store.reminders().map(\.note), ["1900000000"], "a reminder that is still to come stays")
        try store.deleteEverything()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testAnArchiveWrittenBeforeTheRulesOpens() throws {
        var store: ArchiveStore? = try open()
        try store?.save([ArchivedMessage(id: id(), isIncoming: true, sentAt: 1, text: "old")], as: .deleted, now: start)
        for table in ["warning", "quiet_rule", "reminder"] { try store?.database.run("DROP TABLE \(table)", with: []) }
        store = nil
        let opened = try open()
        XCTAssertEqual(try opened.versions(of: id()).map(\.text), ["old"])
        XCTAssertEqual(try opened.show([warning()], account: 1, chat: 2).count, 1)
        XCTAssertFalse(ArchiveStore.hasUnreadableFile(in: directory))
    }

    func testRulesOfThePreferences() {
        var preferences = ArchivePreferences(isOn: true)
        XCTAssertEqual(preferences.rules, [.cardChanged, .editedAfterReply, .priceChanged, .cardBeforeSending])
        ArchivePreferenceChange.useRule(.cardChanged, false).apply(to: &preferences)
        ArchivePreferenceChange.useRule(.promiseDeleted, true).apply(to: &preferences)
        XCTAssertEqual(preferences.rules, [.editedAfterReply, .priceChanged, .cardBeforeSending, .promiseDeleted])
        ArchivePreferenceChange.turnOff.apply(to: &preferences)
        XCTAssertEqual(preferences.rules, [])
    }
}
