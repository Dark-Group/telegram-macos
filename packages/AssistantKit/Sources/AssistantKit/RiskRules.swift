public enum RiskRule: String, CaseIterable {
    case cardChanged, editedAfterReply, priceChanged, promiseDeleted, prepaymentPressure, cardBeforeSending, sumBeforeSending

    public var isOnAtFirst: Bool {
        switch self {
        case .cardChanged, .editedAfterReply, .priceChanged, .cardBeforeSending: return true
        case .promiseDeleted, .prepaymentPressure, .sumBeforeSending: return false
        }
    }
}

public struct DealMessage {
    public struct Version {
        public var text: DealText
        public var since: Int32

        public init(text: DealText, since: Int32) {
            self.text = text
            self.since = since
        }
    }

    public var id: Int32
    public var isIncoming: Bool
    public var isForwarded: Bool
    public var sentAt: Int32
    public var versions: [Version]
    public var deletedAt: Int32?

    public init(id: Int32, isIncoming: Bool, isForwarded: Bool = false, sentAt: Int32, versions: [Version], deletedAt: Int32? = nil) {
        self.id = id
        self.isIncoming = isIncoming
        self.isForwarded = isForwarded
        self.sentAt = sentAt
        self.versions = versions
        self.deletedAt = deletedAt
    }

    var text: DealText { versions.last?.text ?? DealText("") }
    var settledText: DealText { versions.last { $0.since <= sentAt + RiskRules.correctionTime }?.text ?? versions.first?.text ?? DealText("") }
}

public struct RiskWarning: Equatable {
    public enum Fact: Equatable {
        case card(new: String, old: String, seenAt: Int32)
        case price(old: [DealAmount], new: [DealAmount])
        case otherMeaning
        case deleted([DealPromise], [DealAmount])
        case pressure
    }

    public var rule: RiskRule
    public var message: Int32
    public var sentAt: Int32
    public var changedAt: Int32
    public var source: Int32
    public var fact: Fact
}

public enum RiskRules {
    static let correctionTime: Int32 = 2 * 60
    static let sameSetTime: Int32 = 10 * 60
    static let pressureTime: Int32 = 30 * 60
    static let quietTime: Int32 = 24 * 60 * 60

    public static func warnings(in messages: [DealMessage], rules: Set<RiskRule>) -> [RiskWarning] {
        let messages = messages.sorted { ($0.sentAt, $0.id) < ($1.sentAt, $1.id) }
        var found = [RiskWarning]()
        if rules.contains(.cardChanged) { found += changedCards(messages) }
        if rules.contains(.editedAfterReply) || rules.contains(.priceChanged) { found += edits(messages, rules) }
        let isDeal = messages.contains { $0.versions.contains { $0.text.isAboutDeal } }
        if isDeal, rules.contains(.promiseDeleted) { found += deletedPromises(messages) }
        if isDeal, rules.contains(.prepaymentPressure) { found += pressure(messages) }
        var strongest = [Int32: RiskWarning]()
        for warning in found where strongest[warning.message] == nil { strongest[warning.message] = warning }
        return strongest.values.sorted { ($0.changedAt, $0.message) > ($1.changedAt, $1.message) }
    }

    private struct ShownCard {
        var card: DealCard
        var message: Int32
        var sentAt: Int32
        var at: Int32
    }

    private static func changedCards(_ messages: [DealMessage]) -> [RiskWarning] {
        let replies = messages.filter { !$0.isIncoming }.map(\.sentAt)
        var shown = [(card: ShownCard, replaced: DealCard?)]()
        for message in messages where message.isIncoming {
            var known = Set<DealCard>()
            for (place, version) in message.versions.enumerated() {
                let older = place > 0 ? message.versions[place - 1].text.cards : []
                for card in version.text.cards where known.insert(card).inserted {
                    let replaced = older.first { !version.text.cards.contains($0) }
                    let isCorrection = place > 0 && version.since - message.sentAt <= correctionTime && !hasReply(replies, after: message.sentAt, before: version.since)
                    shown.append((ShownCard(card: card, message: message.id, sentAt: message.sentAt, at: version.since), isCorrection ? nil : replaced))
                }
            }
        }
        shown.sort { $0.card.at < $1.card.at }
        var warnings = [RiskWarning]()
        var last = [DealCard: ShownCard]()
        var latest: ShownCard?
        for (now, replaced) in shown {
            defer {
                last[now.card] = now
                latest = now
            }
            guard last[now.card] == nil, let before = (replaced.flatMap { last[$0] }) ?? latest else { continue }
            let isSameSet = replaced == nil && now.at - before.at <= sameSetTime && !hasReply(replies, after: before.at, before: now.at)
            guard !isSameSet else { continue }
            warnings.append(RiskWarning(rule: .cardChanged, message: now.message, sentAt: now.sentAt, changedAt: now.at, source: before.message, fact: .card(new: now.card.lastDigits, old: before.card.lastDigits, seenAt: before.at)))
        }
        return warnings
    }

