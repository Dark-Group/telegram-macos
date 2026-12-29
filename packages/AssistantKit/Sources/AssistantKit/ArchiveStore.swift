import ArchiveDatabase
import Foundation

public final class ArchiveStore {
    public struct Totals: Equatable {
        public var versions: Int
        public var deletions: Int
    }

    public struct Deletion: Equatable {
        public var noticedAt: Int64
        public var wasFoundMissing: Bool
    }

    public struct Pause: Equatable {
        public var began: Int64
        public var ended: Int64
    }

    public static let shortestPause: Int64 = 10 * 60

    private static let fileName = "archive.db"
    private static let unreadablePrefix = "unreadable-"
    private static let unreadableCodes = [11, 26]
    private static let day: Int64 = 24 * 60 * 60

    private let directory: URL
    private var keepDays: Int?
    private let database: ArchiveDatabase
    private var purgedAt: Int64 = 0

    public init(directory: URL, key: Data, keepDays: Int?, now: Date = Date()) throws {
        self.directory = directory
        self.keepDays = keepDays
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            database = try Self.openTwice(directory, key: key)
        } catch let error as NSError where Self.unreadableCodes.contains(error.code) {
            try Self.setAside(directory, now: now)
            database = try Self.open(directory, key: key)
        }
        try? purgeIfDue(Self.seconds(now))
    }

    public static func hasUnreadableFile(in directory: URL) -> Bool {
        return (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.contains { $0.hasPrefix(unreadablePrefix) } == true
    }

    public static func makeKey() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0 ..< 32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    @discardableResult
    public func save(_ messages: [ArchivedMessage], as change: ArchiveChange, now: Date = Date()) throws -> Int {
        let time = Self.seconds(now)
        defer { try? purgeIfDue(time) }
        guard !messages.isEmpty else { return 0 }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try transaction {
            var added = 0
            for message in messages {
                let id = message.id
                let media = String(decoding: try encoder.encode(message.media), as: UTF8.self)
                try database.run("""
                INSERT INTO message_version (account, chat, message, thread, album, author, author_name, chat_title, incoming, sent_at, edited_at, saved_at, text, media)
                SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14
                WHERE NOT EXISTS (
                    SELECT 1 FROM (SELECT text, media FROM message_version WHERE account = ?1 AND chat = ?2 AND message = ?3 ORDER BY id DESC LIMIT 1)
                    WHERE text = ?13 AND media = ?14
                )
                """, with: [id.account, id.chat, Int64(id.message), message.thread ?? NSNull(), message.album ?? NSNull(), message.author ?? NSNull(), message.authorName, message.chatTitle, message.isIncoming ? 1 : 0, Int64(message.sentAt), message.editedAt.map(Int64.init) ?? NSNull(), time, message.text, media])
                if try count("SELECT changes()") == 1 {
                    added += 1
                } else {
                    try database.run("UPDATE message_version SET saved_at = ?4 WHERE id = (SELECT max(id) FROM message_version WHERE account = ?1 AND chat = ?2 AND message = ?3)", with: [id.account, id.chat, Int64(id.message), time])
                }
                if change != .edited {
                    try database.run("INSERT OR REPLACE INTO deletion (account, chat, message, noticed_at, missing) VALUES (?, ?, ?, ?, ?)", with: [id.account, id.chat, Int64(id.message), time, change == .missing ? 1 : 0])
                }
            }
            return added
        }
    }

    public func events(account: Int64, chat: Int64?, after last: ArchiveEvent.Position?, limit: Int) throws -> [ArchiveEvent] {
        let rows = try database.run("""
        SELECT v.chat, v.message, v.thread, v.album, v.author, v.author_name, v.chat_title, v.incoming, v.sent_at, v.edited_at, v.text, v.media,
            v.id, v.saved_at, v.important, n.text, n.media, d.noticed_at, d.missing
        FROM message_version v
        LEFT JOIN message_version n ON n.id = (SELECT min(id) FROM message_version WHERE account = v.account AND chat = v.chat AND message = v.message AND id > v.id)
        LEFT JOIN deletion d ON n.id IS NULL AND d.account = v.account AND d.chat = v.chat AND d.message = v.message
        WHERE v.account = ?1 AND (?2 IS NULL OR v.chat = ?2) AND (?3 IS NULL OR (v.saved_at, v.id) < (?3, ?4))
        ORDER BY v.saved_at DESC, v.id DESC LIMIT ?5
        """, with: [account, chat ?? NSNull(), last?.noticedAt ?? NSNull(), last?.version ?? NSNull(), limit])
        return try rows.map { row in
            let id = ArchivedMessage.ID(account: account, chat: row[0] as? Int64 ?? 0, message: Int32(clamping: row[1] as? Int64 ?? 0))
            return ArchiveEvent(
                position: .init(noticedAt: row[13] as? Int64 ?? 0, version: row[12] as? Int64 ?? 0),
                message: try Self.message(id, row[2 ..< 12]),
                next: try (row[15] as? String).map { .init(text: $0, media: try Self.media(row[16])) },
                deletion: (row[17] as? Int64).map { Deletion(noticedAt: $0, wasFoundMissing: row[18] as? Int64 == 1) },
                isImportant: row[14] as? Int64 == 1
            )
        }
    }

    public func setImportant(_ isImportant: Bool, version: Int64) throws {
        try database.run("UPDATE message_version SET important = ? WHERE id = ?", with: [isImportant ? 1 : 0, version])
    }

    @discardableResult
    public func noteRunning(now: Date = Date()) throws -> Bool {
        let time = Self.seconds(now)
        return try transaction {
            let last = try database.run("SELECT began FROM pause WHERE ended IS NULL", with: []).first?.first as? Int64
            if let last, time - last <= Self.shortestPause {
                try database.run("UPDATE pause SET began = ? WHERE ended IS NULL", with: [time])
                return false
            }
            try database.run("UPDATE pause SET ended = ? WHERE ended IS NULL", with: [time])
            try database.run("INSERT INTO pause (began, ended) VALUES (?, NULL)", with: [time])
            return last != nil
        }
    }

    public func pauses() throws -> [Pause] {
        return try database.run("SELECT began, ended FROM pause WHERE ended IS NOT NULL ORDER BY ended DESC", with: []).map {
            Pause(began: $0[0] as? Int64 ?? 0, ended: $0[1] as? Int64 ?? 0)
        }
    }

    public func keep(days: Int?, now: Date = Date()) throws {
        keepDays = days
        purgedAt = 0
        try purgeIfDue(Self.seconds(now))
    }

    public func versions(of id: ArchivedMessage.ID) throws -> [ArchivedMessage] {
        let rows = try database.run("""
        SELECT thread, album, author, author_name, chat_title, incoming, sent_at, edited_at, text, media
        FROM message_version WHERE account = ? AND chat = ? AND message = ? ORDER BY id
        """, with: [id.account, id.chat, Int64(id.message)])
        return try rows.map { try Self.message(id, $0[...]) }
    }

    private static func message(_ id: ArchivedMessage.ID, _ row: ArraySlice<Any>) throws -> ArchivedMessage {
        let row = Array(row)
        return ArchivedMessage(
            id: id,
            thread: row[0] as? Int64,
            album: row[1] as? Int64,
            author: row[2] as? Int64,
            authorName: row[3] as? String ?? "",
            chatTitle: row[4] as? String ?? "",
            isIncoming: row[5] as? Int64 == 1,
            sentAt: Int32(clamping: row[6] as? Int64 ?? 0),
            editedAt: (row[7] as? Int64).map(Int32.init(clamping:)),
            text: row[8] as? String ?? "",
            media: try media(row[9])
        )
    }

    private static func media(_ value: Any) throws -> [ArchivedMedia] {
        return try JSONDecoder().decode([ArchivedMedia].self, from: Data((value as? String ?? "[]").utf8))
    }

    public func deletion(of id: ArchivedMessage.ID) throws -> Deletion? {
        let rows = try database.run("SELECT noticed_at, missing FROM deletion WHERE account = ? AND chat = ? AND message = ?", with: [id.account, id.chat, Int64(id.message)])
        return rows.first.map { Deletion(noticedAt: $0[0] as? Int64 ?? 0, wasFoundMissing: $0[1] as? Int64 == 1) }
    }

    public func totals() throws -> Totals {
        return Totals(versions: try count("SELECT count(*) FROM message_version"), deletions: try count("SELECT count(*) FROM deletion"))
    }

    public func deleteEverything() throws {
        database.close()
        try FileManager.default.removeItem(at: directory)
    }

    private func purgeIfDue(_ time: Int64) throws {
        guard let keepDays, time - purgedAt >= Self.day else { return }
        let limit = time - Int64(keepDays) * Self.day
        try transaction {
            try database.run("DELETE FROM message_version WHERE saved_at < ?", with: [limit])
            try database.run("DELETE FROM deletion WHERE noticed_at < ?", with: [limit])
            try database.run("DELETE FROM pause WHERE ended < ?", with: [limit])
        }
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) where name.hasPrefix(Self.unreadablePrefix) {
            if let setAsideAt = Int64(name.dropFirst(Self.unreadablePrefix.count).prefix { $0.isNumber }), setAsideAt < limit {
                try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
        purgedAt = time
    }

    private func count(_ sql: String) throws -> Int {
        return try database.run(sql, with: []).first?.first as? Int ?? 0
    }

    private func transaction<Result>(_ work: () throws -> Result) throws -> Result {
        try database.run("BEGIN IMMEDIATE", with: [])
        do {
            let result = try work()
            try database.run("COMMIT", with: [])
            return result
        } catch {
            _ = try? database.run("ROLLBACK", with: [])
            throw error
        }
    }

    private static func seconds(_ date: Date) -> Int64 {
        return Int64(date.timeIntervalSince1970)
    }

    private static func openTwice(_ directory: URL, key: Data) throws -> ArchiveDatabase {
        do {
            return try open(directory, key: key)
        } catch {
            return try open(directory, key: key)
        }
    }

    private static func open(_ directory: URL, key: Data) throws -> ArchiveDatabase {
        let database = try ArchiveDatabase(path: directory.appendingPathComponent(fileName).path, key: key)
        for sql in [
            "SELECT count(*) FROM sqlite_master",
            "PRAGMA journal_mode = WAL",
            """
            CREATE TABLE IF NOT EXISTS message_version (
                id INTEGER PRIMARY KEY,
                account INTEGER NOT NULL,
                chat INTEGER NOT NULL,
                message INTEGER NOT NULL,
                thread INTEGER,
                album INTEGER,
                author INTEGER,
                author_name TEXT NOT NULL,
                chat_title TEXT NOT NULL,
                incoming INTEGER NOT NULL,
                sent_at INTEGER NOT NULL,
                edited_at INTEGER,
                saved_at INTEGER NOT NULL,
                text TEXT NOT NULL,
                media TEXT NOT NULL
            )
            """,
            "CREATE INDEX IF NOT EXISTS message_version_message ON message_version (account, chat, message)",
            "CREATE INDEX IF NOT EXISTS message_version_saved_at ON message_version (saved_at)",
            """
            CREATE TABLE IF NOT EXISTS deletion (
                account INTEGER NOT NULL,
                chat INTEGER NOT NULL,
                message INTEGER NOT NULL,
                noticed_at INTEGER NOT NULL,
                missing INTEGER NOT NULL,
                PRIMARY KEY (account, chat, message)
            ) WITHOUT ROWID
            """,
            "CREATE TABLE IF NOT EXISTS pause (began INTEGER NOT NULL, ended INTEGER)",
            "PRAGMA user_version = 1",
        ] {
            try database.run(sql, with: [])
        }
        if try database.run("SELECT 1 FROM pragma_table_info('message_version') WHERE name = 'important'", with: []).isEmpty {
            try database.run("ALTER TABLE message_version ADD COLUMN important INTEGER NOT NULL DEFAULT 0", with: [])
        }
        guard try database.run("PRAGMA quick_check(1)", with: []).first?.first as? String == "ok" else {
            throw NSError(domain: "ArchiveStore", code: unreadableCodes[0])
        }
        return database
    }

    private static func setAside(_ directory: URL, now: Date) throws {
        let name = "\(unreadablePrefix)\(seconds(now))-\(UUID().uuidString.prefix(8)).db"
        for suffix in ["", "-wal", "-shm"] {
            let file = directory.appendingPathComponent(fileName + suffix)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent(name + suffix))
        }
    }
}
