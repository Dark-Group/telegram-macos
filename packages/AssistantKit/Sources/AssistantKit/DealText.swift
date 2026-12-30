import Foundation

public struct DealCard: Hashable {
    let digits: String

    public var lastDigits: String { String(digits.suffix(4)) }
    public var hasCheckDigit: Bool { Self.hasCheckDigit(digits) }

    init?(_ digits: String) {
        guard digits.utf8.count == 16 else { return nil }
        let isLocal = ["8600", "9860", "5614", "6262"].contains { digits.hasPrefix($0) }
        guard isLocal || (Self.isIssued(digits) && Self.hasCheckDigit(digits)) else { return nil }
        self.digits = digits
    }

    func differences(from other: DealCard) -> Int {
        return zip(digits.utf8, other.digits.utf8).filter { $0 != $1 }.count
    }

    private static func isIssued(_ digits: String) -> Bool {
        guard let start = Int(digits.prefix(4)) else { return false }
        return digits.hasPrefix("4") || 5100 ... 5599 ~= start || 2221 ... 2720 ~= start || 2200 ... 2204 ~= start || 6200 ... 6299 ~= start
    }

    private static func hasCheckDigit(_ digits: String) -> Bool {
        let sum = digits.utf8.reversed().enumerated().reduce(0) { sum, item in
            let digit = Int(item.element) - 48
            let doubled = item.offset % 2 == 1 ? digit * 2 : digit
            return sum + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }
}

public struct DealAmount: Hashable {
    public enum Currency: String {
        case sum, dollar, euro, ruble
    }

    public var hundredths: Int64
    public var currency: Currency?

    public init(hundredths: Int64, currency: Currency? = nil) {
        self.hundredths = hundredths
        self.currency = currency
    }

    public init(_ value: Int64, _ currency: Currency? = nil) {
        self.init(hundredths: value * 100, currency: currency)
    }

    func isSame(as other: DealAmount) -> Bool {
        return hundredths == other.hundredths && (currency == nil || other.currency == nil || currency == other.currency)
    }

    func isComparable(to other: DealAmount) -> Bool {
        return currency == other.currency || (currency ?? .sum) == (other.currency ?? .sum)
    }
}

public enum DealPromise: String, CaseIterable {
    case guarantee, refund, delivery
}

public struct DealText: Equatable {
    static let mostScalars = 6_000
    static let mostCards = 10
    static let mostAmounts = 20

    public private(set) var cards = [DealCard]()
    public private(set) var amounts = [DealAmount]()
    public private(set) var promises = [DealPromise]()
    public private(set) var asksQuestion = false
    private(set) var numbers = Set<String>()
    private(set) var days = Set<String>()
    private(set) var negations = 0
    private(set) var namesPrepayment = false
    private(set) var pressesForTime = false

    public init(_ text: String) {
        guard !text.isEmpty else { return }
        var scanner = DealScanner(DealWords.folded(text, limit: Self.mostScalars))
        scanner.scan()
        let words = scanner.words
        var reader = DealNumberReader(tokens: scanner.tokens)
        reader.read()
        cards = Array(scanner.cards.prefix(Self.mostCards))
        amounts = Array(reader.amounts.prefix(Self.mostAmounts))
        numbers = scanner.marks.union(reader.numbers)
        guard !words.isEmpty || scanner.hasQuestionMark else { return }
        promises = [(DealPromise.guarantee, DealWords.guarantee), (.refund, .refund), (.delivery, .delivery)].filter { $0.1.isFound(in: words) }.map(\.0)
        days = Set(words.filter { DealWords.days.matches($0) }.map { String($0.prefix(6)) })
        negations = DealWords.negations.count(in: words) + words.filter { word in DealWords.negativeEndings.contains { word.hasSuffix($0) } }.count
        namesPrepayment = DealWords.prepayment.isFound(in: words)
        pressesForTime = DealWords.pressure.isFound(in: words)
        asksQuestion = scanner.hasQuestionMark || DealWords.questions.isFound(in: words)
    }

    var isAboutDeal: Bool { !cards.isEmpty || !amounts.isEmpty }
    var hasPromise: Bool { !amounts.isEmpty || !promises.isEmpty }

    func namesSameAmounts(as other: DealText) -> Bool {
        return amounts.count == other.amounts.count && amounts.allSatisfy(other.names) && other.amounts.allSatisfy(names)
    }

    func names(_ amount: DealAmount) -> Bool {
        return amounts.contains { $0.isSame(as: amount) }
    }

    func keepsPromises(of older: DealText) -> Bool {
        return older.amounts.allSatisfy(names) && Set(older.promises).isSubset(of: promises)
    }

