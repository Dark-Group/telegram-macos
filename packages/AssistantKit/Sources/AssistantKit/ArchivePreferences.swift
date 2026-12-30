public struct ArchiveChatNumbers: Hashable {
    public var chat: Int64
    public var formerly: Int64?

    public init(_ chat: Int64, formerly: Int64? = nil) {
        self.chat = chat
        self.formerly = formerly == chat ? nil : formerly
    }

    public var all: [Int64] {
        return [chat] + (formerly.map { [$0] } ?? [])
    }

    public static func compare(_ known: [ArchiveChatNumbers], with picked: Set<Int64>) -> (added: Set<Int64>, removed: [ArchiveChatNumbers]) {
        return (picked.subtracting(known.map(\.chat)), known.filter { !picked.contains($0.chat) })
    }
}

public struct ArchiveExclusion: Codable, Hashable {
    public static let secondsUntilDeletion: Int64 = 7 * 24 * 60 * 60
    public static let atOnce: Int64 = 0

    public var account: Int64
    public var chat: Int64
    public var formerly: Int64?
    public var excludedAt: Int64?

    enum CodingKeys: String, CodingKey {
        case account = "a"
        case chat = "c"
        case formerly = "f"
        case excludedAt = "t"
    }

    public init(account: Int64, chat: ArchiveChatNumbers, excludedAt: Int64?) {
        self.account = account
        self.chat = chat.chat
        formerly = chat.formerly
        self.excludedAt = excludedAt
    }

    public var numbers: ArchiveChatNumbers {
        return .init(chat, formerly: formerly)
    }

    public func includes(_ number: Int64) -> Bool {
        return chat == number || formerly == number
    }

    func isDue(at serverTime: Int64) -> Bool {
        return excludedAt.map { serverTime - $0 >= Self.secondsUntilDeletion } ?? false
    }
}

public struct ArchivePreferences: Equatable {
    public struct Choice: Codable, Equatable {
        public var account: Int64
        public var chats: [Int64]

        enum CodingKeys: String, CodingKey {
            case account = "a"
            case chats = "c"
        }
    }

    public static let keepChoices = [30, 90, 180, 365]

    public var isOn: Bool
    public var keepDays: Int
    public var choices: [Choice]
    public var ruleChoices: [RiskRule: Bool]
    public var hasPanel: Bool
    public var exclusions: [ArchiveExclusion]

    public init(isOn: Bool, keepDays: Int = 365, choices: [Choice] = [], ruleChoices: [RiskRule: Bool] = [:], hasPanel: Bool = true, exclusions: [ArchiveExclusion] = []) {
        self.isOn = isOn
        self.keepDays = keepDays
        self.choices = choices
        self.ruleChoices = ruleChoices
        self.hasPanel = hasPanel
        self.exclusions = exclusions
    }

    public var rules: Set<RiskRule> {
        return isOn ? Set(RiskRule.allCases.filter { ruleChoices[$0] ?? $0.isOnAtFirst }) : []
    }

    public func chosenChats(account: Int64) -> [Int64]? {
        return choices.first { $0.account == account }?.chats
    }

    public func excludes(account: Int64, chat: Int64, formerly: Int64? = nil) -> Bool {
        return exclusions.contains { $0.account == account && ($0.includes(chat) || formerly.map($0.includes) == true) }
    }

    public func saves(account: Int64, chat: Int64, formerly: Int64? = nil) -> Bool {
        if excludes(account: account, chat: chat, formerly: formerly) { return false }
        guard let chosen = chosenChats(account: account) else { return true }
        return chosen.contains(chat) || formerly.map(chosen.contains) == true
    }
}

private extension ArchivePreferences {
    mutating func removeExclusions(of numbers: [Int64], account: Int64) {
        let numbers = Set(numbers)
        exclusions.removeAll { $0.account == account && !numbers.isDisjoint(with: $0.numbers.all) }
    }

    mutating func renewExclusions(_ found: [ArchiveChatNumbers], account: Int64, at time: Int64?) {
        for index in exclusions.indices where exclusions[index].account == account {
            let known = exclusions[index]
            let numbers = found.first { $0.all.contains(where: known.includes) } ?? known.numbers
            if !numbers.all.allSatisfy(known.includes) {
                exclusions[index] = .init(account: account, chat: numbers, excludedAt: time)
            } else if known.excludedAt == nil {
                exclusions[index].excludedAt = time
            }
        }
        let latest = Dictionary(grouping: exclusions.filter { $0.account == account }, by: \.chat).mapValues { same in
            same.contains { $0.excludedAt == nil } ? nil : same.compactMap(\.excludedAt).max()
        }
        var seen = Set<Int64>()
        exclusions = exclusions.compactMap { exclusion in
            guard exclusion.account == account else { return exclusion }
            guard seen.insert(exclusion.chat).inserted else { return nil }
            let numbers = exclusions.first { $0.account == account && $0.chat == exclusion.chat && $0.formerly != nil }?.numbers ?? exclusion.numbers
            return .init(account: account, chat: numbers, excludedAt: latest[exclusion.chat] ?? nil)
        }
    }
}

public enum ArchivePreferenceChange: Equatable {
    case turnOn
    case turnOff
    case keepDays(Int)
    case saveAllChats(account: Int64)
    case saveOnly([Int64], account: Int64, formerly: [Int64] = [])
    case changeExclusions(add: [ArchiveChatNumbers], remove: [Int64], account: Int64, at: Int64?)
    case renewExclusions([ArchiveChatNumbers], account: Int64, at: Int64?)
    case deleteEverything
    case useRule(RiskRule, Bool)
    case showPanel(Bool)

    public func weakens(_ preferences: ArchivePreferences) -> Bool {
        switch self {
        case .turnOn, .saveAllChats, .useRule, .showPanel, .renewExclusions: return false
        case .turnOff: return preferences.isOn
        case .deleteEverything: return true
        case let .keepDays(days): return days < preferences.keepDays
        case let .changeExclusions(added, _, account, time):
            return added.contains { time == ArchiveExclusion.atOnce || !preferences.excludes(account: account, chat: $0.chat, formerly: $0.formerly) }
        case let .saveOnly(chats, account, _):
            guard let chosen = preferences.chosenChats(account: account) else { return true }
            return !Set(chosen).isSubset(of: chats)
        }
    }

    public func apply(to preferences: inout ArchivePreferences) {
        switch self {
        case .turnOn: preferences.isOn = true
        case .turnOff: preferences.isOn = false
        case .deleteEverything: break
        case let .keepDays(days):
            if ArchivePreferences.keepChoices.contains(days) { preferences.keepDays = days }
        case let .saveAllChats(account): preferences.choices.removeAll { $0.account == account }
        case let .saveOnly(chats, account, formerly):
            preferences.choices.removeAll { $0.account == account }
            preferences.choices.append(.init(account: account, chats: chats))
            preferences.removeExclusions(of: chats + formerly, account: account)
        case let .changeExclusions(added, removed, account, time):
            preferences.removeExclusions(of: removed + added.flatMap(\.all), account: account)
            preferences.exclusions += added.map { .init(account: account, chat: $0, excludedAt: time) }
        case let .renewExclusions(found, account, time): preferences.renewExclusions(found, account: account, at: time)
        case let .useRule(rule, isUsed): preferences.ruleChoices[rule] = isUsed
        case let .showPanel(isShown): preferences.hasPanel = isShown
        }
    }
}
