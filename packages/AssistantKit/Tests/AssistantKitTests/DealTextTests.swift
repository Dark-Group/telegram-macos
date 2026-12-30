@testable import AssistantKit
import XCTest

final class DealTextTests: XCTestCase {
    private func describe(_ text: String) -> String {
        return DealText(text).amounts.map { amount in
            let sum = amount.hundredths % 100 == 0 ? "\(amount.hundredths / 100)" : "\(Double(amount.hundredths) / 100)"
            return [sum, amount.currency?.rawValue].compactMap { $0 }.joined(separator: " ")
        }.joined(separator: ", ")
    }

    func testAmounts() {
        let texts = [
            "4 200 000": "4200000",
            "4.200.000": "4200000",
            "4,200,000": "4200000",
            "4 200 000 so'm": "4200000 sum",
            "4 200 000 soʻm": "4200000 sum",
            "4 200 000 so‘m": "4200000 sum",
            "4 200 000 so`m": "4200000 sum",
            "4\u{a0}200\u{a0}000 сум": "4200000 sum",
            "4 200 000 сўм": "4200000 sum",
            "4200000": "4200000",
            "4200000 UZS": "4200000 sum",
            "4'200'000": "4200000",
            "4,2 mln": "4200000",
            "4.2 млн": "4200000",
            "4,2млн": "4200000",
            "4.200 mln": "4200000",
            "4 mln 200 ming": "4200000",
            "4mln200ming so'm": "4200000 sum",
            "4 yarim mln": "4500000",
            "4 ярим млн сўм": "4500000 sum",
            "4,2 mlnga beraman": "4200000",
            "250 ming": "250000",
            "250 mingga olaman": "250000",
            "250 минг сўмга": "250000 sum",
            "250 тыс": "250000",
            "250 тысяч сум": "250000 sum",
            "250k": "250000",
            "250к": "250000",
            "1,5 mlrd so'm": "1500000000 sum",
            "4200$": "4200 dollar",
            "$4200": "4200 dollar",
            "4 200 $": "4200 dollar",
            "4200 USD": "4200 dollar",
            "350 у.е.": "350 dollar",
            "350 dollarga": "350 dollar",
            "350 долларов": "350 dollar",
            "12.50$": "12.5 dollar",
            "100 евро": "100 euro",
            "5000 руб": "5000 ruble",
            "Narxi 350": "350",
            "Narxi: 350, yetkazish bepul": "350",
            "Цена 1200, торга нет": "1200",
            "Нархи 4,2 млн, етказиш бепул": "4200000",
            "narxi 4 200 000 so'm, avval 4 500 000 so'm edi": "4200000 sum, 4500000 sum",
            "5-6 mln": "6000000",
            "450 000 000": "450000000",
            "４ ２００ ０００ so'm": "4200000 sum",
            "4\u{200b} 200 000": "4200000",
            "900 mlrd so'm": "900000000000 sum",
        ]
        for (text, expected) in texts { XCTAssertEqual(describe(text), expected, text) }
    }

    func testNumbersThatAreNotAmounts() {
        let texts = [
            "+998 90 123 45 67", "998901234567", "90 123 45 67", "90-123-45-67", "901234567", "(90) 123-45-67", "998 90 123 45 67", "8 916 123 45 67", "+7 916 123-45-67", "90 1234567", "93 000 11 22",
            "12.12.2026", "12.12.26", "2026-12-30", "30/12/2026", "12.12", "14:00", "14:30:15", "с 10:00 до 18:00",
            "8600 0000 0000 0001", "zakaz 2026123000001234", "№ 100200300400500600", "IMEI 356938035643809",
            "iPhone 15 Pro 256 GB", "120 000 km yurgan", "120 000 км", "пробег 95 000", "5 kishi", "5 ming kishi", "20 000 obunachi", "50 000 просмотров", "10 000 qadam",
            "100%", "2026", "2026 yil", "kvartira 45", "5", "1 500", "приеду в 15 к вам", "в 5 к вам", "12 000 mah",
            "https://example.org/item/4200000?price=4200000", "@user4200000", "#4200000", "v13.5.0", "192.168.1.100",
            "100000000 mlrd", "1000000000 mlrd", "9999999999999 mlrd", "9999999999999 mln 999999999 ming",
            "2 ta olaman", "3 dona 45 razmer", "soat 15 da", "Ha", "", "?",
        ]
        for text in texts { XCTAssertEqual(describe(text), "", text) }
    }

