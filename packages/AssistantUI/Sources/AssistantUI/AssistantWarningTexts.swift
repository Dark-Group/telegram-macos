import AssistantKit
import Foundation

extension AssistantLoomScreens {
    public static func text(of warning: RiskWarning, isUnderMessage: Bool = true) -> String {
        switch warning.fact {
        case let .card(_, old, seenAt):
            let date = Date(timeIntervalSince1970: TimeInterval(seenAt))
            return Calendar.current.isDateInToday(date) ? L.assistant.warningCardToday(time.string(from: date), old) : L.assistant.warningCardEarlier(day(date), old)
        case let .price(old, new):
            return warning.rule == .editedAfterReply ? L.assistant.warningPriceAfterReply(text(of: old), text(of: new)) : L.assistant.warningPrice(text(of: old), text(of: new))
        case .otherMeaning:
            return L.assistant.warningEditedAfterReply
        case let .deleted(promises, amounts):
            let names = promises.map { promise -> String in
                switch promise {
                case .guarantee: return L.assistant.promiseGuarantee
                case .refund: return L.assistant.promiseRefund
                case .delivery: return L.assistant.promiseDelivery
                }
            }
            let promise = (names + (amounts.isEmpty ? [] : [text(of: amounts)])).joined(separator: ", ")
            return isUnderMessage ? L.assistant.warningPromise(promise) : L.assistant.warningDeletedPromise(promise)
        case .pressure:
            return L.assistant.warningPressure
        }
    }

    static func text(of amounts: [DealAmount]) -> String {
        return amounts.prefix(3).map(text(of:)).joined(separator: ", ")
    }

    public static func text(of amount: DealAmount) -> String {
        let number = numbers.string(from: NSNumber(value: Double(amount.hundredths) / 100)) ?? ""
        switch amount.currency {
        case .sum?: return "\(number)\u{a0}\(L.assistant.currencySum)"
        case .dollar?: return "\(number)\u{a0}$"
        case .euro?: return "\(number)\u{a0}€"
        case .ruble?: return "\(number)\u{a0}₽"
        case nil: return number
        }
    }

    private static let numbers: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "\u{a0}"
        formatter.groupingSize = 3
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = 2
        return formatter
    }()
}
