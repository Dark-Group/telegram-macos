public struct DealTemplate {
    private enum Language {
        case uzbek, uzbekCyrillic, russian
    }

    public let text: String

    public init(texts: [String], price: DealAmount?) {
        let language = Self.language(texts)
        let sum = price.map { Self.describe($0, language) } ?? ""
        switch language {
        case .uzbek:
            text = "Kelishuvni tasdiqlaymiz:\nNarxi: \(sum)\nMuddati: \nShartlari: \nHammasi to'g'rimi? Iltimos, \"ha\" deb yozing."
        case .uzbekCyrillic:
            text = "Келишувни тасдиқлаймиз:\nНархи: \(sum)\nМуддати: \nШартлари: \nҲаммаси тўғрими? Илтимос, «ҳа» деб ёзинг."
        case .russian:
            text = "Подтвердим договорённость:\nЦена: \(sum)\nСрок: \nУсловия: \nВсё верно? Напишите, пожалуйста, «да»."
        }
    }

    private static func language(_ texts: [String]) -> Language {
        var latin = 0
        var cyrillic = 0
        var uzbekLetters = 0
        for scalar in texts.lazy.flatMap({ $0.unicodeScalars.prefix(500) }) {
            switch scalar.value {
            case 0x61 ... 0x7a, 0x41 ... 0x5a: latin += 1
            case 0x40e, 0x45e, 0x49a, 0x49b, 0x492, 0x493, 0x4b2, 0x4b3: uzbekLetters += 1
            case 0x400 ... 0x45f: cyrillic += 1
            default: break
            }
        }
        if latin >= cyrillic + uzbekLetters { return .uzbek }
        return uzbekLetters > 0 ? .uzbekCyrillic : .russian
    }

    private static func describe(_ amount: DealAmount, _ language: Language) -> String {
        let number = group(amount.hundredths / 100) + (amount.hundredths % 100 == 0 ? "" : "," + (amount.hundredths % 100 < 10 ? "0" : "") + "\(amount.hundredths % 100)")
        switch amount.currency {
        case .sum?: return number + " " + (language == .uzbek ? "so'm" : language == .uzbekCyrillic ? "сўм" : "сум")
        case .dollar?: return number + " $"
        case .euro?: return number + " €"
        case .ruble?: return number + " ₽"
        case nil: return number
        }
    }

    private static func group(_ value: Int64) -> String {
        let digits = Array("\(value)")
        return digits.enumerated().map { index, digit in (index > 0 && (digits.count - index) % 3 == 0 ? " " : "") + String(digit) }.joined()
    }
}
