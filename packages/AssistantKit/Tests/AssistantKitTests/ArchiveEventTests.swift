@testable import AssistantKit
import XCTest

final class ArchiveEventTests: XCTestCase {
    private func event(_ text: String = "old", next: String? = nil, deletion: Bool? = nil, chatTitle: String = "Ann", media: [ArchivedMedia] = []) -> ArchiveEvent {
        let message = ArchivedMessage(id: .init(account: 1, chat: 2, message: 3), authorName: "Ann Lee", chatTitle: chatTitle, isIncoming: true, sentAt: 100, text: text, media: media)
        return ArchiveEvent(position: .init(noticedAt: 200, version: 1), message: message, next: next.map { .init(text: $0, media: []) }, deletion: deletion.map { .init(noticedAt: 200, wasFoundMissing: $0) }, isImportant: false)
    }

    private func content(_ text: String) -> ArchiveEvent.Content {
        return .init(text: text, media: [])
    }

    func testWhatHappenedToAMessage() {
        XCTAssertEqual(event(next: "new").outcome(stored: nil), .edited(content("new")))
        XCTAssertEqual(event(next: "new").outcome(stored: content("newest")), .edited(content("new")))
        XCTAssertEqual(event().outcome(stored: content("new")), .edited(content("new")))
        XCTAssertEqual(event().outcome(stored: content("old")), .edited(content("old")), "only the picture was replaced")
        XCTAssertEqual(event().outcome(stored: nil), .gone)
        XCTAssertEqual(event(deletion: false).outcome(stored: nil), .deleted)
        XCTAssertEqual(event(deletion: true).outcome(stored: nil), .missing)
    }

    func testAMessageThatCameBackIsNotShownAsDeleted() {
        XCTAssertNil(event(deletion: true).outcome(stored: content("old")))
        XCTAssertEqual(event(deletion: true).outcome(stored: content("new")), .edited(content("new")))
    }

    func testSearch() {
        XCTAssertTrue(ArchiveSearch("  ").matches(event()))
        XCTAssertTrue(ArchiveSearch("НАРХИ").matches(event("Нархи 4 200 000")))
        XCTAssertTrue(ArchiveSearch("4 200").matches(event("Нархи 4 200 000")))
        XCTAssertTrue(ArchiveSearch("ann price").matches(event("the price")))
        XCTAssertTrue(ArchiveSearch("o'zbek").matches(event("O\u{2bb}zbekcha")))
        XCTAssertTrue(ArchiveSearch("ozbek").matches(event("o\u{2019}zbekcha")))
        XCTAssertTrue(ArchiveSearch("new").matches(event(next: "new text")))
        XCTAssertTrue(ArchiveSearch("deal").matches(event(media: [.init(kind: .file, name: "Deal.pdf")])))
        XCTAssertFalse(ArchiveSearch("ann price").matches(event("the prize")))
    }

    private func page(_ versions: [Int64], next: Int64?, text: String = "old") -> ArchivePage {
        let entries = versions.map { version -> ArchiveEntry in
            var event = event(text)
            event.position = .init(noticedAt: version, version: version)
            return ArchiveEntry(event: event, outcome: .gone)
        }
        return ArchivePage(entries: entries, next: next.map { .init(noticedAt: $0, version: $0) })
    }

    private func versions(_ page: ArchivePage) -> [Int64] {
        return page.entries.map(\.event.position.version)
    }

    func testNewRecordsAreAddedAboveTheLoadedOnes() {
        var loaded = page([10, 9, 8, 7, 6, 5], next: 5)
        XCTAssertEqual(loaded.renew(with: page([11, 10, 9, 8], next: 8, text: "new")), [3, 4, 5])
        XCTAssertEqual(versions(loaded), [11, 10, 9, 8, 7, 6, 5])
        XCTAssertEqual(loaded.next?.version, 5)
        XCTAssertEqual(loaded.entries[1].event.message.text, "new")
    }

    func testMoreNewRecordsThanOnePageLeaveNoGap() {
        var loaded = page([10, 9, 8], next: 8)
        XCTAssertEqual(loaded.renew(with: page([900, 899, 898], next: 898)), [])
        XCTAssertEqual(versions(loaded), [900, 899, 898])
        XCTAssertEqual(loaded.next?.version, 898)
    }