    func changesMeaning(of older: DealText) -> Bool {
        if !namesSameAmounts(as: older) || Set(cards) != Set(older.cards) { return true }
        if negations != older.negations || !Set(older.promises).isSubset(of: promises) { return true }
        return !older.days.isSubset(of: days) || !older.numbers.isSubset(of: numbers)
    }
}

enum DealToken: Equatable {
    case word(String, isAttached: Bool)
    case number(DealNumber)
    case currency(DealAmount.Currency)
    case percent
    case gap
}

struct DealNumber: Equatable {
    var hundredths: Int64
    var digits: Int
    var isGrouped: Bool
    var name: String
}

struct DealScanner {
    private struct Group {
        var digits: String
        var separator: Unicode.Scalar?
    }

    private(set) var tokens = [DealToken]()
    private(set) var words = [String]()
    private(set) var cards = [DealCard]()
    private(set) var marks = Set<String>()
    private(set) var hasQuestionMark = false
    private let text: [Unicode.Scalar]
    private var place = 0

    init(_ folded: String) {
        text = Array(folded.unicodeScalars)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        return scalar.value >= 48 && scalar.value <= 57
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        return scalar.value < 128 ? (scalar.value >= 97 && scalar.value <= 122) : scalar.properties.isAlphabetic
    }

    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        return scalar == " " || scalar == "\u{a0}" || scalar == "\u{202f}" || scalar == "\u{2009}"
    }

    mutating func scan() {
        while place < text.count {
            let scalar = text[place]
            if Self.isDigit(scalar) {
                readNumbers()
            } else if Self.isLetter(scalar) {
                readWord()
            } else {
                readSign(scalar)
                place += 1
            }
        }
    }

