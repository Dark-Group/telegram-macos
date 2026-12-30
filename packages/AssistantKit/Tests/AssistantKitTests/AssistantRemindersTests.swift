import ArchiveDatabase
@testable import AssistantKit
import XCTest

final class AssistantRemindersTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "")
    private let key = ArchiveStore.makeKey()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("AssistantRemindersTests-" + UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func open() throws -> ArchiveStore {
        return try ArchiveStore(directory: directory, key: key, keepDays: 365, now: start)
    }

    private func id(_ message: Int32 = 1, chat: Int64 = 2) -> ArchivedMessage.ID {
        return .init(account: 1, chat: chat, message: message)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tashkent") ?? .current
        return calendar
    }

    private func date(_ text: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return try XCTUnwrap(formatter.date(from: text))
    }

    func testRemindersSurviveARestart() throws {
        let due: Int64 = 1_800_000_000
        try open().add(AssistantReminder(message: id(5), note: "later", dueAt: due + 200))
        let store = try open()
        try store.add(AssistantReminder(message: id(6), note: String(repeating: "a", count: 900), dueAt: due + 100))
        try store.add(AssistantReminder(message: .init(account: 7, chat: 2, message: 1), note: "", dueAt: due + 50))
        XCTAssertEqual(try store.reminders(account: 1).map(\.message.message), [6, 5])
        XCTAssertEqual(try store.reminders(account: 1).first?.note.count, AssistantReminder.mostLetters)
        XCTAssertEqual(try store.reminders().count, 3)
        let first = try XCTUnwrap(store.reminders(account: 1).first)
        try store.postpone(reminder: first.id, to: due + 300)
        XCTAssertEqual(try store.reminders(account: 1).map(\.dueAt), [due + 200, due + 300])
        try store.finish(reminder: first.id, now: start)
        XCTAssertEqual(try store.reminders(account: 1).map(\.note), ["later"])
    }

    func testTimesToChooseForAReminder() throws {
        let calendar = calendar
        func times(_ hour: Int, _ minute: Int) throws -> [String] {
            let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: hour, minute: minute)))
            return AssistantReminder.times(after: now, calendar: calendar).map { time in
                let parts = calendar.dateComponents([.day, .hour, .minute], from: time.date)
                return "\(time.day.rawValue) \(parts.day ?? 0) \(parts.hour ?? 0):\(parts.minute ?? 0)"
            }
        }
        XCTAssertEqual(try times(9, 5), ["hour 31 10:5", "today 31 18:0", "tomorrow 1 10:0"])
        XCTAssertEqual(try times(17, 30), ["hour 31 18:30", "tomorrow 1 10:0"])
        XCTAssertEqual(try times(23, 30), ["hour 1 0:30", "tomorrow 1 10:0"])
    }

    func testDealTemplate() {
        let uzbek = DealTemplate(texts: ["Narxi 4 200 000", "ok", "Kelishdik"], price: DealAmount(4_200_000, .sum))
        XCTAssertEqual(uzbek.text, "Kelishuvni tasdiqlaymiz:\nNarxi: 4 200 000 so'm\nMuddati: \nShartlari: \nHammasi to'g'rimi? Iltimos, \"ha\" deb yozing.")
        let russian = DealTemplate(texts: ["Цена 4 200 000", "Договорились, беру"], price: DealAmount(4_200_000))
        XCTAssertTrue(russian.text.hasPrefix("Подтвердим договорённость:\nЦена: 4 200 000\nСрок: "))
        XCTAssertTrue(DealTemplate(texts: ["Нархи қанча", "Келишдик"], price: DealAmount(350, .dollar)).text.hasPrefix("Келишувни тасдиқлаймиз:\nНархи: 350 $"))
        XCTAssertTrue(DealTemplate(texts: [], price: nil).text.hasPrefix("Kelishuvni tasdiqlaymiz:\nNarxi: \n"))
        XCTAssertEqual(DealText(uzbek.text).amounts, [DealAmount(4_200_000, .sum)])
        XCTAssertFalse(DealText(uzbek.text).namesPrepayment)
    }

    func testAReminderFromBeforeTheCalendarIsKept() throws {
        var store: ArchiveStore? = try open()
        try store?.database.run("DROP TABLE reminder", with: [])
        for table in ArchiveStore.reminderTables { try store?.database.run(table, with: []) }
        try store?.database.run("INSERT INTO reminder (account, chat, message, note, due_at) VALUES (1, 2, 5, 'old', 1800000500)", with: [])
        store = nil
        let opened = try open()
        XCTAssertEqual(try opened.reminders(), [AssistantReminder(id: 1, message: id(5), note: "old", dueAt: 1_800_000_500, createdAt: 0)])
        try opened.add(AssistantReminder(message: id(0), note: "call", dueAt: 1_800_000_600, createdAt: 1_800_000_000, endsWithAnswer: true))
        let new = try XCTUnwrap(opened.reminders().last)
        XCTAssertFalse(new.hasMessage)
        XCTAssertTrue(new.isAnswered(at: 1_800_000_001))
        XCTAssertFalse(new.isAnswered(at: 1_799_999_999), "an answer from before the reminder")
        XCTAssertFalse(try XCTUnwrap(opened.reminders().first).isAnswered(at: 1_800_000_001))
    }

    func testTimeFromAText() throws {
        let now = try date("2026-12-30 14:00")
        let texts: [String: String] = [
            "Ertaga soat 15:00 da kelaman": "2026-12-31 15:00", "ertaga boraman": "2026-12-31 10:00", "Indinga soat 9 da": "2027-01-01 09:00", "bugun 18:30 da": "2026-12-30 18:30",
            "Завтра в 15:00": "2026-12-31 15:00", "завтра в 7 вечера": "2026-12-31 19:00", "послезавтра привезу": "2027-01-01 10:00", "в 16:00 созвон": "2026-12-30 16:00", "13:00 da": "2026-12-31 13:00",
            "12 января верну": "2027-01-12 10:00", "12-yanvar kuni 11:00 da": "2027-01-12 11:00", "5 yanvarda": "2027-01-05 10:00", "15.01 да етказамиз": "2027-01-15 10:00", "20.01.2027 12:00": "2027-01-20 12:00",
            "Juma kuni olib kelaman": "2027-01-01 10:00", "в пятницу": "2027-01-01 10:00", "душанба куни": "2027-01-04 10:00", "в среду": "2027-01-06 10:00", "Эртага соат 15:00 да": "2026-12-31 15:00", "3 марта": "2027-03-03 10:00",
            "soat 5 da kelaman": "2026-12-30 17:00", "ertaga ertalab soat 6 da": "2026-12-31 06:00", "завтра в 7 утра": "2026-12-31 07:00", "ertaga 05:00 da": "2026-12-31 05:00", "ertaga soat 9 da": "2026-12-31 09:00",
        ]
        for (text, expected) in texts { XCTAssertEqual(NamedTime.find(in: text, sentAt: now, now: now, calendar: calendar), try date(expected), text) }
        for text in ["", "Narxi 4 200 000 so'm", "Ok", "12.5 mln", "31.02", "8600 0000 0000 0001", "bugun", "iPhone 15 Pro", "29.12.2026", "1.1.1.1", "2 maymun", "Narxi 4.10 mln", "12.12 $", "3 marta aytdim", "Tel 90 123 45 67", "45:99", "Жду"] {
            XCTAssertNil(NamedTime.find(in: text, sentAt: now, now: now, calendar: calendar), text)
        }
        XCTAssertEqual(NamedTime.find(in: "ertaga 18:00 da", sentAt: try date("2026-12-29 20:00"), now: now, calendar: calendar), try date("2026-12-30 18:00"), "tomorrow counts from the message")
        XCTAssertNil(NamedTime.find(in: "ertaga", sentAt: try date("2026-12-28 20:00"), now: now, calendar: calendar))
        XCTAssertEqual(AssistantReminder.times(after: now, text: "Завтра в 15:00", sentAt: now, calendar: calendar).first?.day, .message)
        for text in [String(repeating: "12.", count: 200_000), String(repeating: "soat ", count: 200_000), String(repeating: "1 yanvar ", count: 100_000), String(repeating: "9", count: 1_000_000)] {
            let began = Date()
            _ = NamedTime.find(in: text, sentAt: now, now: now, calendar: calendar)
            XCTAssertLessThan(Date().timeIntervalSince(began), 0.1)
        }
    }

    func testChatsWithScheduledMessagesAreRemembered() throws {
        let store = try open()
        try store.notePlanned(chat: 7, account: 1)
        try store.notePlanned(chat: 7, account: 1)
        try store.notePlanned(chat: 8, account: 2)
        XCTAssertEqual(try store.plannedChats(account: 1), [7])
    }

    func testAMonthOfTheCalendar() throws {
        let now = try date("2026-12-30 14:00")
        let january = try XCTUnwrap(CalendarMonth(monthsAhead: 1, of: now, calendar: calendar))
        XCTAssertEqual(january.start, try date("2027-01-01 00:00"))
        XCTAssertEqual(january.days.count, 35)
        XCTAssertEqual(january.days.first?.number, 28)
        XCTAssertEqual(january.days.filter(\.isInMonth).map(\.number), Array(1 ... 31))
        XCTAssertEqual(january.days.firstIndex(where: \.isInMonth), 4, "1 January 2027 is a Friday")
        XCTAssertEqual(try XCTUnwrap(CalendarMonth(monthsAhead: 2, of: now, calendar: calendar)).days.count, 28)
        XCTAssertEqual(try XCTUnwrap(CalendarMonth(monthsAhead: -1, of: now, calendar: calendar)).days.count % 7, 0)
    }
}
