import Foundation

public struct AssistantReminder: Equatable {
    public static let mostLetters = 200

    public var id: Int64
    public var message: ArchivedMessage.ID
    public var note: String
    public var dueAt: Int64
    public var createdAt: Int64
    public var endsWithAnswer: Bool

    public init(id: Int64 = 0, message: ArchivedMessage.ID, note: String, dueAt: Int64, createdAt: Int64 = Int64(Date().timeIntervalSince1970), endsWithAnswer: Bool = false) {
        self.id = id
        self.message = message
        self.note = note
        self.dueAt = dueAt
        self.createdAt = createdAt
        self.endsWithAnswer = endsWithAnswer
    }

    public var hasMessage: Bool { message.message > 0 }

    public func isAnswered(at time: Int32) -> Bool {
        return endsWithAnswer && Int64(time) > createdAt
    }
}

extension AssistantReminder {
    public enum Day: String {
        case message, hour, today, tomorrow
    }

    public static func times(after now: Date, text: String = "", sentAt: Date? = nil, calendar: Calendar = .current) -> [(day: Day, date: Date)] {
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now)
        let morning = calendar.date(byAdding: .day, value: 1, to: now).flatMap { calendar.date(bySettingHour: 10, minute: 0, second: 0, of: $0) }
        let inAnHour = now.addingTimeInterval(60 * 60)
        let named = NamedTime.find(in: text, sentAt: sentAt ?? now, now: now, calendar: calendar)
        return [(.message, named), (.hour, inAnHour), (.today, evening.flatMap { $0 > inAnHour ? $0 : nil }), (.tomorrow, morning)].compactMap { day, date in date.map { (day, $0) } }
    }
}

extension ArchiveStore {
    static let reminderTables = [
        """
        CREATE TABLE IF NOT EXISTS reminder (
            id INTEGER PRIMARY KEY,
            account INTEGER NOT NULL,
            chat INTEGER NOT NULL,
            message INTEGER NOT NULL,
            note TEXT NOT NULL,
            due_at INTEGER NOT NULL,
            done_at INTEGER
        )
        """,
        "CREATE TABLE IF NOT EXISTS planned_chat (account INTEGER NOT NULL, chat INTEGER NOT NULL, PRIMARY KEY (account, chat)) WITHOUT ROWID",
    ]

    public func notePlanned(chat: Int64, account: Int64) throws {
        try database.run("INSERT OR IGNORE INTO planned_chat (account, chat) VALUES (?, ?)", with: [account, chat])
    }

    public func plannedChats(account: Int64) throws -> [Int64] {
        return try database.run("SELECT chat FROM planned_chat WHERE account = ?", with: [account]).compactMap { $0[0] as? Int64 }
    }

    static let reminderColumns = ["created_at INTEGER NOT NULL DEFAULT 0", "until_answer INTEGER NOT NULL DEFAULT 0"]

    public func add(_ reminder: AssistantReminder) throws {
        let id = reminder.message
        try database.run("INSERT INTO reminder (account, chat, message, note, due_at, created_at, until_answer) VALUES (?, ?, ?, ?, ?, ?, ?)", with: [id.account, id.chat, Int64(id.message), String(reminder.note.prefix(AssistantReminder.mostLetters)), reminder.dueAt, reminder.createdAt, reminder.endsWithAnswer ? 1 : 0])
    }

    public func reminders(account: Int64? = nil) throws -> [AssistantReminder] {
        return try database.run("SELECT id, account, chat, message, note, due_at, created_at, until_answer FROM reminder WHERE done_at IS NULL AND (?1 IS NULL OR account = ?1) ORDER BY due_at, id", with: [account ?? NSNull()]).map { row in
            AssistantReminder(id: row[0] as? Int64 ?? 0, message: .init(account: row[1] as? Int64 ?? 0, chat: row[2] as? Int64 ?? 0, message: Int32(clamping: row[3] as? Int64 ?? 0)), note: row[4] as? String ?? "", dueAt: row[5] as? Int64 ?? 0, createdAt: row[6] as? Int64 ?? 0, endsWithAnswer: row[7] as? Int64 == 1)
        }
    }

    public func finish(reminder id: Int64, now: Date = Date()) throws {
        try database.run("UPDATE reminder SET done_at = ?, counted_from = NULL WHERE id = ?", with: [Self.seconds(now), id])
    }

    public func postpone(reminder id: Int64, to dueAt: Int64) throws {
        try database.run("UPDATE reminder SET due_at = ?, counted_from = NULL WHERE id = ? AND done_at IS NULL", with: [dueAt, id])
    }
}
