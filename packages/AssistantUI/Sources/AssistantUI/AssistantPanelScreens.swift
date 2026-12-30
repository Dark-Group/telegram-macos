import AssistantKit
import Foundation
import InputDataUI
import LocalAnimations
import LoomCore
import Postbox
import TelegramContext
import TGUIKit

extension AssistantLoomScreens {
    public enum WarningAction {
        case answer(RiskAnswer)
        case silence
    }

    public static func makePanel(_ context: any AccountContextProtocol, chat: PeerId, isPerson: Bool) -> LoomScreenController? {
        return LoomScreens.controller("assistant.panel", context: context, state: ["chat": .string("\(chat.toInt64())"), "isPerson": .bool(isPerson)]) as? LoomScreenController
    }

    public static func ask(_ context: any AccountContextProtocol, _ question: SendingCheck.Question, send: @escaping () -> Void) {
        let title: String
        let text: String
        switch question.fact {
        case let .card(new, known):
            title = L.assistant.sendingCardTitle
            text = L.assistant.sendingCard(new, known)
        case let .sum(new, agreed):
            title = L.assistant.sendingSumTitle
            text = L.assistant.sendingSum(self.text(of: new), self.text(of: agreed))
        }
        LoomScreens.open("assistant.sending", context: context, state: ["title": .string(title), "text": .string(text)], presentation: .modal, onResult: { result in
            if result.text == "send" { send() }
        })
    }

    public static func warningItem(_ perform: @escaping (WarningAction) -> Void) -> ContextMenuItem {
        let menu = ContextMenu()
        menu.addItem(ContextMenuItem(L.assistant.warningHelped, handler: { perform(.answer(.helped)) }, itemImage: MenuAnimation.menu_check_selected.value))
        menu.addItem(ContextMenuItem(L.assistant.warningFalseAlarm, handler: { perform(.answer(.falseAlarm)) }, itemImage: MenuAnimation.menu_report_false_positive.value))
        menu.addItem(ContextMenuItem(L.assistant.warningDismiss, handler: { perform(.answer(.dismissed)) }, itemImage: MenuAnimation.menu_clear_history.value))
        menu.addItem(ContextMenuItem(L.assistant.warningQuiet, handler: { perform(.silence) }, itemImage: MenuAnimation.menu_mute.value))
        let item = ContextMenuItem(L.assistant.warningMenu, itemImage: MenuAnimation.menu_report.value)
        item.submenu = menu
        return item
    }

    public static func openCalendar(_ context: any AccountContextProtocol) {
        LoomScreens.open("assistant.calendar", context: context, presentation: .push)
    }

    public static func calendarItem(_ context: any AccountContextProtocol) -> ContextMenuItem {
        return ContextMenuItem(L.assistant.calendarTitle, handler: { [weak context] in context.map(openCalendar) }, itemImage: MenuAnimation.menu_schedule_message.value)
    }

    public static func mark(_ reminder: AssistantReminder) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(reminder.dueAt))
        return L.assistant.reminderMark("\(day(date)), \(time.string(from: date))")
    }

    public static func scheduled(_ date: Date) -> String {
        return L.assistant.planScheduled("\(day(date)), \(time.string(from: date))")
    }

    public static func remindItem(_ context: any AccountContextProtocol, _ message: MessageId, isPerson: Bool) -> ContextMenuItem {
        return ContextMenuItem(L.assistant.reminderMenu, handler: { [weak context] in
            guard let context else { return }
            LoomScreens.open("assistant.remind", context: context, state: ["chat": .string("\(message.peerId.toInt64())"), "message": .int(Int(message.id)), "isPerson": .bool(isPerson)], presentation: .modal)
        }, itemImage: MenuAnimation.menu_schedule_message.value)
    }

    public static func dealItem(_ perform: @escaping () -> Void) -> ContextMenuItem {
        return ContextMenuItem(L.assistant.dealTitle, handler: perform, itemImage: MenuAnimation.menu_check_selected.value)
    }

    public static func panelItem(_ perform: @escaping () -> Void) -> ContextMenuItem {
        return ContextMenuItem(L.assistant.panelTitle, handler: perform, itemImage: MenuAnimation.menu_report.value)
    }

    public static func pluginPanelItem(_ perform: @escaping () -> Void) -> ContextMenuItem {
        return ContextMenuItem(L.plugins.sidePanelToggle, handler: perform)
    }

    public static var mediaTitle: String { L.peerMedia.media }

    public static var lockedMessage: String { L.assistant.lockedMessage }

    public static var reminderNotification: (title: String, text: String) {
        return (L.assistant.reminderTitle, L.assistant.reminderNotification)
    }

    public static func savedReminder(_ dueAt: Int64, isAllowed: Bool) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(dueAt))
        let saved = L.assistant.reminderSaved("\(day(date)), \(time.string(from: date))")
        return isAllowed ? saved : saved + "\n" + L.assistant.reminderNotAllowed
    }
}
