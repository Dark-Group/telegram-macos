import ArchiveDatabase
import Foundation

public final class ArchiveStore {
    public struct Totals: Equatable {
        public var versions: Int
        public var deletions: Int
        public var photos = 0
    }

    public struct Contents: Equatable {
        public var records = 0
        public var photos = 0
        public var important = 0

        public init(records: Int = 0, photos: Int = 0, important: Int = 0) {
            self.records = records
            self.photos = photos
            self.important = important
        }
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
    public static let mostPhotoBytes: Int64 = 1 << 30

    private static let fileName = "archive.db"
    private static let unreadablePrefix = "unreadable-"
    private static let unreadableCodes = [11, 26]
    private static let day: Int64 = 24 * 60 * 60
    private static let agedTables = ["message_version", "pause", "warning", "reminder"]

    private let directory: URL
    private let photoFiles: ArchivePhotoFiles
    private let mostPhotoBytes: Int64
    private var keepDays: Int?
    let database: ArchiveDatabase
    private var purgedAt: Int64 = 0
    private var exclusions: [ArchiveExclusion]
    private var purgedExclusions = Set<ArchiveExclusion>()

    public init(directory: URL, key: Data, keepDays: Int?, exclusions: [ArchiveExclusion] = [], mostPhotoBytes: Int64 = ArchiveStore.mostPhotoBytes, now: Date = Date()) throws {
        self.directory = directory
        self.keepDays = keepDays
        self.exclusions = exclusions
        self.mostPhotoBytes = mostPhotoBytes
        photoFiles = ArchivePhotoFiles(archive: directory, key: key)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            database = try Self.openTwice(directory, key: key)
        } catch let error as NSError where Self.unreadableCodes.contains(error.code) {
            try Self.setAside(directory, now: now)
            database = try Self.open(directory, key: key)
        }
        try? removeExcludedChats()
        removeLostPhotoFiles()
        try? emptyJournal()
    }

