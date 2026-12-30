@testable import AssistantKit
import XCTest

final class RiskRulesTests: XCTestCase {
    private static let day: Int32 = 24 * 60 * 60
    private static let start: Int32 = 1_800_000_000

    private struct Line {
        var minute: Int32
        var isMine = false
        var texts: [(minute: Int32, text: String)]
        var deleted: Int32?
        var isForwarded = false
    }

    private struct Chat {
        let name: String
        let lines: [Line]
        let expected: [String]

        init(_ name: String, _ lines: [Line], _ expected: [String] = []) {
            self.name = name
            self.lines = lines
            self.expected = expected
        }
    }

    private func them(_ minute: Int32, _ text: String, edits: [(Int32, String)] = [], deleted: Int32? = nil, isForwarded: Bool = false) -> Line {
        return Line(minute: minute, texts: [(minute, text)] + edits.map { (minute: $0.0, text: $0.1) }, deleted: deleted, isForwarded: isForwarded)
    }

    private func me(_ minute: Int32, _ text: String) -> Line {
        return Line(minute: minute, isMine: true, texts: [(minute, text)])
    }

    private func messages(_ lines: [Line]) -> [DealMessage] {
        return lines.enumerated().map { index, line in
            DealMessage(id: Int32(index + 1), isIncoming: !line.isMine, isForwarded: line.isForwarded, sentAt: Self.start + line.minute * 60, versions: line.texts.map { .init(text: DealText($0.text), since: Self.start + $0.minute * 60) }, deletedAt: line.deleted.map { Self.start + $0 * 60 })
        }
    }

    private func found(_ lines: [Line], _ rules: Set<RiskRule> = Set(RiskRule.allCases)) -> [String] {
        return RiskRules.warnings(in: messages(lines), rules: rules).map { "\($0.rule.rawValue) \($0.message)" }
    }

    private var loud: [Chat] { [
        Chat("another card days later", [them(0, "Karta 8600 0000 0000 0001"), me(1, "ok"), them(5_000, "Endi 8600 0000 0000 0002 ga tashlang")], ["cardChanged 3"]),
        Chat("another card after my answer", [them(0, "8600 0000 0000 0001"), me(1, "Hozir"), them(3, "9860 0000 0000 0002 shunga")], ["cardChanged 3"]),
        Chat("another card written in one piece", [them(0, "Карта 8600000000000001"), them(60, "Лучше на эту: 9860-0000-0000-0002")], ["cardChanged 2"]),
        Chat("card replaced by an edit", [them(0, "8600 0000 0000 0001", edits: [(30, "8600 0000 0000 0002")])], ["cardChanged 1"]),
        Chat("card replaced by an edit after my answer", [them(0, "8600 0000 0000 0001", edits: [(2, "8600 0000 0000 0002")]), me(1, "ok")], ["cardChanged 1"]),
        Chat("the first card was deleted", [them(0, "8600 0000 0000 0001", deleted: 50), them(60, "8600 0000 0000 0002")], ["cardChanged 2"]),
        Chat("price after my answer", [them(0, "Narxi 4 200 000 so'm", edits: [(16, "Narxi 4 800 000 so'm")]), me(3, "Kelishdik, olaman")], ["editedAfterReply 1"]),
        Chat("price in millions after my answer", [them(0, "4,2 млн, доставка бесплатно", edits: [(100, "4,8 млн, доставка бесплатно")]), me(3, "Договорились")], ["editedAfterReply 1"]),
        Chat("date after my answer", [them(0, "Ertaga yetkazib beraman", edits: [(16, "Indinga yetkazib beraman")]), me(3, "Yaxshi")], ["editedAfterReply 1"]),
        Chat("yes became no", [them(0, "Гарантия есть", edits: [(16, "Гарантии нет")]), me(3, "Беру")], ["editedAfterReply 1"]),
        Chat("a promise went", [them(0, "Yoqmasa pulini qaytaraman", edits: [(16, "Yoqmasa gaplashamiz")]), me(3, "Ok")], ["editedAfterReply 1"]),
        Chat("price without an answer", [them(0, "Narxi 4 200 000 so'm", edits: [(16, "Narxi 4 800 000 so'm")])], ["priceChanged 1"]),
        Chat("price edited twice", [them(0, "4 200 000", edits: [(16, "4 500 000"), (40, "4 800 000")])], ["priceChanged 1"]),
        Chat("currency changed", [them(0, "Narxi 420 000 so'm", edits: [(16, "Narxi 420 000 $")])], ["priceChanged 1"]),
        Chat("price deleted", [them(0, "Narxi 4 200 000 so'm", deleted: 60), me(3, "ok")], ["promiseDeleted 1"]),
        Chat("refund deleted", [them(0, "Narxi 4 200 000 so'm"), them(5, "Yoqmasa 3 kun ichida pulini qaytaraman", deleted: 60)], ["promiseDeleted 2"]),
        Chat("guarantee deleted", [them(0, "Цена 4,2 млн"), them(5, "Гарантия год", deleted: 60)], ["promiseDeleted 2"]),
        Chat("prepayment with pressure in one message", [them(0, "Narxi 2 mln. Oldindan to'lov kerak, boshqa xaridor bor")], ["prepaymentPressure 1"]),
        Chat("prepayment, then pressure", [them(0, "Цена 2 млн"), them(5, "Нужна предоплата 50%"), me(6, "Подумаю"), them(10, "Только сегодня, есть другой покупатель")], ["prepaymentPressure 4"]),
    ] }

