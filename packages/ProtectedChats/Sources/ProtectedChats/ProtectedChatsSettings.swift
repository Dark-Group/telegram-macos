import Foundation

public struct ProtectedChatsSettings: Codable, Equatable {
    public static let times: [Int32] = [1, 5, 15]

    public var isOn = false
    public var protectsArchive = false
    public private(set) var minutes: Int32 = 5
    private var accounts: [Account] = []
    private var lockedAccounts: [Account] = []

    private struct Account: Codable, Equatable {
        let id: Int64
        var chats: [Int64]

        private enum CodingKeys: String, CodingKey {
            case id = "u"
            case chats = "c"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case isOn = "o"
        case minutes = "m"
        case accounts = "a"
        case lockedAccounts = "l"
        case protectsArchive = "r"
    }

    public init() {
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try container.decodeIfPresent(Int32.self, forKey: .isOn) == 1
        protectsArchive = try container.decodeIfPresent(Int32.self, forKey: .protectsArchive) == 1
        let stored = try container.decodeIfPresent(Int32.self, forKey: .minutes) ?? minutes
        minutes = Self.times.contains(stored) ? stored : minutes
        accounts = try container.decodeIfPresent([Account].self, forKey: .accounts) ?? []
        lockedAccounts = try container.decodeIfPresent([Account].self, forKey: .lockedAccounts) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Int32(isOn ? 1 : 0), forKey: .isOn)
        try container.encode(Int32(protectsArchive ? 1 : 0), forKey: .protectsArchive)
        try container.encode(minutes, forKey: .minutes)
        try container.encode(accounts, forKey: .accounts)
        try container.encode(lockedAccounts, forKey: .lockedAccounts)
    }

    public var count: Int {
        return accounts.reduce(0) { $0 + $1.chats.count }
    }

    public var lockedCount: Int {
        return lockedAccounts.reduce(0) { $0 + $1.chats.count }
    }

    public var protectsSomething: Bool {
        return protectsArchive || count + lockedCount > 0
    }

    public var accountIds: [Int64] {
        return accounts.map(\.id)
    }

    public func chats(of account: Int64) -> [Int64] {
        return Self.chats(of: account, in: accounts)
    }

    public func locked(of account: Int64) -> [Int64] {
        return Self.chats(of: account, in: lockedAccounts)
    }

    public mutating func set(_ chats: [Int64], of account: Int64) {
        Self.set(chats, of: account, in: &accounts)
        let hidden = Set(self.chats(of: account))
        Self.set(locked(of: account).filter { !hidden.contains($0) }, of: account, in: &lockedAccounts)
    }

    public mutating func setLocked(_ chats: [Int64], of account: Int64) {
        Self.set(chats, of: account, in: &lockedAccounts)
        let locked = Set(self.locked(of: account))
        Self.set(self.chats(of: account).filter { !locked.contains($0) }, of: account, in: &accounts)
    }

    public mutating func removeAll() {
        accounts = []
        lockedAccounts = []
        protectsArchive = false
    }

    private static func chats(of account: Int64, in accounts: [Account]) -> [Int64] {
        return accounts.first { $0.id == account }?.chats ?? []
    }

    private static func set(_ chats: [Int64], of account: Int64, in accounts: inout [Account]) {
        var seen = Set<Int64>()
        let unique = chats.filter { seen.insert($0).inserted }
        if let index = accounts.firstIndex(where: { $0.id == account }) {
            accounts[index].chats = unique
        } else {
            accounts.append(Account(id: account, chats: unique))
        }
        accounts.removeAll { $0.chats.isEmpty }
    }

    @discardableResult
    public mutating func setMinutes(_ minutes: Int32) -> Bool {
        guard Self.times.contains(minutes) else { return false }
        self.minutes = minutes
        return true
    }
}

public struct ArchiveLock: Equatable {
    public private(set) var archived = Set<Int64>()
    public private(set) var left = Set<Int64>()
    private var stored = Set<Int64>()

    public init() {
    }

    public var unstored: Set<Int64> {
        return left.subtracting(stored)
    }

    public mutating func update(archived now: Set<Int64>, stored locked: Set<Int64>) {
        left = left.union(archived.subtracting(now)).subtracting(now).subtracting(stored.subtracting(locked))
        stored = left.intersection(locked)
        archived = now
    }
}
