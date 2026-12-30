import AssistantKit
import Foundation
import HiddenChatHooks
import LoomCore
import Postbox
import SelectPeersUI
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit

extension AssistantArchiveLoomLibrary {
    static func implementPanel(_ libraries: LoomLibraries, context: any AccountContextProtocol, hooks: AssistantUIHooks) {
        let account = context.peerId.toInt64()
        func source(_ name: String, _ make: @escaping (any AccountContextProtocol, [Value]) -> Signal<[String: Value], NoError>?) {
            libraries.implementSource("assistantArchive." + name) { [weak context] args, _, update in
                guard let context, let values = make(context, args) else { return {} }
                let disposable = (hooks.isLocked() |> distinctUntilChanged |> mapToSignal { $0 ? .single(["rows": .list([])]) : values } |> inOrder(on: .mainQueue())).start(next: { value in
                    update(.record(value.merging(["ready": .bool(true)]) { $1 }))
                })
                return { disposable.dispose() }
            }
        }
        func action(_ name: String, _ make: @escaping ([Value]) -> AssistantPanelHooks.Action?) {
            libraries.implementAction("assistantArchive." + name) { [weak context] args, _ in
                guard let context, let action = make(args) else { return }
                hooks.panel.perform(context, action)
            }
        }
        source("warnings") { context, args in
            guard let chat = args.first.flatMap(chat) else { return nil }
            return hooks.panel.warnings(context, chat) |> map { shown, quiet in
                ["rows": .list(shown.map(row)), "quiet": .list(RiskRule.allCases.filter(quiet.contains).map { .string($0.rawValue) })]
            }
        }
        source("unanswered") { context, _ in
            hooks.panel.unanswered(context) |> map { ["rows": .list($0.map(row))] }
        }
        source("calendar") { context, args in
            guard args.count == 2, let month = args[0].asInt, let day = args[1].asInt else { return nil }
            return hooks.panel.planned(context) |> map { calendar($0, month: month, day: day) }
        }
        source("reminders") { context, _ in
            hooks.panel.reminders(context) |> map { rows in
                let now = Int64(Date().timeIntervalSince1970)
                return ["rows": .list(rows.map { row($0, now: now) })]
            }
        }
        libraries.implementSource("assistantArchive.reminderTimes") { [weak context] args, _, update in
            guard let context, args.count == 2, let chat = chat(args[0]), let message = args[1].asInt else { return {} }
            let disposable = (hooks.panel.message(context, chat, Int32(clamping: message)) |> deliverOnMainQueue).start(next: { found in
                update(.list(AssistantReminder.times(after: Date(), text: found?.text ?? "", sentAt: found?.sentAt).map { time in
                    let clock = AssistantLoomScreens.time.string(from: time.date)
                    return .record(["day": .string(time.day.rawValue), "clock": .string(time.day == .message ? "\(AssistantLoomScreens.day(time.date)), \(clock)" : clock), "at": .int(Int(time.date.timeIntervalSince1970))])
                }))
            })
            return { disposable.dispose() }
        }
        libraries.implementAction("assistantArchive.pickPerson") { [weak context] args, call in
            guard let context, let event = args.first?.text else { return }
            let visibility = FeatureHiddenChatsHooks.context(for: context.account).current
            let hidden = visibility.hiddenPeerIds.union(visibility.privatePeerIds ?? [])
            let behavior = SelectChatsBehavior(settings: [.contacts, .groups, .bots], excludePeerIds: Array(hidden), limit: 1)
            let picked = selectModalPeers(window: context.window, context: context, title: L.assistant.planPerson, limit: 1, behavior: behavior)
            _ = (picked |> mapToSignal { chats -> Signal<Peer?, NoError> in
                guard let chat = chats.first else { return .single(nil) }
                return context.account.postbox.transaction { $0.getPeer(chat) }
            } |> deliverOnMainQueue).start(next: { [weak context] peer in
                guard let context, let peer else { return }
                call.send(event, [.string("\(peer.id.toInt64())"), .string(peer.debugDisplayTitle), .bool(AssistantDealReader.isPerson(peer, account: context.peerId))])
            })
        }
        libraries.implementAction("assistantArchive.schedule") { [weak context] args, call in
            guard let context, args.count == 4, let chat = chat(args[1]), let time = args[3].asInt else { return }
            let event = args[0].text
            hooks.panel.perform(context, .schedule(chat, args[2].text, Date(timeIntervalSince1970: TimeInterval(time)), { status in call.send(event, [.string(status)]) }))
        }
        action("answer") { args in
            guard args.count == 4, let chat = chat(args[0]), let message = args[1].asInt, let rule = RiskRule(rawValue: args[2].text), let answer = RiskAnswer(rawValue: args[3].text) else { return nil }
            return .answer(chat, Int32(clamping: message), rule, answer)
        }
        action("silence") { args in
            guard args.count == 3, let chat = chat(args[0]), let rule = RiskRule(rawValue: args[1].text) else { return nil }
            return .silence(chat, rule, args[2].isTruthy)
        }
        action("showWarning") { args in
            guard args.count == 2, let chat = chat(args[0]), let message = args[1].asInt else { return nil }
            return .showWarning(chat, Int32(clamping: message))
        }
        action("confirmDeal") { args in args.first.flatMap(chat).map { .confirmDeal($0) } }
        action("remind") { args in
            guard args.count == 5, let chat = chat(args[0]), let message = args[1].asInt, let time = args[3].asInt else { return nil }
            return .remind(.init(message: .init(account: account, chat: chat.toInt64(), message: Int32(clamping: message)), note: args[2].text, dueAt: Int64(time), endsWithAnswer: args[4].isTruthy))
        }
        action("openReminder") { args in args.first?.asInt.map { .openReminder(Int64($0)) } }
        action("openScheduled") { args in args.first.flatMap(chat).map { .openScheduled($0) } }
        action("finishReminder") { args in args.first?.asInt.map { .finish(Int64($0)) } }
        action("postponeReminder") { args in args.first?.asInt.map { .postpone(Int64($0)) } }
        action("closePanel") { _ in .close }
    }

