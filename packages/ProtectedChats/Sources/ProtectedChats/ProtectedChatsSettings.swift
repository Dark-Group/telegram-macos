import Foundation

public struct ProtectedChatsSettings: Codable, Equatable {
    public static let times: [Int32] = [1, 5, 15]

    public var isOn = false
    public private(set) var minutes: Int32 = 5
    private var accounts: [Account] = []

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
    }

    public init() {
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try container.decodeIfPresent(Int32.self, forKey: .isOn) == 1
        let stored = try container.decodeIfPresent(Int32.self, forKey: .minutes) ?? minutes
        minutes = Self.times.contains(stored) ? stored : minutes
        accounts = try container.decodeIfPresent([Account].self, forKey: .accounts) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Int32(isOn ? 1 : 0), forKey: .isOn)
        try container.encode(minutes, forKey: .minutes)
        try container.encode(accounts, forKey: .accounts)
    }

    public var count: Int {
        return accounts.reduce(0) { $0 + $1.chats.count }
    }

    public var accountIds: [Int64] {
        return accounts.map(\.id)
    }

    public func chats(of account: Int64) -> [Int64] {
        return accounts.first { $0.id == account }?.chats ?? []
    }

    public mutating func set(_ chats: [Int64], of account: Int64) {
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
