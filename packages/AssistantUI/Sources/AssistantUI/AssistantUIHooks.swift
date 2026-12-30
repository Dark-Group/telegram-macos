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

public struct AssistantUIHooks {
    public static var shared: AssistantUIHooks?

    public var page: (any AccountContextProtocol, ArchiveRequest) -> Signal<ArchivePage, NoError>
    public var pauses: () -> Signal<[ArchiveStore.Pause], NoError>
    public var changes: (any AccountContextProtocol) -> Signal<Void, NoError>
    public var access: (any AccountContextProtocol) -> Signal<Void, NoError>
    public var isLocked: () -> Signal<Bool, NoError>
    public var state: () -> Signal<AssistantArchiveState, NoError>
    public var change: (ArchivePreferenceChange) -> Void
    public var picture: (any AccountContextProtocol, String, CGFloat) -> Signal<ImageDataTransformation, NoError>
    public var versions: (any AccountContextProtocol, Int64, Int32) -> Signal<[ArchiveEntry], NoError>
    public var setImportant: (Bool, Int64) -> Void
    public var openChat: (any AccountContextProtocol, ArchivedMessage.ID, Int32) -> Void
    public var confirm: (any AccountContextProtocol, NavigationViewController, String, @escaping () -> Void) -> Void

    public init(page: @escaping (any AccountContextProtocol, ArchiveRequest) -> Signal<ArchivePage, NoError>, pauses: @escaping () -> Signal<[ArchiveStore.Pause], NoError>, changes: @escaping (any AccountContextProtocol) -> Signal<Void, NoError>, access: @escaping (any AccountContextProtocol) -> Signal<Void, NoError>, isLocked: @escaping () -> Signal<Bool, NoError>, state: @escaping () -> Signal<AssistantArchiveState, NoError>, change: @escaping (ArchivePreferenceChange) -> Void, picture: @escaping (any AccountContextProtocol, String, CGFloat) -> Signal<ImageDataTransformation, NoError>, versions: @escaping (any AccountContextProtocol, Int64, Int32) -> Signal<[ArchiveEntry], NoError>, setImportant: @escaping (Bool, Int64) -> Void, openChat: @escaping (any AccountContextProtocol, ArchivedMessage.ID, Int32) -> Void, confirm: @escaping (any AccountContextProtocol, NavigationViewController, String, @escaping () -> Void) -> Void) {
        self.page = page
        self.pauses = pauses
        self.changes = changes
        self.access = access
        self.isLocked = isLocked
        self.state = state
        self.change = change
        self.picture = picture
        self.versions = versions
        self.setImportant = setImportant
        self.openChat = openChat
        self.confirm = confirm
    }
}