    static func calendar(_ planned: [AssistantPlanned], month: Int, day: Int, now: Date = Date(), calendar: Calendar = .current) -> [String: Value] {
        guard let shown = CalendarMonth(monthsAhead: month, of: now, calendar: calendar) else { return [:] }
        let today = calendar.startOfDay(for: now)
        let selected = day > 0 ? Date(timeIntervalSince1970: TimeInterval(day)) : today
        let days = Dictionary(grouping: planned.sorted { $0.at < $1.at }) { calendar.startOfDay(for: $0.at) }
        let names = AssistantLoomScreens.formatter("LLLL y")
        let weekdays = names.shortStandaloneWeekdaySymbols ?? []
        let nextHour = calendar.date(bySetting: .minute, value: 0, of: now.addingTimeInterval(60 * 60)) ?? now
        let addAt = selected == today ? nextHour : calendar.date(bySettingHour: 10, minute: 0, second: 0, of: selected) ?? selected
        return [
            "title": .string(names.string(from: shown.start).prefix(1).uppercased() + names.string(from: shown.start).dropFirst()),
            "weekdays": .list((weekdays.dropFirst() + weekdays.prefix(1)).map { .string($0) }),
            "days": .list(shown.days.map { day in
                .record(["date": .int(Int(day.date.timeIntervalSince1970)), "number": .int(day.number), "label": .string(AssistantLoomScreens.day(day.date)), "isInMonth": .bool(day.isInMonth), "isToday": .bool(day.date == today), "kinds": .list((days[day.date] ?? []).map { .string($0.kind.rawValue) })])
            }),
            "selected": .int(Int(selected.timeIntervalSince1970)),
            "selectedTitle": .string(AssistantLoomScreens.day(selected, "EEEEdMMMM")),
            "canAdd": .bool(selected >= today),
            "addAt": .int(Int(addAt.timeIntervalSince1970)),
            "rows": .list((days[selected] ?? []).map { item in
                .record(["id": .int(Int(item.id)), "kind": .string(item.kind.rawValue), "chat": .string("\(item.chat.toInt64())"), "title": .string(item.title), "text": .string(item.text), "clock": .string(AssistantLoomScreens.time.string(from: item.at)), "isLate": .bool(item.kind == .reminder && item.at <= now), "untilAnswer": .bool(item.endsWithAnswer), "isRefused": .bool(item.isRefused)])
            }),
        ]
    }

    private static func chat(_ value: Value) -> PeerId? {
        return Int64(value.text).map { PeerId($0) }
    }

    private static func row(_ shown: ShownWarning) -> Value {
        let warning = shown.warning
        return .record(["message": .int(Int(warning.message)), "rule": .string(warning.rule.rawValue), "text": .string(AssistantLoomScreens.text(of: warning, isUnderMessage: false)), "at": .int(Int(warning.changedAt)), "helped": .bool(shown.hasHelped)])
    }

    private static func row(_ open: AssistantOpenQuestion) -> Value {
        var waitsForYou = false
        if case .waitsForYou = open.question { waitsForYou = true }
        return .record(["chat": .string("\(open.chat.toInt64())"), "message": .int(Int(open.question.message)), "title": .string(open.title), "text": .string(open.text), "at": .int(Int(open.question.askedAt)), "waitsForYou": .bool(waitsForYou)])
    }

    private static func row(_ row: AssistantReminderRow, now: Int64) -> Value {
        let reminder = row.reminder
        return .record(["id": .int(Int(reminder.id)), "chat": .string("\(reminder.message.chat)"), "message": .int(Int(reminder.message.message)), "title": .string(row.title), "note": .string(reminder.note), "text": .string(row.text), "at": .int(Int(reminder.dueAt)), "untilAnswer": .bool(reminder.endsWithAnswer), "isDue": .bool(reminder.dueAt <= now)])
    }
}