    private mutating func readWord() {
        let start = place
        while place < text.count, Self.isLetter(text[place]) { place += 1 }
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text[start ..< place])
        let word = String(scalars)
        if word == "http" || word == "https" || word == "www" {
            while place < text.count, !Self.isSpace(text[place]), text[place] != "\n" { place += 1 }
            tokens.append(.gap)
            return
        }
        words.append(word)
        tokens.append(.word(word, isAttached: start > 0 && Self.isDigit(text[start - 1])))
    }

    private mutating func readSign(_ scalar: Unicode.Scalar) {
        switch scalar {
        case "$": tokens.append(.currency(.dollar))
        case "€": tokens.append(.currency(.euro))
        case "₽": tokens.append(.currency(.ruble))
        case "%": tokens.append(.percent)
        case "\n", ";", "+": tokens.append(.gap)
        case "?":
            let next = place + 1 < text.count ? text[place + 1] : " "
            if !Self.isLetter(next), !Self.isDigit(next), next != "=" { hasQuestionMark = true }
        default: break
        }
    }

    private var isAfterName: Bool {
        guard place > 0 else { return false }
        if ["_", "@", "#"].contains(text[place - 1]) { return true }
        guard Self.isLetter(text[place - 1]), case .word(_, isAttached: false)? = tokens.last else { return false }
        return true
    }

    private mutating func readNumbers() {
        let isInternational = place > 0 && text[place - 1] == "+"
        let isPartOfName = isAfterName
        var groups = [Group(digits: readDigits(), separator: nil)]
        while place + 1 < text.count {
            let scalar = text[place]
            guard Self.isSpace(scalar) || ".,-:/".unicodeScalars.contains(scalar) else { break }
            var next = place + 1
            if Self.isSpace(scalar), Self.isSpace(text[next]), next + 1 < text.count { next += 1 }
            guard Self.isDigit(text[next]) else { break }
            place = next
            groups.append(Group(digits: readDigits(), separator: Self.isSpace(scalar) ? " " : scalar))
        }
        if isInternational || Self.isPhone(groups) {
            addMark(groups)
            return
        }
        var index = 0
        while index < groups.count {
            if let (card, count) = Self.card(groups, at: index) {
                cards.append(card)
                tokens.append(.gap)
                index += count
            } else if isPartOfName, index == 0 {
                addMark(groups)
                return
            } else if let count = Self.dateLength(groups, at: index) {
                addMark(Array(groups[index ..< index + count]))
                index += count
            } else {
                index += addNumber(groups, at: index)
            }
        }
    }

    private mutating func readDigits() -> String {
        let start = place
        while place < text.count, Self.isDigit(text[place]) { place += 1 }
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text[start ..< place])
        return String(scalars)
    }

    private mutating func addMark(_ groups: [Group]) {
        marks.insert(groups.map(\.digits).joined(separator: "."))
        tokens.append(.gap)
    }

    private static func length(_ group: Group) -> Int {
        return group.digits.utf8.count
    }

    private static func isPhone(_ groups: [Group]) -> Bool {
        guard groups.dropFirst().allSatisfy({ $0.separator == " " || $0.separator == "-" }) else { return false }
        let lengths = groups.map(length)
        let digits = groups.map(\.digits).joined()
        switch lengths.reduce(0, +) {
        case 7: return lengths == [3, 2, 2]
        case 9: return [[2, 3, 2, 2], [2, 7], [2, 3, 4]].contains(lengths) || (lengths == [9] && !digits.hasSuffix("000"))
        case 11: return (digits.hasPrefix("7") || digits.hasPrefix("8")) && [[1, 3, 3, 2, 2], [11], [1, 3, 7], [1, 10]].contains(lengths)
        case 12: return digits.hasPrefix("998") && lengths.count != 4 || digits.hasPrefix("9989")
        default: return false
        }
    }

    private static func card(_ groups: [Group], at index: Int) -> (DealCard, Int)? {
        func joins(_ count: Int, _ each: Int) -> Bool {
            guard index + count <= groups.count else { return false }
            return (index ..< index + count).allSatisfy { place in
                length(groups[place]) == each && (place == index || groups[place].separator == " " || groups[place].separator == "-")
            }
        }
        let count = length(groups[index]) == 16 ? 1 : joins(4, 4) ? 4 : joins(2, 8) ? 2 : 0
        guard count > 0 else { return nil }
        return DealCard(groups[index ..< index + count].map(\.digits).joined()).map { ($0, count) }
    }

    private static func dateLength(_ groups: [Group], at index: Int) -> Int? {
        func isJoined(_ place: Int, by separators: [Unicode.Scalar]) -> Bool {
            return place < groups.count && separators.contains { $0 == groups[place].separator }
        }
        if isJoined(index + 1, by: [":"]) { return isJoined(index + 2, by: [":"]) ? 3 : 2 }
        if isJoined(index + 1, by: ["/"]) { return isJoined(index + 2, by: ["/"]) ? 3 : 2 }
        guard isJoined(index + 1, by: [".", "-"]), isJoined(index + 2, by: [".", "-"]) else { return nil }
        let lengths = groups[index ... index + 2].map(length)
        let isDate = lengths[0] <= 2 && lengths[1] <= 2 && (lengths[2] == 2 || lengths[2] == 4) || (lengths[0] == 4 && lengths[1] == 2 && lengths[2] == 2)
        return isDate ? 3 : nil
    }

    private mutating func addNumber(_ groups: [Group], at start: Int) -> Int {
        var end = start + 1
        let separator = end < groups.count ? groups[end].separator : nil
        if Self.length(groups[start]) <= 3, let separator, [" ", ".", ","].contains(separator) {
            while end < groups.count, groups[end].separator == separator, Self.length(groups[end]) == 3 { end += 1 }
        }
        let isLocalPhone = end == start + 2 && end < groups.count && (groups[end].separator == " " || groups[end].separator == "-") && Self.length(groups[end]) == 2
        let isAddress = end > start + 1 && end < groups.count && separator != " " && groups[end].separator == separator
        if isLocalPhone || isAddress {
            addMark(Array(groups[start...]))
            return groups.count - start
        }
        let whole = groups[start ..< end].map(\.digits).joined()
        var hundredths = whole.utf8.count <= 13 ? (Int64(whole) ?? 0) * 100 : 0
        var name = String(whole.drop { $0 == "0" })
        let isGrouped = end > start + 1
        if end < groups.count, let point = groups[end].separator, point == "." || point == ",", Self.length(groups[end]) <= 2, let part = Int64(groups[end].digits), !isGrouped || point != separator {
            hundredths += Self.length(groups[end]) == 1 ? part * 10 : part
            if part > 0 { name += "," + groups[end].digits }
            end += 1
        }
        if whole.utf8.count > 13 {
            marks.insert(whole)
            tokens.append(.gap)
        } else {
            tokens.append(.number(DealNumber(hundredths: hundredths, digits: whole.utf8.count, isGrouped: isGrouped, name: name)))
        }
        if end < groups.count, groups[end].separator != " " { tokens.append(.gap) }
        return end - start
    }
}

struct DealNumberReader {
    private(set) var amounts = [DealAmount]()
    private(set) var numbers = Set<String>()
    private let tokens: [DealToken]

    private static let endings = ["gacha", "dan", "lik", "cha", "ga", "ni", "da", "li", "гача", "дан", "лик", "ча", "га", "ни", "да", "ли"].map { DealWords.folded($0) }
    private static let currencies: [DealAmount.Currency: DealWords] = [
        .sum: DealWords(["som", "sum", "сўм", "сом", "uzs", "узс"]),
        .dollar: DealWords(["usd", "dollar*", "доллар*", "baks*", "бакс*", "ye", "уе"]),
        .euro: DealWords(["eur", "euro", "yevro", "евро"]),
        .ruble: DealWords(["rub", "rubl*", "руб", "рубл*"]),
    ]
    private static let billions = DealWords(["mlrd", "млрд", "milliard*", "миллиард*"])
    private static let millions = DealWords(["mln", "млн", "million*", "миллион*", "лям*", "lyam*"])
    private static let thousands = DealWords(["ming", "минг", "tis", "tys", "тыс", "тысяч*", "тыщ*"])
    private static let half = DealWords(["yarim", "ярим"])
    private static let mostHundredths: Int64 = 1_000_000_000_000_000_000

