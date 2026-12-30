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

    public init(isOn: Bool, keepDays: Int = 365, choices: [Choice] = [], ruleChoices: [RiskRule: Bool] = [:], hasPanel: Bool = true) {
        self.isOn = isOn
        self.keepDays = keepDays
        self.choices = choices
        self.ruleChoices = ruleChoices
        self.hasPanel = hasPanel
    }

    public var rules: Set<RiskRule> {
        return isOn ? Set(RiskRule.allCases.filter { ruleChoices[$0] ?? $0.isOnAtFirst }) : []
    }

    public func chosenChats(account: Int64) -> [Int64]? {
        return choices.first { $0.account == account }?.chats
    }

    public func saves(account: Int64, chat: Int64) -> Bool {
        return chosenChats(account: account)?.contains(chat) ?? true
    }
}

public enum ArchivePreferenceChange: Equatable {
    case turnOn
    case turnOff
    case keepDays(Int)
    case saveAllChats(account: Int64)
    case saveOnly([Int64], account: Int64)
    case deleteEverything
    case useRule(RiskRule, Bool)
    case showPanel(Bool)

    public func weakens(_ preferences: ArchivePreferences) -> Bool {
        switch self {
        case .turnOn, .saveAllChats, .useRule, .showPanel: return false
        case .turnOff: return preferences.isOn
        case .deleteEverything: return true
        case let .keepDays(days): return days < preferences.keepDays
        case let .saveOnly(chats, account):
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
        case let .saveOnly(chats, account):
            preferences.choices.removeAll { $0.account == account }
            preferences.choices.append(.init(account: account, chats: chats))
        case let .useRule(rule, isUsed): preferences.ruleChoices[rule] = isUsed
        case let .showPanel(isShown): preferences.hasPanel = isShown
        }
    }
}
