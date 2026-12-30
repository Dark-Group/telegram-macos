import Foundation

struct DealWords {
    private struct Part {
        let text: String
        let isStem: Bool

        func matches(_ word: String) -> Bool {
            return isStem ? word.hasPrefix(text) : word == text
        }
    }

    private var phrases = [String: [[Part]]]()

    init(_ list: [String]) {
        for phrase in list {
            let parts = Self.folded(phrase).split(separator: " ").map { Part(text: $0.replacingOccurrences(of: "*", with: ""), isStem: $0.hasSuffix("*")) }
            guard let first = parts.first else { continue }
            phrases[String(first.text.prefix(2)), default: []].append(parts)
        }
    }

    func matches(_ words: [String], at start: Int) -> Bool {
        guard let candidates = phrases[String(words[start].prefix(2))] else { return false }
        return candidates.contains { parts in
            start + parts.count <= words.count && parts.indices.allSatisfy { parts[$0].matches(words[start + $0]) }
        }
    }

    func matches(_ word: String) -> Bool {
        return matches([word], at: 0)
    }

    func count(in words: [String]) -> Int {
        return words.indices.filter { matches(words, at: $0) }.count
    }

    func isFound(in words: [String]) -> Bool {
        return words.indices.contains { matches(words, at: $0) }
    }

    private static let ignored: Set<Unicode.Scalar> = ["'", "\u{2bb}", "\u{2bc}", "\u{2b9}", "\u{2018}", "\u{2019}", "`", "\u{b4}", "\u{ad}", "\u{200b}", "\u{200c}", "\u{200d}", "\u{200e}", "\u{200f}", "\u{2060}", "\u{feff}"]

    static func folded(_ text: String, limit: Int = .max) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars.prefix(limit) where !ignored.contains(scalar) { scalars.append(scalar) }
        return String(scalars).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

extension DealWords {
    static let prepayment = DealWords([
        "oldindan tolo*", "oldindan tola*", "oldindan tashla*", "oldindan pul*", "avans*", "zaklad*", "zakalat*", "bonak*", "bron uchun", "bron qilish uchun", "predoplat*",
        "олдиндан тўло*", "олдиндан тўла*", "олдиндан ташла*", "олдиндан пул*", "бўнак*", "закалат*", "заклад*", "брон учун", "брон қилиш учун",
        "предоплат*", "аванс*", "задат*", "залог*", "за бронь", "для брони",
    ])

    static let pressure = DealWords([
        "hoziroq", "tezroq tashla*", "tezroq tola*", "tezroq otkaz*", "shoshil*", "faqat bugun*", "bugun tolamasa*", "bugun tashlamasa*", "boshqa xaridor*", "boshqa mijoz*", "boshqa klient*", "boshqasi olib ket*", "boshqasiga sot*", "boshqasiga ber*", "navbatda odam*", "navbat bor",
        "ҳозироқ", "тезроқ ташла*", "тезроқ тўла*", "тезроқ ўтказ*", "шошил*", "фақат бугун*", "бугун тўламаса*", "бугун ташламаса*", "бошқа харидор*", "бошқа мижоз*", "бошқа клиент*", "бошқаси олиб кет*", "бошқасига сот*", "бошқасига бер*", "навбатда одам*", "навбат бор",
        "срочно", "прямо сейчас", "только сегодня", "быстрее перевод*", "быстрее перевед*", "быстрее скин*", "быстрее оплат*", "другой покупател*", "другие покупател*", "другой клиент*", "уже забира*", "очередь на*", "отдам другому", "продам другому",
    ])

    static let guarantee = DealWords(["kafolat*", "garanti*", "кафолат*", "гаранти*"])

    static let refund = DealWords([
        "qaytarib ber*", "pulini qaytar*", "pulingizni qaytar*", "puliz* qaytar*", "pul* toliq qaytar*", "qaytaraman", "qaytaramiz",
        "қайтариб бер*", "пулини қайтар*", "пулингизни қайтар*", "пулиз* қайтар*", "пул* тўлиқ қайтар*", "қайтараман", "қайтарамиз",
        "верну деньги", "вернем деньги", "деньги верн*", "возврат*", "верну все", "верну полност*",
    ])

    static let delivery = DealWords([
        "yetkazib ber*", "yetkazish*", "dostavk*", "olib kelaman", "olib boraman", "olib kelib ber*", "yuboraman", "jonataman",
        "етказиб бер*", "етказиш*", "доставк*", "олиб келаман", "олиб бораман", "олиб келиб бер*", "юбораман", "жўнатаман",
        "доставим", "доставлю", "привезу", "привезем", "отправлю", "отправим",
    ])

    static let days = DealWords([
        "bugun*", "ertaga*", "indin*", "dushanba*", "seshanba*", "chorshanba*", "payshanba*", "juma*", "shanba*", "yakshanba*",
        "бугун*", "эртага*", "индин*", "душанба*", "сешанба*", "чоршанба*", "пайшанба*", "жума*", "шанба*", "якшанба*",
        "сегодня", "завтра", "послезавтра", "понедельник*", "вторник*", "среда", "среду", "среды", "четверг*", "пятниц*", "суббот*", "воскресен*",
    ])

    static let negations = DealWords(["yoq", "emas", "йўқ", "эмас", "не", "нет", "без", "нельзя"])
    static let negativeEndings = ["maydi", "mayman", "maymiz", "maydilar", "madi", "madim", "майди", "майман", "маймиз", "майдилар", "мади", "мадим"].map { DealWords.folded($0) }

    static let questions = DealWords([
        "qancha*", "nechpul*", "necha", "nechi", "qachon*", "qayer*", "qanaqa", "bormi", "mumkinmi", "boladimi", "kerakmi",
        "қанча*", "нечпул*", "неча", "нечи", "қачон*", "қаер*", "қанақа", "борми", "мумкинми", "бўладими", "керакми",
        "сколько", "почем", "когда", "можно ли", "есть ли",
    ])

    static let priceWords = DealWords(["narx*", "нарх*", "цена", "цену", "цены", "price", "стоит", "стоимость"])
    static let mileage = DealWords(["probeg*", "пробег*", "yurgani", "юргани"])
    static let units = DealWords([
        "km", "км", "kg", "кг", "gr", "гр", "g", "г", "sm", "см", "mm", "мм", "m", "м", "metr*", "метр*", "litr*", "литр*", "l", "л",
        "dona*", "дона*", "ta", "та", "tasi", "таси", "шт", "штук*", "kishi*", "киши*", "odam*", "одам*", "чел", "человек*",
        "kun*", "кун*", "день", "дня", "дней", "oy", "ой", "месяц*", "мес", "yil*", "йил*", "год", "года", "лет", "soat*", "соат*", "час", "часа", "часов", "minut*", "минут*", "daqiqa*", "дақиқа*", "мин",
        "gb", "гб", "tb", "тб", "mb", "мб", "mah", "sotix*", "сотих*", "соток", "сотк*", "kv", "кв", "foiz*", "фоиз*", "процент*", "probeg*", "пробег*", "prosmotr*", "просмотр*", "obunachi*", "подписчик*", "marta*", "марта", "раз", "раза", "qadam*", "қадам*", "шаг*",
    ])
}