    func testARecordThatMovedUpIsNotShownTwice() {
        var loaded = page([10, 9, 8, 7], next: 7)
        var newest = page([12, 10, 9], next: 9)
        newest.entries[0].event.position = .init(noticedAt: 12, version: 7)
        XCTAssertEqual(loaded.renew(with: newest), [2])
        XCTAssertEqual(versions(loaded), [7, 10, 9, 8])
    }

    func testTheEndOfTheArchiveReplacesEverything() {
        var loaded = page([10, 9, 8], next: 8)
        XCTAssertEqual(loaded.renew(with: page([], next: nil)), [])
        XCTAssertEqual(loaded, ArchivePage())
    }

    private func marked(_ before: String, _ after: String) -> [String] {
        let result = ArchiveDiff.compare(before, after)
        XCTAssertEqual(result.before.map(\.text).joined(), before)
        XCTAssertEqual(result.after.map(\.text).joined(), after)
        return [result.before, result.after].map { $0.map { $0.isChanged ? "[\($0.text)]" : $0.text }.joined() }
    }

    func testTheDifferenceIsMarkedByWords() {
        XCTAssertEqual(marked("Price 4 200 000, free delivery.", "Price 4 800 000, free delivery."), ["Price 4 [200] 000, free delivery.", "Price 4 [800] 000, free delivery."])
        XCTAssertEqual(marked("Уйда соат 15:00 да", "Соат 14:00 да"), ["[Уйда соат 15]:00 да", "[Соат 14]:00 да"])
        XCTAssertEqual(marked("same", "same"), ["same", "same"])
        XCTAssertEqual(marked("", "new text"), ["", "[new text]"])
        XCTAssertEqual(marked("a b", "a c b"), ["a b", "a [c ]b"])
        XCTAssertEqual(marked("one two three", "four five six"), ["[one two three]", "[four five six]"])
        XCTAssertEqual(marked("ok 👍🏽", "ok 👍🏻"), ["ok [👍🏽]", "ok [👍🏻]"])
    }

    func testLongTextsWithNothingInCommonAreComparedQuickly() {
        let before = (0 ..< 2_000).map { "a\($0)" }.joined(separator: " ")
        let after = (0 ..< 2_000).map { "b\($0)" }.joined(separator: " ")
        let began = Date()
        XCTAssertEqual(ArchiveDiff.compare(before, after).after, [.init(after, isChanged: true)])
        XCTAssertLessThan(Date().timeIntervalSince(began), 1)
    }

    func testWhatMakesTheProtectionWeaker() {
        var preferences = ArchivePreferences(isOn: true)
        XCTAssertTrue(ArchivePreferenceChange.turnOff.weakens(preferences))
        XCTAssertTrue(ArchivePreferenceChange.deleteEverything.weakens(preferences))
        XCTAssertTrue(ArchivePreferenceChange.keepDays(30).weakens(preferences))
        XCTAssertTrue(ArchivePreferenceChange.saveOnly([1, 2], account: 1).weakens(preferences))
        XCTAssertFalse(ArchivePreferenceChange.turnOn.weakens(preferences))

        ArchivePreferenceChange.keepDays(30).apply(to: &preferences)
        ArchivePreferenceChange.saveOnly([1, 2], account: 1).apply(to: &preferences)
        XCTAssertFalse(ArchivePreferenceChange.keepDays(90).weakens(preferences))
        XCTAssertFalse(ArchivePreferenceChange.saveOnly([1, 2, 3], account: 1).weakens(preferences))
        XCTAssertTrue(ArchivePreferenceChange.saveOnly([1], account: 1).weakens(preferences))
        XCTAssertFalse(ArchivePreferenceChange.saveAllChats(account: 1).weakens(preferences))
        ArchivePreferenceChange.keepDays(7).apply(to: &preferences)
        XCTAssertEqual(preferences.keepDays, 30)
    }

    func testChosenChatsAreKeptPerAccount() {
        var preferences = ArchivePreferences(isOn: true)
        ArchivePreferenceChange.saveOnly([5], account: 1).apply(to: &preferences)
        XCTAssertTrue(preferences.saves(account: 1, chat: 5))
        XCTAssertFalse(preferences.saves(account: 1, chat: 6))
        XCTAssertTrue(preferences.saves(account: 2, chat: 6))
        ArchivePreferenceChange.saveAllChats(account: 1).apply(to: &preferences)
        XCTAssertTrue(preferences.saves(account: 1, chat: 6))
    }
}