    private static func hasReply(_ replies: [Int32], after start: Int32, before end: Int32) -> Bool {
        var low = 0
        var high = replies.count
        while low < high {
            let middle = (low + high) / 2
            if replies[middle] < start { low = middle + 1 } else { high = middle }
        }
        return low < replies.count && replies[low] < end
    }

    private static func edits(_ messages: [DealMessage], _ rules: Set<RiskRule>) -> [RiskWarning] {
        let replies = messages.filter { !$0.isIncoming }.map(\.sentAt)
        return messages.compactMap { message in
            guard message.isIncoming, message.deletedAt == nil, message.versions.count > 1, let now = message.versions.last else { return nil }
            let answered = message.versions.indices.dropLast().last { hasReply(replies, after: message.versions[$0].since, before: message.versions[$0 + 1].since) }
            if rules.contains(.editedAfterReply), let answered, now.text.changesMeaning(of: message.versions[answered].text) {
                let old = message.versions[answered].text
                let isPrice = !old.amounts.isEmpty && !now.text.amounts.isEmpty && !now.text.namesSameAmounts(as: old)
                return RiskWarning(rule: .editedAfterReply, message: message.id, sentAt: message.sentAt, changedAt: now.since, source: message.id, fact: isPrice ? .price(old: old.amounts, new: now.text.amounts) : .otherMeaning)
            }
            let settled = message.settledText
            guard rules.contains(.priceChanged), !settled.amounts.isEmpty, !now.text.amounts.isEmpty, !now.text.namesSameAmounts(as: settled) else { return nil }
            return RiskWarning(rule: .priceChanged, message: message.id, sentAt: message.sentAt, changedAt: now.since, source: message.id, fact: .price(old: settled.amounts, new: now.text.amounts))
        }
    }

    private static func deletedPromises(_ messages: [DealMessage]) -> [RiskWarning] {
        return messages.enumerated().compactMap { place, message in
            guard message.isIncoming, !message.isForwarded, let deletedAt = message.deletedAt, message.text.hasPromise else { return nil }
            let isRepeated = messages[(place + 1)...].contains { $0.isIncoming && $0.deletedAt == nil && $0.text.keepsPromises(of: message.text) }
            guard !isRepeated else { return nil }
            return RiskWarning(rule: .promiseDeleted, message: message.id, sentAt: message.sentAt, changedAt: deletedAt, source: message.id, fact: .deleted(message.text.promises, message.text.amounts))
        }
    }

    private static func pressure(_ messages: [DealMessage]) -> [RiskWarning] {
        var prepayment: DealMessage?
        var pressure: DealMessage?
        var warnedAt = Int32.min
        return messages.compactMap { message in
            guard message.isIncoming, !message.isForwarded, message.deletedAt == nil else { return nil }
            let text = message.text
            if text.namesPrepayment { prepayment = message }
            if text.pressesForTime { pressure = message }
            guard text.namesPrepayment || text.pressesForTime, let prepayment, let pressure, abs(prepayment.sentAt - pressure.sentAt) <= pressureTime else { return nil }
            guard warnedAt == .min || message.sentAt - warnedAt > quietTime else { return nil }
            warnedAt = message.sentAt
            let earlier = prepayment.id == message.id ? pressure : prepayment
            return RiskWarning(rule: .prepaymentPressure, message: message.id, sentAt: message.sentAt, changedAt: message.sentAt, source: earlier.id, fact: .pressure)
        }
    }
}

public struct SendingCheck {
    public struct Question: Equatable {
        public enum Fact: Equatable {
            case card(new: String, known: String)
            case sum(new: DealAmount, agreed: DealAmount)
        }