    init(tokens: [DealToken]) {
        self.tokens = tokens
    }

    mutating func read() {
        var index = 0
        while index < tokens.count {
            guard case let .number(number) = tokens[index] else {
                index += 1
                continue
            }
            let start = index
            var value = number.hundredths
            index += 1
            var hasScale = false
            if var scale = scale(after: &index) {
                hasScale = true
                value = Self.scaled(number, scale.size) + (scale.hasHalf ? scale.size * 50 : 0)
                while case let .number(more)? = token(index) {
                    var end = index + 1
                    guard let smaller = self.scale(after: &end), smaller.size < scale.size else { break }
                    value += Self.scaled(more, smaller.size)
                    scale = smaller
                    index = end
                }
            }
            var currency = self.currency(at: index)
            if currency != nil {
                index += currency?.length ?? 0
            } else if start > 0, case let .currency(sign) = tokens[start - 1], !isFollowedByNumber(start - 1, from: start) {
                currency = (sign, 0)
            }
            if value > 0, currency != nil || isPrice(number, value: value, hasScale: hasScale, start: start, end: index) {
                amounts.append(DealAmount(hundredths: value, currency: currency?.kind))
            } else {
                numbers.insert(hasScale ? "\(value)" : number.name)
            }
        }
    }

    private func isFollowedByNumber(_ sign: Int, from start: Int) -> Bool {
        guard sign > 0, case .number = tokens[sign - 1] else { return false }
        return true
    }

    private func token(_ index: Int) -> DealToken? {
        return tokens.indices.contains(index) ? tokens[index] : nil
    }

    private static func scaled(_ number: DealNumber, _ scale: Int64) -> Int64 {
        let isDecimal = number.isGrouped && scale >= 1_000_000 && number.hundredths < 100_000_000
        let (value, isTooBig) = number.hundredths.multipliedReportingOverflow(by: scale)
        guard !isTooBig, value <= mostHundredths else { return 0 }
        return isDecimal ? value / 1_000 : value
    }

    private func scale(after index: inout Int) -> (size: Int64, hasHalf: Bool)? {
        guard case let .word(first, _)? = token(index) else { return nil }
        let hasHalf = Self.half.matches(first)
        let place = hasHalf ? index + 1 : index
        guard case let .word(word, isAttached)? = token(place) else { return nil }
        let base = Self.base(word)
        let size: Int64
        if Self.billions.matches(base) {
            size = 1_000_000_000
        } else if Self.millions.matches(base) {
            size = 1_000_000
        } else if Self.thousands.matches(base) || (isAttached && (word == "k" || word == "к")) {
            size = 1_000
        } else {
            return nil
        }
        index = place + 1
        return (size, hasHalf)
    }

    private func currency(at index: Int) -> (kind: DealAmount.Currency, length: Int)? {
        switch token(index) {
        case let .currency(kind)?: return (kind, 1)
        case let .word(word, _)?:
            let base = Self.base(word)
            if let kind = Self.currencies.first(where: { $0.value.matches(base) || $0.value.matches(word) })?.key { return (kind, 1) }
            if ["у", "y"].contains(word), case let .word(second, _)? = token(index + 1), ["е", "e"].contains(second) { return (.dollar, 2) }
            return nil
        default: return nil
        }
    }

    private static func base(_ word: String) -> String {
        guard let ending = endings.first(where: { word.hasSuffix($0) && word.utf8.count > $0.utf8.count + 1 }) else { return word }
        return String(word.dropLast(ending.count))
    }

    private func isPrice(_ number: DealNumber, value: Int64, hasScale: Bool, start: Int, end: Int) -> Bool {
        switch token(end) {
        case let .word(word, _)? where DealWords.units.matches(word) || DealWords.units.matches(Self.base(word)): return false
        case .percent?: return false
        default: break
        }
        if case let .word(word, _)? = token(start - 1), DealWords.mileage.matches(word) { return false }
        if hasScale { return value >= 1_000_000 }
        let isRound = number.name.hasSuffix("000")
        if number.isGrouped, value >= 1_000_000 { return number.digits < 9 || isRound }
        if 5 ... 8 ~= number.digits, isRound { return true }
        return value >= 1_000 && isAfterPriceWord(start)
    }

    private func isAfterPriceWord(_ start: Int) -> Bool {
        for step in 1 ... 2 {
            guard case let .word(word, _)? = token(start - step) else { return false }
            if DealWords.priceWords.matches(word) { return true }
        }
        return false
    }
}
