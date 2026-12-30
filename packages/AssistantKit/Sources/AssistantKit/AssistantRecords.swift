import Foundation

public enum RiskAnswer: String {
    case helped, falseAlarm, dismissed
}

public struct RiskCounts: Equatable {
    public var shown = 0
    public var helped = 0
    public var falseAlarms = 0

    public init(shown: Int = 0, helped: Int = 0, falseAlarms: Int = 0) {
        self.shown = shown
        self.helped = helped
        self.falseAlarms = falseAlarms
    }
}

public struct ShownWarning: Equatable {
    public var warning: RiskWarning
    public var hasHelped: Bool

    public init(warning: RiskWarning, hasHelped: Bool = false) {
        self.warning = warning
        self.hasHelped = hasHelped
    }
}

extension ArchiveStore {
    static let warningTables = [
        """
        CREATE TABLE IF NOT EXISTS warning (
            account INTEGER NOT NULL,
            chat INTEGER NOT NULL,
            message INTEGER NOT NULL,
            rule TEXT NOT NULL,
            shown_at INTEGER NOT NULL,
            answer TEXT,
            answered_at INTEGER,
            PRIMARY KEY (account, chat, message, rule)
        ) WITHOUT ROWID
        """,
        "CREATE TABLE IF NOT EXISTS quiet_rule (account INTEGER NOT NULL, chat INTEGER NOT NULL, rule TEXT NOT NULL, PRIMARY KEY (account, chat, rule)) WITHOUT ROWID",
    ]

    public func show(_ warnings: [RiskWarning], account: Int64, chat: Int64, now: Date = Date()) throws -> [ShownWarning] {
        guard !warnings.isEmpty, !isExcluded(chat, account: account) else { return [] }
        let known = try database.run("SELECT message, rule, answer, answered_at FROM warning WHERE account = ? AND chat = ?", with: [account, chat])
        var answers = [String: (answer: RiskAnswer?, at: Int64)]()
        for row in known {
            guard let message = row[0] as? Int64, let rule = row[1] as? String else { continue }
            answers["\(message) \(rule)"] = ((row[2] as? String).flatMap(RiskAnswer.init), row[3] as? Int64 ?? 0)
        }
        let shown = warnings.compactMap { warning -> ShownWarning? in
            guard let known = answers["\(warning.message) \(warning.rule.rawValue)"], let answer = known.answer, Int64(warning.changedAt) <= known.at else { return ShownWarning(warning: warning) }
            return answer == .helped ? ShownWarning(warning: warning, hasHelped: true) : nil
        }
        let new = shown.map(\.warning).filter { answers["\($0.message) \($0.rule.rawValue)"] == nil }
        if !new.isEmpty {
            try transaction {
                for warning in new {
                    try database.run("INSERT OR IGNORE INTO warning (account, chat, message, rule, shown_at) VALUES (?, ?, ?, ?, ?)", with: [account, chat, Int64(warning.message), warning.rule.rawValue, Self.seconds(now)])
                }
            }
        }
        return shown
    }

    public func answer(_ answer: RiskAnswer, message: ArchivedMessage.ID, rule: RiskRule, now: Date = Date()) throws {
        try database.run("""
        INSERT INTO warning (account, chat, message, rule, shown_at, answer, answered_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?5)
        ON CONFLICT (account, chat, message, rule) DO UPDATE SET answer = ?6, answered_at = ?5
        """, with: [message.account, message.chat, Int64(message.message), rule.rawValue, Self.seconds(now), answer.rawValue])
    }

    public func riskCounts() throws -> [RiskRule: RiskCounts] {
        let rows = try database.run("SELECT rule, count(*), sum(answer IS 'helped'), sum(answer IS 'falseAlarm') FROM warning GROUP BY rule", with: [])
        return Dictionary(uniqueKeysWithValues: rows.compactMap { row in
            (row[0] as? String).flatMap(RiskRule.init).map { ($0, RiskCounts(shown: row[1] as? Int ?? 0, helped: row[2] as? Int ?? 0, falseAlarms: row[3] as? Int ?? 0)) }
        })
    }

    public func quietRules(account: Int64, chat: Int64) throws -> Set<RiskRule> {
        return Set(try database.run("SELECT rule FROM quiet_rule WHERE account = ? AND chat = ?", with: [account, chat]).compactMap { ($0[0] as? String).flatMap(RiskRule.init) })
    }

    public func setQuiet(_ isQuiet: Bool, rule: RiskRule, account: Int64, chat: Int64) throws {
        let sql = isQuiet ? "INSERT OR IGNORE INTO quiet_rule (account, chat, rule) VALUES (?, ?, ?)" : "DELETE FROM quiet_rule WHERE account = ? AND chat = ? AND rule = ?"
        try database.run(sql, with: [account, chat, rule.rawValue])
    }
}
