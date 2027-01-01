import Foundation

public struct QuietChatsSettings: Codable, Equatable {
    public enum Level: Int32, CaseIterable {
        case readsItself = 1
        case showsNothing = 2
    }

    public var isOn = false
    public var showsArchiveTab = false
    private var accounts: [Account] = []

    private struct Account: Codable, Equatable {
        let id: Int64
        var reading: [Int64] = []
        var silent: [Int64] = []

        private enum CodingKeys: String, CodingKey {
            case id = "u"
            case reading = "r"
            case silent = "s"
        }

        subscript(level: Level) -> [Int64] {
            get { level == .readsItself ? reading : silent }
            set {
                if level == .readsItself { reading = newValue } else { silent = newValue }
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case isOn = "o"
        case showsArchiveTab = "t"
        case accounts = "a"
    }

    public init() {
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try container.decodeIfPresent(Int32.self, forKey: .isOn) == 1
        showsArchiveTab = try container.decodeIfPresent(Int32.self, forKey: .showsArchiveTab) == 1
        accounts = try container.decodeIfPresent([Account].self, forKey: .accounts) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Int32(isOn ? 1 : 0), forKey: .isOn)
        try container.encode(Int32(showsArchiveTab ? 1 : 0), forKey: .showsArchiveTab)
        try container.encode(accounts, forKey: .accounts)
    }

    public func chosen(of account: Int64, _ level: Level) -> [Int64] {
        return accounts.first { $0.id == account }?[level] ?? []
    }

    public func chats(of account: Int64, _ level: Level) -> [Int64] {
        return isOn ? chosen(of: account, level) : []
    }

    public func level(of chat: Int64, account: Int64) -> Level? {
        return Level.allCases.first { chats(of: account, $0).contains(chat) }
    }

    public func hasChats(_ level: Level) -> Bool {
        return accounts.contains { !$0[level].isEmpty }
    }

    public mutating func set(_ chats: [Int64], to level: Level?, account id: Int64) {
        var account = accounts.first { $0.id == id } ?? Account(id: id)
        let chats = chats.reduce(into: [Int64]()) { if !$0.contains($1) { $0.append($1) } }
        for other in Level.allCases {
            account[other].removeAll { chats.contains($0) && other != level }
        }
        if let level { account[level] += chats.filter { !account[level].contains($0) } }
        accounts.removeAll { $0.id == id }
        if !account.reading.isEmpty || !account.silent.isEmpty { accounts.append(account) }
    }

    public mutating func replace(_ old: Int64, with new: Int64?, account: Int64) {
        guard let level = Level.allCases.first(where: { chosen(of: account, $0).contains(old) }) else { return }
        set([old], to: nil, account: account)
        if let new, !Level.allCases.contains(where: { chosen(of: account, $0).contains(new) }) { set([new], to: level, account: account) }
    }
}

public enum QuietRead {
    public static func target(read: Int32, top: Int32, mention: Int32?, gaps: [ClosedRange<Int32>]) -> Int32? {
        let unknown = gaps.filter { $0.upperBound > read }.map { max($0.lowerBound, read + 1) }
        let stop = (unknown + [mention].compactMap { $0 }.filter { $0 > read }).min()
        let last = min(top, stop.map { $0 - 1 } ?? top)
        return last > read ? last : nil
    }

    public static func wait(now: TimeInterval, last: TimeInterval?, first: TimeInterval, pause: TimeInterval) -> TimeInterval {
        guard let last, now >= last else { return first }
        return max(first, last + pause - now)
    }
}