    public static func hasUnreadableFile(in directory: URL) -> Bool {
        return (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.contains { $0.hasPrefix(unreadablePrefix) } == true
    }

    public static func makeKey() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0 ..< 32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    @discardableResult
    public func save(_ messages: [ArchivedMessage], photos: [ArchivedMessage.ID: [ArchivePhotoSource]] = [:], as change: ArchiveChange, now: Date = Date()) throws -> Int {
        let time = Self.seconds(now)
        defer { try? removeExcludedChats() }
        let messages = messages.filter { !isExcluded($0.id.chat, account: $0.id.account) }
        guard !messages.isEmpty else { return 0 }
        var versions = [(version: Int64, message: ArchivedMessage.ID)]()
        let added = try transaction {
            var added = 0
            for message in messages {
                let (version, isNew) = try save(message, at: time)
                versions.append((version, message.id))
                added += isNew ? 1 : 0
                if change != .edited {
                    try database.run("INSERT OR REPLACE INTO deletion (account, chat, message, noticed_at, missing) VALUES (?, ?, ?, ?, ?)", with: [message.id.account, message.id.chat, Int64(message.id.message), time, change == .missing ? 1 : 0])
                }
            }
            return added
        }
        try? add(photos, to: versions)
        return added
    }

    private func add(_ photos: [ArchivedMessage.ID: [ArchivePhotoSource]], to versions: [(version: Int64, message: ArchivedMessage.ID)]) throws {
        guard !photos.isEmpty else { return }
        var bytes = try photoBytes()
        for (version, message) in versions {
            for source in photos[message] ?? [] {
                bytes += try autoreleasepool { try add(source, to: version) }
                if bytes > mostPhotoBytes {
                    try removePhotosAboveTheLimit()
                    bytes = try photoBytes()
                }
            }
        }
    }

    private func add(_ source: ArchivePhotoSource, to version: Int64) throws -> Int64 {
        let old = try database.run("SELECT file, small FROM photo WHERE version = ? AND place = ?", with: [version, source.place]).first
        if let old, source.isSmall || old[1] as? Int64 == 0 { return 0 }
        guard let data = source.load() else { return 0 }
        let file = try photoFiles.write(data)
        do {
            try database.run("INSERT OR REPLACE INTO photo (version, place, file, bytes, width, height, small) VALUES (?, ?, ?, ?, ?, ?, ?)", with: [version, source.place, file, data.count, source.width, source.height, source.isSmall ? 1 : 0])
        } catch {
            photoFiles.remove([file])
            throw error
        }
        if let old = old?[0] as? String { photoFiles.remove([old]) }
        return Int64(data.count)
    }

    private func photoBytes() throws -> Int64 {
        return try database.run("SELECT ifnull(sum(bytes), 0) FROM photo", with: []).first?.first as? Int64 ?? 0
    }

    private func save(_ message: ArchivedMessage, at time: Int64) throws -> (version: Int64, isNew: Bool) {
        let id = message.id
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let media = String(decoding: try encoder.encode(message.media), as: UTF8.self)
        let last = try database.run("SELECT id, text, media FROM message_version WHERE account = ? AND chat = ? AND message = ? ORDER BY id DESC LIMIT 1", with: [id.account, id.chat, Int64(id.message)]).first
        if let last, let version = last[0] as? Int64,
           ArchiveEvent.Content(text: last[1] as? String ?? "", media: try Self.media(last[2])).isSame(as: .init(text: message.text, media: message.media)) {
            try database.run("UPDATE message_version SET saved_at = ?, media = ?, counted_from = NULL WHERE id = ?", with: [time, media, version])
            return (version, false)
        }
        try database.run("""
        INSERT INTO message_version (account, chat, message, thread, album, author, author_name, chat_title, incoming, sent_at, edited_at, saved_at, text, media)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, with: [id.account, id.chat, Int64(id.message), message.thread ?? NSNull(), message.album ?? NSNull(), message.author ?? NSNull(), message.authorName, message.chatTitle, message.isIncoming ? 1 : 0, Int64(message.sentAt), message.editedAt.map(Int64.init) ?? NSNull(), time, message.text, media])
        return (Int64(try count("SELECT last_insert_rowid()")), true)
    }

    public func photo(_ file: String) -> Data? {
        return photoFiles.read(file)
    }

    private func photos(of versions: [Int64]) throws -> [Int64: [Int: ArchivedPhoto]] {
        guard !versions.isEmpty else { return [:] }
        var photos = [Int64: [Int: ArchivedPhoto]]()
        for row in try database.run("SELECT version, place, file, width, height, small FROM photo WHERE version IN (\(versions.map(String.init).joined(separator: ",")))", with: []) {
            guard let version = row[0] as? Int64, let place = row[1] as? Int, let file = row[2] as? String else { continue }
            guard photoFiles.exists(file) else { continue }
            photos[version, default: [:]][place] = ArchivedPhoto(file: file, width: row[3] as? Int ?? 0, height: row[4] as? Int ?? 0, isSmall: row[5] as? Int == 1)
        }
        return photos
    }

    private func addLaterPhotos(to media: inout [ArchivedMedia], of id: ArchivedMessage.ID, after version: Int64) throws {
        guard media.contains(where: { $0.id != nil && $0.photo == nil && $0.kind == .photo }) else { return }
        let later = try database.run("SELECT id, media FROM message_version WHERE account = ? AND chat = ? AND message = ? AND id > ? ORDER BY id", with: [id.account, id.chat, Int64(id.message), version])
        let photos = try photos(of: later.compactMap { $0[0] as? Int64 })
        for row in later {
            for (place, photo) in (row[0] as? Int64).flatMap({ photos[$0] }) ?? [:] {
                let known = try Self.media(row[1])
                guard known.indices.contains(place) else { continue }
                for index in media.indices where media[index].photo == nil && media[index].id != nil && media[index].id == known[place].id {
                    media[index].photo = photo
                }
            }
        }
    }

    private static func add(_ photos: [Int: ArchivedPhoto]?, to media: inout [ArchivedMedia]) {
        for (place, photo) in photos ?? [:] where media.indices.contains(place) {
            media[place].photo = photo
        }
    }

    private func removePhotosAboveTheLimit() throws {
        let files = try database.run("""
        SELECT file FROM (
            SELECT p.file, sum(p.bytes) OVER (ORDER BY v.saved_at DESC, v.id DESC, p.place DESC) AS total
            FROM photo p JOIN message_version v ON v.id = p.version
        ) WHERE total > ?
        """, with: [mostPhotoBytes]).compactMap { $0[0] as? String }
        try transaction {
            for file in files { try database.run("DELETE FROM photo WHERE file = ?", with: [file]) }
        }
        photoFiles.remove(files)
    }

    private func removeLostPhotoFiles() {
        let names = photoFiles.names()
        guard !names.isEmpty, let rows = try? database.run("SELECT file FROM photo", with: []) else { return }
        let known = Set(rows.compactMap { $0[0] as? String })
        photoFiles.remove(names.filter { !known.contains($0) })
    }

    public func events(account: Int64, chat: Int64?, message: Int32? = nil, after last: ArchiveEvent.Position?, limit: Int) throws -> [ArchiveEvent] {
        let rows = try database.run("""
        SELECT v.chat, v.message, v.thread, v.album, v.author, v.author_name, v.chat_title, v.incoming, v.sent_at, v.edited_at, v.text, v.media,
            v.id, v.saved_at, v.important, n.text, n.media, d.noticed_at, d.missing, n.id
        FROM message_version v
        LEFT JOIN message_version n ON n.id = (SELECT min(id) FROM message_version WHERE account = v.account AND chat = v.chat AND message = v.message AND id > v.id)
        LEFT JOIN deletion d ON n.id IS NULL AND d.account = v.account AND d.chat = v.chat AND d.message = v.message
        WHERE v.account = ?1 AND (?2 IS NULL OR v.chat = ?2) AND (?3 IS NULL OR (v.saved_at, v.id) < (?3, ?4)) AND (?6 IS NULL OR v.message = ?6)
            AND v.chat NOT IN (\(excludedChats(account: account).map(String.init).joined(separator: ",")))
        ORDER BY v.saved_at DESC, v.id DESC LIMIT ?5
        """, with: [account, chat ?? NSNull(), last?.noticedAt ?? NSNull(), last?.version ?? NSNull(), limit, message.map(Int64.init) ?? NSNull()])
        let photos = try photos(of: rows.flatMap { [$0[12], $0[19]].compactMap { $0 as? Int64 } })
        return try rows.map { row in
            let id = ArchivedMessage.ID(account: account, chat: row[0] as? Int64 ?? 0, message: Int32(clamping: row[1] as? Int64 ?? 0))
            var message = try Self.message(id, row[2 ..< 12])
            var next = try (row[15] as? String).map { ArchiveEvent.Content(text: $0, media: try Self.media(row[16])) }
            Self.add((row[12] as? Int64).flatMap { photos[$0] }, to: &message.media)
            if next != nil, let version = row[19] as? Int64 {
                Self.add(photos[version], to: &next!.media)
                try addLaterPhotos(to: &next!.media, of: id, after: version)
            }
            return ArchiveEvent(
                position: .init(noticedAt: row[13] as? Int64 ?? 0, version: row[12] as? Int64 ?? 0),
                message: message,
                next: next,
                deletion: (row[17] as? Int64).map { Deletion(noticedAt: $0, wasFoundMissing: row[18] as? Int64 == 1) },
                isImportant: row[14] as? Int64 == 1
            )
        }
    }

    func isExcluded(_ chat: Int64, account: Int64) -> Bool {
        return exclusions.contains { $0.account == account && $0.includes(chat) }
    }

    private func excludedChats(account: Int64) -> [Int64] {
        return exclusions.filter { $0.account == account }.flatMap(\.numbers.all)
    }

    public func chats() throws -> Set<Int64> {
        let found = Dictionary(grouping: try database.run("SELECT DISTINCT account, chat FROM message_version", with: [])) { $0[0] as? Int64 ?? 0 }
        return found.reduce(into: []) { chats, account in
            chats.formUnion(Set(account.value.compactMap { $0[1] as? Int64 }).subtracting(excludedChats(account: account.key)))
        }
    }

    public func contents(account: Int64) throws -> [Int64: Contents] {
        var contents = [Int64: Contents]()
        for row in try database.run("SELECT chat, count(*), sum(important) FROM message_version WHERE account = ? GROUP BY chat", with: [account]) {
            guard let chat = row[0] as? Int64 else { continue }
            contents[chat] = Contents(records: row[1] as? Int ?? 0, important: row[2] as? Int ?? 0)
        }
        for row in try database.run("SELECT v.chat, count(*) FROM photo p JOIN message_version v ON v.id = p.version WHERE v.account = ? GROUP BY v.chat", with: [account]) {
            guard let chat = row[0] as? Int64 else { continue }
            contents[chat]?.photos = row[1] as? Int ?? 0
        }
        return contents
    }

    public func remove(_ id: ArchivedMessage.ID) throws {
        try transaction {
            for table in ["message_version", "deletion"] {
                try database.run("DELETE FROM \(table) WHERE account = ? AND chat = ? AND message = ?", with: [id.account, id.chat, Int64(id.message)])
            }
            try database.run("DELETE FROM photo WHERE version NOT IN (SELECT id FROM message_version)", with: [])
        }
        removeLostPhotoFiles()
        try emptyJournal()
    }

    public func setImportant(_ isImportant: Bool, version: Int64) throws {
        try database.run("UPDATE message_version SET important = ? WHERE id = ?", with: [isImportant ? 1 : 0, version])
    }

    @discardableResult
    public func noteRunning(now: Date = Date()) throws -> Bool {
        let time = Self.seconds(now)
        defer { try? removeExcludedChats() }
        return try transaction {
            let last = try database.run("SELECT began FROM pause WHERE ended IS NULL", with: []).first?.first as? Int64
            if let last, time - last <= Self.shortestPause {
                try database.run("UPDATE pause SET began = ? WHERE ended IS NULL", with: [time])
                return false
            }
            try database.run("UPDATE pause SET ended = ?, counted_from = NULL WHERE ended IS NULL", with: [time])
            try database.run("INSERT INTO pause (began, ended) VALUES (?, NULL)", with: [time])
            return last != nil
        }
    }

    public func pauses() throws -> [Pause] {
        return try database.run("SELECT began, ended FROM pause WHERE ended IS NOT NULL ORDER BY ended DESC", with: []).map {
            Pause(began: $0[0] as? Int64 ?? 0, ended: $0[1] as? Int64 ?? 0)
        }
    }

    public func keep(days: Int?, except exclusions: [ArchiveExclusion] = []) throws {
        keepDays = days
        self.exclusions = exclusions
        purgedAt = 0
        purgedExclusions = []
        try removeExcludedChats()
    }

    public func removeExcludedChats() throws {
        try removeExcludedChats { $0.excludedAt == ArchiveExclusion.atOnce }
    }

    public func removeExcludedChats(serverTime: Int64) throws {
        try removeExcludedChats { $0.isDue(at: serverTime) }
    }

    private func removeExcludedChats(_ isDue: (ArchiveExclusion) -> Bool) throws {
        let due = Set(exclusions.filter(isDue)).subtracting(purgedExclusions)
        guard !due.isEmpty else { return }
        try transaction {
            for exclusion in due {
                for chat in exclusion.numbers.all {
                    let chosen: [Any] = [exclusion.account, chat]
                    try database.run("DELETE FROM photo WHERE version IN (SELECT id FROM message_version WHERE account = ? AND chat = ?)", with: chosen)
                    for table in ["message_version", "deletion", "warning", "quiet_rule"] {
                        try database.run("DELETE FROM \(table) WHERE account = ? AND chat = ?", with: chosen)
                    }
                }
            }
        }
        removeLostPhotoFiles()
        try emptyJournal()
        purgedExclusions.formUnion(due)
    }

    private func emptyJournal() throws {
        try database.run("PRAGMA wal_checkpoint(TRUNCATE)", with: [])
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
        return Totals(versions: try count("SELECT count(*) FROM message_version"), deletions: try count("SELECT count(*) FROM deletion"), photos: try count("SELECT count(*) FROM photo"))
    }

    public func deleteEverything() throws {
        database.close()
        try FileManager.default.removeItem(at: directory)
    }

    public func removeOld(serverTime: Int64) throws {
        guard let keepDays, serverTime - purgedAt >= Self.day else { return }
        let limit = serverTime - Int64(keepDays) * Self.day
        let setAside = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix(Self.unreadablePrefix) }
        try transaction {
            for table in Self.agedTables {
                try database.run("UPDATE \(table) SET counted_from = ? WHERE counted_from IS NULL", with: [serverTime])
            }
            for name in setAside {
                try database.run("INSERT OR IGNORE INTO set_aside (name, counted_from) VALUES (?, ?)", with: [name, serverTime])
            }
            try database.run("DELETE FROM message_version WHERE counted_from < ?", with: [limit])
            try database.run("DELETE FROM deletion WHERE NOT EXISTS (SELECT 1 FROM message_version v WHERE v.account = deletion.account AND v.chat = deletion.chat AND v.message = deletion.message)", with: [])
            try database.run("DELETE FROM pause WHERE ended IS NOT NULL AND counted_from < ?", with: [limit])
            try database.run("DELETE FROM warning WHERE counted_from < ?", with: [limit])
            try database.run("DELETE FROM reminder WHERE counted_from + CASE WHEN done_at IS NULL THEN max(due_at - created_at, 0) ELSE 0 END < ?", with: [limit])
            try database.run("DELETE FROM photo WHERE version NOT IN (SELECT id FROM message_version)", with: [])
        }
        removeLostPhotoFiles()
        let old = Set(try database.run("SELECT name FROM set_aside WHERE counted_from < ?", with: [limit]).compactMap { $0[0] as? String })
        for name in setAside where old.contains(name) && (try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))) != nil {
            try database.run("DELETE FROM set_aside WHERE name = ?", with: [name])
        }
        try emptyJournal()
        purgedAt = serverTime
    }

    private func count(_ sql: String) throws -> Int {
        return try database.run(sql, with: []).first?.first as? Int ?? 0
    }

    func transaction<Result>(_ work: () throws -> Result) throws -> Result {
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

    static func seconds(_ date: Date) -> Int64 {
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
            "PRAGMA secure_delete = ON",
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
            """
            CREATE TABLE IF NOT EXISTS photo (
                version INTEGER NOT NULL,
                place INTEGER NOT NULL,
                file TEXT NOT NULL,
                bytes INTEGER NOT NULL,
                width INTEGER NOT NULL,
                height INTEGER NOT NULL,
                small INTEGER NOT NULL,
                PRIMARY KEY (version, place)
            ) WITHOUT ROWID
            """,
            "CREATE TABLE IF NOT EXISTS set_aside (name TEXT PRIMARY KEY, counted_from INTEGER NOT NULL) WITHOUT ROWID",
            "PRAGMA user_version = 1",
        ] + warningTables + reminderTables {
            try database.run(sql, with: [])
        }
        if try database.run("SELECT 1 FROM pragma_table_info('message_version') WHERE name = 'important'", with: []).isEmpty {
            try database.run("ALTER TABLE message_version ADD COLUMN important INTEGER NOT NULL DEFAULT 0", with: [])
        }
        let known = Set(try database.run("SELECT name FROM pragma_table_info('reminder')", with: []).compactMap { $0[0] as? String })
        for column in reminderColumns where !known.contains(String(column.prefix { $0 != " " })) {
            try database.run("ALTER TABLE reminder ADD COLUMN \(column)", with: [])
        }
        for table in agedTables where try database.run("SELECT 1 FROM pragma_table_info('\(table)') WHERE name = 'counted_from'", with: []).isEmpty {
            try database.run("ALTER TABLE \(table) ADD COLUMN counted_from INTEGER", with: [])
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
        let photos = directory.appendingPathComponent(ArchivePhotoFiles.folder, isDirectory: true)
        if FileManager.default.fileExists(atPath: photos.path) {
            try FileManager.default.moveItem(at: photos, to: directory.appendingPathComponent("\(name).\(ArchivePhotoFiles.folder)"))
        }
    }
}