    func testCards() {
        let texts = [
            "8600 0000 0000 0001": ["0001"],
            "8600000000000001": ["0001"],
            "8600-0000-0000-0001": ["0001"],
            "9860 0000 0000 0002 Humo": ["0002"],
            "karta:9860000000000002": ["0002"],
            "8600 0000 0000 0001 yoki 9860 0000 0000 0002": ["0001", "0002"],
            "8600 0000 0000 0001 4 200 000 so'm": ["0001"],
            "8600 0000 0000 0001 12/30": ["0001"],
            "4111 1111 1111 1111": ["1111"],
            "8600\u{a0}0000\u{a0}0000\u{a0}0001": ["0001"],
            "8600 0000\u{200b} 0000 0001": ["0001"],
            "4111 1111 1111 1112": [],
            "1234 5678 9012 3456": [],
            "+998 90 123 45 67": [],
            "998901234567": [],
            "2026123000001234": [],
            "86000000000000012": [],
            "8600 0000 0000 000": [],
            "8600 0000 0000 00012": [],
            "4 200 000 90 123 45 67": [],
            "0000 0000 0000 0000": [],
            "12.12.2026 14:00 100500": [],
        ]
        for (text, expected) in texts { XCTAssertEqual(DealText(text).cards.map(\.lastDigits), expected, text) }
        XCTAssertEqual(describe("8600 0000 0000 0001 4 200 000 so'm"), "4200000 sum")
    }

    func testPromises() {
        let texts: [String: [DealPromise]] = [
            "Kafolat 1 yil": [.guarantee],
            "Garantiyasi bor": [.guarantee],
            "Гарантия год": [.guarantee],
            "Кафолати бор": [.guarantee],
            "Yoqmasa pulini to'liq qaytaraman": [.refund],
            "Yoqmasa pulingizni qaytarib beramiz": [.refund],
            "Пулини қайтариб бераман": [.refund],
            "Если не подойдёт, верну деньги": [.refund],
            "Ertaga yetkazib beramiz": [.delivery],
            "Эртага етказиб берамиз": [.delivery],
            "Yetkazish bepul": [.delivery],
            "Доставка бесплатно, гарантия год": [.guarantee, .delivery],
            "Завтра привезу": [.delivery],
            "Ertaga boraman": [],
            "Ok, rahmat": [],
            "Я верну книгу завтра": [],
            "Qaytib kelaman": [],
            "Как дела?": [],
        ]
        for (text, expected) in texts { XCTAssertEqual(DealText(text).promises, expected, text) }
    }

    func testPrepaymentAndPressure() {
        for text in ["Oldindan to'lov kerak", "Oldindan toʻlang", "Avans tashlang", "zakalat bering", "Нужна предоплата", "Предоплату 50%", "внесите задаток", "за бронь 200 000", "Олдиндан тўлов", "бўнак беринг", "bron uchun 100 ming"] {
            XCTAssertTrue(DealText(text).namesPrepayment, text)
        }
        for text in ["Hoziroq tashlang", "tezroq tashlab bering", "Shoshiling!", "faqat bugun shu narx", "Bugun to'lamasangiz sotaman", "boshqa xaridor bor", "boshqasi olib ketadi", "Срочно", "только сегодня такая цена", "есть другой покупатель", "ҳозироқ ташланг", "тезроқ тўланг"] {
            XCTAssertTrue(DealText(text).pressesForTime, text)
        }
        for text in ["hozir boraman", "tez orada", "Bugun kelaman", "oldin ham aytgandim", "Сегодня приеду", "другой день", "oxirgi marta", "быстро ответил", "залил фото", "Tezroq kel", "avval ko'raman"] {
            XCTAssertFalse(DealText(text).namesPrepayment || DealText(text).pressesForTime, text)
        }
    }

