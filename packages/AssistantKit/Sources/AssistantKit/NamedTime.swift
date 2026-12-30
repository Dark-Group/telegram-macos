import Foundation

public enum NamedTime {
    private static let mostScalars = 500
    private static let usualHour = 10
    private static let lastUnlikelyHour = 7
    private static let mornings = DealWords(["ertalab*", "tong*", "эрталаб*", "тонг*", "утра", "утром"])
    private static let longestWait: TimeInterval = 366 * 24 * 60 * 60

    private static let clock = expression("(?<![0-9.,:])([01]?[0-9]|2[0-3]):([0-5][0-9])(?![0-9:])")
    private static let hour = expression("(?:soat|соат) ?([01]?[0-9]|2[0-3])(?![0-9:.])|(?<![\\p{L}])в ([01]?[0-9]|2[0-3]) ?(утра|дня|вечера|час[а-я]*|ч(?![\\p{L}]))")
    private static let numbered = expression("(?<![0-9.,:])([0-3]?[0-9])\\.(0[1-9]|1[0-2])(?:\\.(20[0-9]{2}|[0-9]{2}))?(?![0-9]|\\.[0-9]| ?(?:mln|млн|mlrd|млрд|ming|минг|тыс|som|сум|sum|usd|\\$|€|₽|%|km|км|kg|кг|gb|гб))")
    private static let named = expression("(?<![0-9.,:])([0-3]?[0-9])[- ]?(?:chi )?(\\p{L}{3,})")
    private static let months = [
        ["yanvar*", "январ*", "янв"], ["fevral*", "феврал*", "фев"], ["mart", "martda", "martga", "martgacha", "март", "марта", "марте"], ["aprel*", "апрел*", "апр"],
        ["may", "mayda", "mayga", "maygacha", "май", "мая", "мае"], ["iyun*", "июн*"], ["iyul*", "июл*"], ["avgust*", "август*", "авг"],
        ["sentabr*", "sentyabr*", "сентябр*", "сен", "сент"], ["oktabr*", "oktyabr*", "октябр*", "окт"], ["noyabr*", "ноябр*", "ноя"], ["dekabr*", "декабр*", "дек"],
    ].map { DealWords($0) }
    private static let nearDays: [(DealWords, Int)] = [
        (DealWords(["bugun*", "бугун*", "сегодня"]), 0), (DealWords(["ertaga*", "эртага*", "завтра"]), 1), (DealWords(["indin*", "индин*", "послезавтра"]), 2),
    ]
    private static let weekDays = [
        ["yakshanba*", "якшанба*", "воскресен*"], ["dushanba*", "душанба*", "понедельник*"], ["seshanba*", "сешанба*", "вторник*"], ["chorshanba*", "чоршанба*", "среда", "среду"],
        ["payshanba*", "пайшанба*", "четверг*"], ["juma", "jumaga", "juma kuni", "жума", "жумага", "пятниц*"], ["shanba*", "шанба*", "суббот*"],
    ].map { DealWords($0) }

    private static func expression(_ pattern: String) -> NSRegularExpression? {
        return try? NSRegularExpression(pattern: DealWords.folded(pattern))
    }

    public static func find(in text: String, sentAt: Date, now: Date, calendar: Calendar = .current) -> Date? {
        guard !text.isEmpty else { return nil }
        let text = DealWords.folded(text, limit: mostScalars)
        let time = time(in: text)
        let day = day(in: text, sentAt: sentAt, calendar: calendar)
        guard time != nil || day != nil else { return nil }
        let start = calendar.startOfDay(for: day ?? sentAt)
        guard var date = calendar.date(bySettingHour: time?.hour ?? usualHour, minute: time?.minute ?? 0, second: 0, of: start) else { return nil }
        if day == nil, date <= sentAt { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date }
        return date > now && date.timeIntervalSince(now) <= longestWait ? date : nil
    }

    private static func groups(_ expression: NSRegularExpression?, _ text: String) -> [String]? {
        guard let match = expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1 ..< match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    private static func time(in text: String) -> (hour: Int, minute: Int)? {
        if let found = groups(clock, text), let hour = Int(found[0]), let minute = Int(found[1]) { return (hour, minute) }
        guard let found = groups(hour, text), let hour = Int(found[0]) ?? Int(found[1]) else { return nil }
        let isEarly = mornings.isFound(in: text.split { !$0.isLetter }.map(String.init))
        let isLate = found[2] == "вечера" || found[2] == "дня" || (hour <= lastUnlikelyHour && !isEarly)
        return (isLate && hour > 0 && hour < 12 ? hour + 12 : hour, 0)
    }

    private static func day(in text: String, sentAt: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: sentAt)
        if let found = groups(numbered, text), let day = Int(found[0]), let month = Int(found[1]) {
            let year = Int(found[2]).map { $0 < 100 ? $0 + 2_000 : $0 }
            return date(day: day, month: month, year: year, today: today, calendar: calendar)
        }
        if let found = groups(named, text), let day = Int(found[0]), let month = months.firstIndex(where: { $0.matches(found[1]) }) {
            return date(day: day, month: month + 1, year: nil, today: today, calendar: calendar)
        }
        let words = text.split { !$0.isLetter }.map(String.init)
        if let near = nearDays.first(where: { $0.0.isFound(in: words) }) { return calendar.date(byAdding: .day, value: near.1, to: today) }
        guard let weekDay = weekDays.firstIndex(where: { $0.isFound(in: words) }) else { return nil }
        let ahead = (weekDay + 1 - calendar.component(.weekday, from: today) + 6) % 7 + 1
        return calendar.date(byAdding: .day, value: ahead, to: today)
    }

    private static func date(day: Int, month: Int, year: Int?, today: Date, calendar: Calendar) -> Date? {
        let thisYear = calendar.component(.year, from: today)
        for year in year.map({ [$0] }) ?? [thisYear, thisYear + 1] {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)), calendar.component(.day, from: date) == day else { continue }
            if date >= today { return date }
        }
        return nil
    }
}

public struct CalendarMonth {
    public struct Day {
        public var date: Date
        public var number: Int
        public var isInMonth: Bool
    }

    public let start: Date
    public let days: [Day]

    public init?(monthsAhead: Int, of now: Date, calendar: Calendar = .current) {
        guard let current = calendar.date(from: calendar.dateComponents([.year, .month], from: now)), let start = calendar.date(byAdding: .month, value: monthsAhead, to: current) else { return nil }
        self.start = start
        let before = (calendar.component(.weekday, from: start) + 5) % 7
        let length = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let cells = (before + length + 6) / 7 * 7
        days = (0 ..< cells).compactMap { cell in
            calendar.date(byAdding: .day, value: cell - before, to: start).map { date in
                Day(date: date, number: calendar.component(.day, from: date), isInMonth: cell >= before && cell < before + length)
            }
        }
    }
}