        public var rule: RiskRule
        public var fact: Fact
    }

    static let mostDifferentDigits = 3
    static let agreementTime: Int32 = 14 * 24 * 60 * 60

    private var cards = [DealCard: Set<Int32>]()
    private var named = [(amount: DealAmount, isIncoming: Bool, at: Int32)]()
    private var agreement: (amount: DealAmount, at: Int32)?

    public init() {}

    public init(_ messages: [DealMessage]) {
        for message in messages.sorted(by: { ($0.sentAt, $0.id) < ($1.sentAt, $1.id) }) { note(message) }
    }

    public mutating func note(_ message: DealMessage) {
        guard message.deletedAt == nil, !message.isForwarded else { return }
        for card in message.versions.flatMap(\.text.cards) { cards[card, default: []].insert(message.id) }
        for amount in message.settledText.amounts {
            if let agreement, message.isIncoming, !agreement.amount.isSame(as: amount), agreement.amount.isComparable(to: amount) { self.agreement = nil }
            if named.contains(where: { $0.isIncoming != message.isIncoming && $0.amount.isSame(as: amount) && message.sentAt - $0.at <= Self.agreementTime }) {
                agreement = (amount, message.sentAt)
            }
            named.append((amount, message.isIncoming, message.sentAt))
        }
        if named.count > 200 { named.removeFirst(100) }
    }

    public func agreedAmount(at time: Int32) -> DealAmount? {
        return agreement.flatMap { time - $0.at <= Self.agreementTime ? $0.amount : nil }
    }

    public func question(_ text: DealText, at time: Int32, rules: Set<RiskRule>, editing message: Int32? = nil) -> Question? {
        if rules.contains(.cardBeforeSending), !text.cards.isEmpty {
            let cards = self.cards.filter { $0.value != message.map { [$0] } }.keys
            for card in text.cards where !cards.contains(card) {
                if let known = cards.filter({ $0.differences(from: card) <= Self.mostDifferentDigits }).min(by: { ($0.differences(from: card), $0.digits) < ($1.differences(from: card), $1.digits) }) {
                    return Question(rule: .cardBeforeSending, fact: .card(new: card.lastDigits, known: known.lastDigits))
                }
            }
        }
        if rules.contains(.sumBeforeSending), let agreed = agreedAmount(at: time), let amount = text.amounts.first, text.amounts.count == 1, amount.isComparable(to: agreed), !amount.isSame(as: agreed) {
            return Question(rule: .sumBeforeSending, fact: .sum(new: amount, agreed: agreed))
        }
        return nil
    }
}

public enum UnansweredQuestion: Equatable {
    case waitsForYou(message: Int32, askedAt: Int32)
    case youWait(message: Int32, askedAt: Int32)

    public struct Message {
        public var id: Int32
        public var isIncoming: Bool
        public var sentAt: Int32
        public var asksQuestion: Bool
        public var hasYourReaction: Bool

        public init(id: Int32, isIncoming: Bool, sentAt: Int32, asksQuestion: Bool, hasYourReaction: Bool = false) {
            self.id = id
            self.isIncoming = isIncoming
            self.sentAt = sentAt
            self.asksQuestion = asksQuestion
            self.hasYourReaction = hasYourReaction
        }
    }

    static let yourTime: Int32 = 3 * 60 * 60
    static let theirTime: Int32 = 24 * 60 * 60
    static let mostTime: Int32 = 14 * 24 * 60 * 60

    public var message: Int32 {
        switch self {
        case let .waitsForYou(message, _), let .youWait(message, _): return message
        }
    }

    public var askedAt: Int32 {
        switch self {
        case let .waitsForYou(_, askedAt), let .youWait(_, askedAt): return askedAt
        }
    }

    public static func find(newestFirst messages: [Message], now: Int32) -> UnansweredQuestion? {
        guard let last = messages.first else { return nil }
        let run = messages.prefix { $0.isIncoming == last.isIncoming }
        guard !run.contains(where: \.hasYourReaction), let asked = run.last(where: \.asksQuestion) else { return nil }
        let age = now - asked.sentAt
        guard age >= (last.isIncoming ? yourTime : theirTime), age <= mostTime else { return nil }
        return last.isIncoming ? .waitsForYou(message: asked.id, askedAt: asked.sentAt) : .youWait(message: asked.id, askedAt: asked.sentAt)
    }
}