    private var quiet: [Chat] { [
        Chat("the same card again", [them(0, "8600 0000 0000 0001"), me(1, "ok"), them(5_000, "8600000000000001")]),
        Chat("two cards at once", [them(0, "Uzcard 8600 0000 0000 0001\nHumo 9860 0000 0000 0002")]),
        Chat("two cards in a row", [them(0, "8600 0000 0000 0001"), them(2, "yoki Humo 9860 0000 0000 0002")]),
        Chat("back to a known card", [them(0, "8600 0000 0000 0001"), them(2, "9860 0000 0000 0002"), me(3, "ok"), them(5_000, "8600 0000 0000 0001"), me(5_001, "ok"), them(9_000, "9860 0000 0000 0002")]),
        Chat("my card and theirs", [me(0, "8600 0000 0000 0001"), them(50, "9860 0000 0000 0002")]),
        Chat("a mistake in the card, corrected at once", [them(0, "8600 0000 0000 0010", edits: [(1, "8600 0000 0000 0001")])]),
        Chat("phone numbers", [them(0, "+998 90 123 45 67"), me(1, "ok"), them(60, "90 765 43 21")]),
        Chat("order numbers", [them(0, "Zakaz 2026123000001234"), me(1, "ok"), them(600, "Zakaz 2026123000005678")]),
        Chat("price written in another way", [them(0, "Narxi 4 200 000 so'm", edits: [(16, "Narxi 4,2 mln so'm")]), me(3, "ok")]),
        Chat("price corrected at once", [them(0, "Narxi 420 000 so'm", edits: [(1, "Narxi 4 200 000 so'm")])]),
        Chat("price changed and changed back", [them(0, "4 200 000", edits: [(16, "4 800 000"), (30, "4 200 000")]), me(3, "ok")]),
        Chat("a spelling mistake after my answer", [them(0, "Kelishdk, 4 200 000", edits: [(16, "Kelishdik, 4 200 000")]), me(3, "ok")]),
        Chat("an emoji after my answer", [them(0, "Yaxshi", edits: [(16, "Yaxshi 👍")]), me(3, "ok")]),
        Chat("a phone number added", [them(0, "Ertaga kelaman", edits: [(16, "Ertaga kelaman. Tel 90 123 45 67")]), me(3, "ok")]),
        Chat("my own edit", [Line(minute: 0, isMine: true, texts: [(0, "4 200 000 beraman"), (30, "4 000 000 beraman")]), them(5, "ok")]),
        Chat("changed time before my answer", [them(0, "14:00 da boraman", edits: [(16, "16:00 da boraman")]), me(20, "ok")]),
        Chat("a deleted greeting", [them(0, "Narxi 4 200 000"), them(5, "Assalomu alaykum", deleted: 60)]),
        Chat("deleted and sent again", [them(0, "Narxi 4 200 000 so'm", deleted: 6), them(7, "Narxi 4 200 000 so'm, yetkazish bepul")]),
        Chat("a deleted delivery word between friends", [them(0, "Ertaga olib kelaman", deleted: 60), me(1, "ok")]),
        Chat("my deleted message", [Line(minute: 0, isMine: true, texts: [(0, "4 200 000 beraman")], deleted: 60)]),
        Chat("prepayment alone", [them(0, "Narxi 2 mln, avans 500 ming")]),
        Chat("pressure alone", [them(0, "Narxi 2 mln, faqat bugun")]),
        Chat("prepayment and pressure on different days", [them(0, "Narxi 2 mln, avans kerak"), them(3_000, "Faqat bugun ishlaymiz")]),
        Chat("a forwarded advertisement", [them(0, "Narxi 2 mln. Oldindan to'lov, faqat bugun!", isForwarded: true)]),
        Chat("a family chat", [them(0, "Non olib kel"), me(1, "Xo'p"), them(5, "Ertaga soat 14:00 da kelasanmi?"), me(9, "Ha"), them(20, "Tezroq kel"), them(30, "Dostavka keldi", deleted: 40)]),
        Chat("work", [them(0, "Встреча в 15:00"), me(1, "Ок"), them(5, "Срочно нужен отчёт"), them(9, "Отправлю вечером", deleted: 30), me(10, "Жду")]),
        Chat("a price named again and lower", [them(0, "4 200 000"), me(1, "4 000 000 beraman"), them(2, "4 100 000 ga oling")]),
    ] }

