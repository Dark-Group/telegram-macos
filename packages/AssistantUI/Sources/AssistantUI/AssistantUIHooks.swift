import AppKit
import AssistantKit
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramMediaImages
import TGUIKit

public struct AssistantArchiveState: Equatable {
    public var preferences: ArchivePreferences
    public var hasFile: Bool
    public var hasUnreadableFile: Bool

    public init(preferences: ArchivePreferences, hasFile: Bool, hasUnreadableFile: Bool) {
        self.preferences = preferences
        self.hasFile = hasFile
        self.hasUnreadableFile = hasUnreadableFile
    }
}

public struct AssistantChatContents {
    public var numbers: ArchiveChatNumbers
    public var title: String
    public var contents: ArchiveStore.Contents

    public init(numbers: ArchiveChatNumbers, title: String, contents: ArchiveStore.Contents) {
        self.numbers = numbers
        self.title = title
        self.contents = contents
    }
}

public struct AssistantOpenQuestion {
    public var question: UnansweredQuestion
    public var chat: PeerId
    public var title: String
    public var text: String

    public init(question: UnansweredQuestion, chat: PeerId, title: String, text: String) {
        self.question = question
        self.chat = chat
        self.title = title
        self.text = text
    }
}

public struct AssistantReminderRow {
    public var reminder: AssistantReminder
    public var title: String
    public var text: String

    public init(reminder: AssistantReminder, title: String, text: String) {
        self.reminder = reminder
        self.title = title
        self.text = text
    }
}

public struct AssistantPlanned: Equatable {
    public enum Kind: String {
        case reminder, message
    }

    public var kind: Kind
    public var id: Int64
    public var chat: PeerId
    public var title: String
    public var text: String
    public var at: Date
    public var endsWithAnswer: Bool
    public var isRefused: Bool

    public init(kind: Kind, id: Int64, chat: PeerId, title: String, text: String, at: Date, endsWithAnswer: Bool = false, isRefused: Bool = false) {
        self.kind = kind
        self.id = id
        self.chat = chat
        self.title = title
        self.text = text
        self.at = at
        self.endsWithAnswer = endsWithAnswer
        self.isRefused = isRefused
    }
}

public struct AssistantPanelHooks {
    public enum Action {
        case answer(PeerId, Int32, RiskRule, RiskAnswer)
        case silence(PeerId, RiskRule, Bool)
        case showWarning(PeerId, Int32)
        case confirmDeal(PeerId)
        case remind(AssistantReminder)
        case openReminder(Int64)
        case schedule(PeerId, String, Date, (String) -> Void)
        case openScheduled(PeerId)
        case finish(Int64)
        case postpone(Int64)
        case close
    }

    public var warnings: (any AccountContextProtocol, PeerId) -> Signal<([ShownWarning], Set<RiskRule>), NoError>
    public var unanswered: (any AccountContextProtocol) -> Signal<[AssistantOpenQuestion], NoError>
    public var reminders: (any AccountContextProtocol) -> Signal<[AssistantReminderRow], NoError>
    public var planned: (any AccountContextProtocol) -> Signal<[AssistantPlanned], NoError>
    public var message: (any AccountContextProtocol, PeerId, Int32) -> Signal<(text: String, sentAt: Date)?, NoError>
    public var counts: () -> Signal<RiskCounts, NoError>
    public var perform: (any AccountContextProtocol, Action) -> Void

    public init(warnings: @escaping (any AccountContextProtocol, PeerId) -> Signal<([ShownWarning], Set<RiskRule>), NoError>, unanswered: @escaping (any AccountContextProtocol) -> Signal<[AssistantOpenQuestion], NoError>, reminders: @escaping (any AccountContextProtocol) -> Signal<[AssistantReminderRow], NoError>, planned: @escaping (any AccountContextProtocol) -> Signal<[AssistantPlanned], NoError>, message: @escaping (any AccountContextProtocol, PeerId, Int32) -> Signal<(text: String, sentAt: Date)?, NoError>, counts: @escaping () -> Signal<RiskCounts, NoError>, perform: @escaping (any AccountContextProtocol, Action) -> Void) {
        self.warnings = warnings
        self.unanswered = unanswered
        self.reminders = reminders
        self.planned = planned
        self.message = message
        self.counts = counts
        self.perform = perform
    }
}

public struct AssistantUIHooks {
    public static var shared: AssistantUIHooks?

    public var page: (any AccountContextProtocol, ArchiveRequest) -> Signal<ArchivePage, NoError>
    public var pauses: () -> Signal<[ArchiveStore.Pause], NoError>
    public var changes: (any AccountContextProtocol) -> Signal<Void, NoError>
    public var access: (any AccountContextProtocol) -> Signal<Void, NoError>
    public var isLocked: () -> Signal<Bool, NoError>
    public var state: () -> Signal<AssistantArchiveState, NoError>
    public var change: (ArchivePreferenceChange) -> Void
    public var isSaved: (any AccountContextProtocol, PeerId) -> Signal<Bool, NoError>
    public var excluded: (any AccountContextProtocol) -> Signal<[ArchiveChatNumbers], NoError>
    public var contents: (any AccountContextProtocol, [PeerId]) -> Signal<[AssistantChatContents], NoError>
    public var picture: (any AccountContextProtocol, String, CGFloat) -> Signal<ImageDataTransformation, NoError>
    public var versions: (any AccountContextProtocol, Int64, Int32) -> Signal<[ArchiveEntry], NoError>
    public var setImportant: (Bool, Int64) -> Void
    public var openChat: (any AccountContextProtocol, ArchivedMessage.ID, Int32) -> Void
    public var confirm: (any AccountContextProtocol, NavigationViewController, String, @escaping () -> Void) -> Void
    public var panel: AssistantPanelHooks

    public init(page: @escaping (any AccountContextProtocol, ArchiveRequest) -> Signal<ArchivePage, NoError>, pauses: @escaping () -> Signal<[ArchiveStore.Pause], NoError>, changes: @escaping (any AccountContextProtocol) -> Signal<Void, NoError>, access: @escaping (any AccountContextProtocol) -> Signal<Void, NoError>, isLocked: @escaping () -> Signal<Bool, NoError>, state: @escaping () -> Signal<AssistantArchiveState, NoError>, change: @escaping (ArchivePreferenceChange) -> Void, isSaved: @escaping (any AccountContextProtocol, PeerId) -> Signal<Bool, NoError>, excluded: @escaping (any AccountContextProtocol) -> Signal<[ArchiveChatNumbers], NoError>, contents: @escaping (any AccountContextProtocol, [PeerId]) -> Signal<[AssistantChatContents], NoError>, picture: @escaping (any AccountContextProtocol, String, CGFloat) -> Signal<ImageDataTransformation, NoError>, versions: @escaping (any AccountContextProtocol, Int64, Int32) -> Signal<[ArchiveEntry], NoError>, setImportant: @escaping (Bool, Int64) -> Void, openChat: @escaping (any AccountContextProtocol, ArchivedMessage.ID, Int32) -> Void, confirm: @escaping (any AccountContextProtocol, NavigationViewController, String, @escaping () -> Void) -> Void, panel: AssistantPanelHooks) {
        self.page = page
        self.pauses = pauses
        self.changes = changes
        self.access = access
        self.isLocked = isLocked
        self.state = state
        self.change = change
        self.isSaved = isSaved
        self.excluded = excluded
        self.contents = contents
        self.picture = picture
        self.versions = versions
        self.setImportant = setImportant
        self.openChat = openChat
        self.confirm = confirm
        self.panel = panel
    }
}