    func testQuestions() {
        for text in ["Garantiya bormi", "Qachon olib ketasiz?", "Narxi qancha", "Сколько стоит", "когда привезёте", "Можно?", "Қачон келасиз", "bor?)"] {
            XCTAssertTrue(DealText(text).asksQuestion, text)
        }
        for text in ["Ok", "Rahmat", "https://example.org/?a=b", "Да, есть", "Kelaman", "Спасибо!"] {
            XCTAssertFalse(DealText(text).asksQuestion, text)
        }
    }

    func testMeaningOfAnEdit() {
        let same = [
            ("Narxi 4 200 000 so'm", "Narxi 4,2 mln so'm."), ("Narxi 4 200 000", "Narxi: 4.200.000 so'm"), ("yetkazib beramiz ertaga", "Ertaga yetkazib beramiz!"),
            ("Kelishdk", "Kelishdik"), ("Ok", "Ok 👍"), ("Garantiya 1 yil", "Kafolat garantiya 1 yil"), ("Boraman", "Boraman, tel 90 123 45 67"), ("привет", "Привет!"),
        ]
        let different = [
            ("Narxi 4 200 000 so'm", "Narxi 4 800 000 so'm"), ("Narxi 4200$", "Narxi 4200 so'm"), ("Ertaga yetkazib beraman", "Indinga yetkazib beraman"), ("Garantiya 1 yil", "Garantiya 6 oy"),
            ("Garantiya bor", "Bor"), ("Garantiya bor", "Garantiya yo'q"), ("Pulini qaytaraman", "Pulini qaytarmayman"), ("Верну деньги", "Не верну деньги"), ("Доставка 12.12.2026", "Доставка 20.12.2026"),
            ("Yetkazish bepul", "Yetkazish 50 000 so'm"), ("Приеду в 14:00", "Приеду в 16:00"), ("8600 0000 0000 0001", "8600 0000 0000 0002"), ("Beraman", "Bermayman"),
        ]
        for (old, new) in same { XCTAssertFalse(DealText(new).changesMeaning(of: DealText(old)), "\(old) -> \(new)") }
        for (old, new) in different { XCTAssertTrue(DealText(new).changesMeaning(of: DealText(old)), "\(old) -> \(new)") }
    }

    func testHostileTextsAreFast() {
        let texts = [
            String(repeating: "8600 0000 0000 000", count: 60_000), String(repeating: "4 200 ", count: 200_000), String(repeating: "1", count: 1_000_000), String(repeating: "4 mln 200 ming ", count: 60_000),
            "a" + String(repeating: "\u{301}", count: 1_000_000), String(repeating: "oldindan ", count: 100_000), String(repeating: "pul ", count: 200_000), String(repeating: "yarim ", count: 100_000),
            String(repeating: "\u{200b}", count: 1_000_000), String(repeating: "?", count: 1_000_000), String(repeating: "1.1.", count: 200_000), String(repeating: "$", count: 1_000_000), String(repeating: "👨‍👩‍👧‍👦", count: 50_000),
            String(repeating: "9999999999999 mlrd yarim mln ", count: 1_000), String(repeating: "8600000000000001 ", count: 10_000),
        ]
        for text in texts {
            let began = Date()
            _ = DealText(text)
            XCTAssertLessThan(Date().timeIntervalSince(began), 0.2, String(text.prefix(20)))
        }
    }

    func testReadingManyMessagesIsFast() {
        let texts = ["Narxi 4 200 000 so'm, yetkazish bepul.", "Здравствуйте, доставка есть?", "Да, привезём завтра после обеда.", "Ok", "Можно фото коробки и серийный номер? Хочу проверить гарантию до того, как переведу деньги."]
        let began = Date()
        for index in 0 ..< 2_000 { _ = DealText(texts[index % texts.count]) }
        let spent = Date().timeIntervalSince(began)
        print("Reading 2,000 messages: \(Int(spent * 1_000)) ms")
        XCTAssertLessThan(spent, 2)
    }
}