    func testLoudAndQuietChats() {
        var hits = 0
        var falseAlarms = 0
        for chat in loud {
            let result = found(chat.lines)
            XCTAssertEqual(result, chat.expected, chat.name)
            hits += result == chat.expected ? 1 : 0
        }
        for chat in quiet {
            let result = found(chat.lines)
            XCTAssertEqual(result, [], chat.name)
            falseAlarms += result.isEmpty ? 0 : 1
        }
        print("Rules: \(hits) of \(loud.count) found, \(falseAlarms) false alarms in \(quiet.count) quiet chats")
        XCTAssertGreaterThanOrEqual(quiet.count, loud.count)
    }

    func testEveryRuleCanBeSwitchedOff() {
        for chat in loud {
            let rules = Set(chat.expected.compactMap { $0.split(separator: " ").first.flatMap { RiskRule(rawValue: String($0)) } })
            XCTAssertTrue(found(chat.lines, Set(RiskRule.allCases).subtracting(rules)).filter { name in rules.contains { name.hasPrefix($0.rawValue) } }.isEmpty, chat.name)
            XCTAssertEqual(found(chat.lines, rules), chat.expected, chat.name)
            XCTAssertEqual(found(chat.lines, []), [], chat.name)
        }
    }

    func testARuleThatIsOffDoesNotHideAnotherOne() {
        let chat = [them(0, "Narxi 4 200 000 so'm", edits: [(16, "Narxi 4 800 000 so'm")]), me(3, "ok")]
        XCTAssertEqual(found(chat), ["editedAfterReply 1"])
        XCTAssertEqual(found(chat, [.priceChanged]), ["priceChanged 1"])
    }

    func testAHostileChatIsReadFast() {
        var lines = [Line]()
        for line in 0 ..< 1_000 {
            let first = 8_600_000_000_000_000 + line * 1_000
            let cards = (first ..< first + 200).map { "\($0)" }
            lines.append(them(Int32(line * 40), cards.joined(separator: " ")))
            lines.append(me(Int32(line * 40 + 20), "4 200 000"))
        }
        let chat = messages(lines)
        XCTAssertEqual(chat[0].text.cards.count, DealText.mostCards)
        let began = Date()
        XCTAssertGreaterThan(RiskRules.warnings(in: chat, rules: Set(RiskRule.allCases)).count, 900)
        _ = SendingCheck(chat).question(DealText("8600 0000 0000 0000"), at: 0, rules: [.cardBeforeSending])
        XCTAssertLessThan(Date().timeIntervalSince(began), 1)
    }

    func testMyOwnMistakeInACardCanBeCorrected() {
        let check = SendingCheck(messages([me(0, "8600 0000 0000 0010"), them(1, "9860 0000 0000 0002")]))
        let text = DealText("8600 0000 0000 0001")
        XCTAssertNotNil(check.question(text, at: Self.start, rules: [.cardBeforeSending]))
        XCTAssertNil(check.question(text, at: Self.start, rules: [.cardBeforeSending], editing: 1))
        XCTAssertNotNil(check.question(DealText("9860 0000 0000 0003"), at: Self.start, rules: [.cardBeforeSending], editing: 1))
    }

    func testFactsOfAWarning() throws {
        let card = try XCTUnwrap(RiskRules.warnings(in: messages([them(0, "8600 0000 0000 0001"), me(1, "ok"), them(600, "8600 0000 0000 0002")]), rules: [.cardChanged]).first)
        XCTAssertEqual(card.fact, .card(new: "0002", old: "0001", seenAt: Self.start))
        XCTAssertEqual(card.source, 1)
        XCTAssertEqual(card.changedAt, Self.start + 600 * 60)
        let price = try XCTUnwrap(RiskRules.warnings(in: messages([them(0, "Narxi 4 200 000 so'm", edits: [(9, "Narxi 4 800 000 so'm")]), me(1, "ok")]), rules: [.editedAfterReply]).first)
        XCTAssertEqual(price.fact, .price(old: [DealAmount(4_200_000, .sum)], new: [DealAmount(4_800_000, .sum)]))
        let deleted = try XCTUnwrap(RiskRules.warnings(in: messages([them(0, "Narxi 4 200 000, garantiya bor", deleted: 9)]), rules: [.promiseDeleted]).first)
        XCTAssertEqual(deleted.fact, .deleted([.guarantee], [DealAmount(4_200_000)]))
    }

    func testCheckBeforeSending() {
        let chat = SendingCheck(messages([them(0, "4 200 000 so'm, karta 8600 0000 0000 0001"), me(5, "4,2 mln ga olaman")]))
        let now = Self.start + Self.day
        func ask(_ text: String, _ rules: Set<RiskRule> = [.cardBeforeSending, .sumBeforeSending], at time: Int32? = nil) -> SendingCheck.Question.Fact? {
            return chat.question(DealText(text), at: time ?? now, rules: rules)?.fact
        }
        XCTAssertEqual(ask("8600 0000 0000 0010 shumi?"), .card(new: "0010", known: "0001"))
        XCTAssertEqual(ask("4 800 000 tashladim"), .sum(new: DealAmount(4_800_000), agreed: DealAmount(4_200_000)))
        XCTAssertEqual(ask("420 000 so'm tashladim"), .sum(new: DealAmount(420_000, .sum), agreed: DealAmount(4_200_000)))
        for text in ["8600 0000 0000 0001", "9860 1234 5678 9012", "4 200 000 tashladim", "4,2 mln so'm", "300$ kurs qancha", "4 200 000 dan 2 000 000 tashladim", "Rahmat", "90 123 45 67", ""] {
            XCTAssertNil(ask(text), text)
        }
        XCTAssertNil(ask("8600 0000 0000 0010", [.sumBeforeSending]))
        XCTAssertNil(ask("4 800 000", [.cardBeforeSending]))
        XCTAssertNil(ask("4 800 000", at: now + 20 * Self.day))
    }

    func testAgreedSum() {
        func agreed(_ lines: [Line]) -> DealAmount? { SendingCheck(messages(lines)).agreedAmount(at: Self.start + Self.day) }
        XCTAssertEqual(agreed([them(0, "4 200 000"), me(1, "4 200 000 kelishdik")]), DealAmount(4_200_000))
        XCTAssertEqual(agreed([me(0, "4 mln berasizmi"), them(1, "4 mln bo'ladi")]), DealAmount(4_000_000))
        XCTAssertNil(agreed([them(0, "4 200 000"), me(1, "4 000 000")]))
        XCTAssertNil(agreed([them(0, "4 200 000")]))
        XCTAssertNil(agreed([them(0, "4 200 000"), me(1, "4 200 000"), them(2, "4 500 000 bo'ladi")]))
        XCTAssertEqual(agreed([them(0, "4 200 000"), me(1, "4 200 000"), them(2, "4 500 000"), me(3, "4 500 000 mayli")]), DealAmount(4_500_000))
        XCTAssertNil(agreed([them(0, "4 200 000", deleted: 3), me(1, "4 200 000")]))
        XCTAssertEqual(agreed([them(0, "4 200 000", edits: [(30, "4 800 000")]), me(5, "4 200 000 kelishdik")]), DealAmount(4_200_000), "what both named, not what it says after an edit")
    }

    func testUnansweredQuestions() {
        let hour: Int32 = 3_600
        let now = Self.start
        func message(_ id: Int32, _ hours: Int32, isIncoming: Bool = true, asks: Bool = true, reacted: Bool = false) -> UnansweredQuestion.Message {
            return .init(id: id, isIncoming: isIncoming, sentAt: now - hours * hour, asksQuestion: asks, hasYourReaction: reacted)
        }
        func find(_ messages: [UnansweredQuestion.Message]) -> UnansweredQuestion? { UnansweredQuestion.find(newestFirst: messages, now: now) }
        XCTAssertEqual(find([message(3, 4), message(2, 5, isIncoming: false)]), .waitsForYou(message: 3, askedAt: now - 4 * hour))
        XCTAssertEqual(find([message(3, 1, asks: false), message(2, 5), message(1, 6, isIncoming: false)]), .waitsForYou(message: 2, askedAt: now - 5 * hour))
        XCTAssertEqual(find([message(3, 30, isIncoming: false), message(2, 40)]), .youWait(message: 3, askedAt: now - 30 * hour))
        XCTAssertNil(find([message(3, 2)]))
        XCTAssertNil(find([message(3, 20, isIncoming: false)]))
        XCTAssertNil(find([message(3, 4, asks: false)]))
        XCTAssertNil(find([message(3, 1, isIncoming: false, asks: false), message(2, 5)]))
        XCTAssertNil(find([message(3, 24 * 15)]))
        XCTAssertNil(find([message(3, 4, reacted: true)]))
        XCTAssertNil(find([]))
    }
}
