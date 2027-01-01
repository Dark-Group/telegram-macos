import AssistantKit
import BasicAlerts
import Foundation
import InputDataUI
import LocalAnimations
import Localization
import LoomCore
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit

public enum AssistantLoomScreens {
    public static let archive = "assistant.archive"
    private static let panel = "assistant.panel"
    private static let sending = "assistant.sending"
    private static let exclude = "assistant.exclude"
    private static let reminder = "assistant.remind"
    private static let calendar = "assistant.calendar"
    private static let plan = "assistant.plan"
    private static let photo = "assistant.photo"
    private static let versions = "assistant.versions"
    public static let smallPicture = "small_"

    public static func isProtected(_ screen: String) -> Bool {
        return [archive, photo, versions, panel, sending, exclude, reminder, calendar, plan, ProtectedChatsScreen.id].contains(screen)
    }

    public static func showsOneMessage(_ screen: String) -> Bool {
        return [photo, versions, sending].contains(screen)
    }

    public static func register() {
        for id in [archive, calendar] {
            LoomScreenRegistry.registerScreen(id, bundle: .module, requiresAccount: true) { _, arguments in
                guard let context = arguments.context, let hooks = AssistantUIHooks.shared else { return nil }
                let closing = MetaDisposable()
                return LoomScreenConfiguration(libraries: AssistantArchiveLoomLibrary.make(context: context, hooks: hooks), images: AssistantArchiveLoomLibrary.pictures(context, hooks), onClose: { closing.dispose() }, configure: { controller in
                    closing.set((hooks.isLocked() |> filter { $0 } |> deliverOnMainQueue).start(next: { [weak controller] _ in
                        guard let controller, let navigation = controller.navigationController, navigation.controller === controller else { return }
                        navigation.back(animated: false)
                    }))
                })
            }
        }
        for id in [photo, versions, sending, exclude, reminder, plan] {
            LoomScreenRegistry.registerScreen(id, bundle: .module, requiresAccount: true) { _, arguments in
                guard let context = arguments.context, let hooks = AssistantUIHooks.shared else { return nil }
                let closing = MetaDisposable()
                return LoomScreenConfiguration(libraries: AssistantArchiveLoomLibrary.make(context: context, hooks: hooks), images: AssistantArchiveLoomLibrary.pictures(context, hooks), onClose: { closing.dispose() }, configure: { controller in
                    closing.set((hooks.isLocked() |> filter { $0 } |> deliverOnMainQueue).start(next: { [weak controller] _ in
                        (controller as? ModalViewController)?.close()
                    }))
                })
            }
        }
        LoomScreenRegistry.registerScreen(panel, bundle: .module, requiresAccount: true) { _, arguments in
            guard let context = arguments.context, let hooks = AssistantUIHooks.shared else { return nil }
            return LoomScreenConfiguration(libraries: AssistantArchiveLoomLibrary.make(context: context, hooks: hooks))
        }
        ProtectedChatsScreen.register()
        LockedChatPage.register()
        QuietChatsScreen.register()
        LoomScreenRegistry.register("assistant.settings", bundle: .module) { context, _ in
            AssistantUIHooks.shared.map { AssistantArchiveLoomLibrary.make(context: context, hooks: $0) }
        }
    }

    public static func openPhoto(_ context: any AccountContextProtocol, _ photo: ArchivedPhoto) {
        let state = Value.record(["image": .string(AssistantArchiveLoomLibrary.pictureName(photo)), "width": .int(photo.width), "height": .int(photo.height), "small": .bool(photo.isSmall)])
        LoomScreens.open(self.photo, context: context, state: ["photo": state], presentation: .modal)
    }

    public static func openVersions(_ context: any AccountContextProtocol, chat: PeerId, message: Int32) {
        LoomScreens.open(versions, context: context, state: ["chat": .string("\(chat.toInt64())"), "message": .int(Int(message))], presentation: .modal)
    }

    public static func deletedMenu(_ message: Message, text: String?, context: any AccountContextProtocol, remove: @escaping () -> Void) -> [ContextMenuItem] {
        let copied = text ?? message.text
        var items = [ContextMenuItem]()
        if !copied.isEmpty {
            items.append(ContextMenuItem(L.chat.contextCopyText, handler: { copyToClipboard(copied) }, itemImage: MenuAnimation.menu_copy.value))
        }
        items.append(ContextMenuItem(L.assistant.chatRemove, handler: {
            verifyAlert_button(for: context.window, header: L.assistant.chatRemove, information: L.assistant.chatRemoveInfo, ok: L.assistant.chatRemove, successHandler: { _ in remove() })
        }, itemMode: .destruct, itemImage: MenuAnimation.menu_delete.value))
        return items
    }

    static func askBeforeExcluding(_ context: any AccountContextProtocol, _ chats: [AssistantChatContents], _ completion: @escaping (_ isAtOnce: Bool) -> Void) {
        let rows = chats.map { chat -> Value in
            .record(["title": .string(chat.title), "records": .int(chat.contents.records), "photos": .int(chat.contents.photos), "important": .int(chat.contents.important)])
        }
        LoomScreens.open(exclude, context: context, state: ["chats": .list(rows)], presentation: .modal, onResult: { result in
            switch result.text {
            case "later": completion(false)
            case "atOnce": completion(true)
            default: break
            }
        })
    }

    public static func savingItem(_ context: any AccountContextProtocol, _ numbers: ArchiveChatNumbers, isExcluded: Bool) -> ContextMenuItem {
        return ContextMenuItem(isExcluded ? L.assistant.chatSaveAgain : L.assistant.chatDontSave, handler: { [weak context] in
            guard let context, let hooks = AssistantUIHooks.shared else { return }
            let chats: Set<PeerId> = isExcluded ? [] : [PeerId(numbers.chat)]
            AssistantArchiveLoomLibrary.exclude(chats, saveAgain: isExcluded ? [numbers] : [], context, hooks, context.bindings.rootNavigation())
        }, itemImage: (isExcluded ? MenuAnimation.menu_save_as : MenuAnimation.menu_restrict).value)
    }

    public static func marksItem(areShown: Bool, toggle: @escaping () -> Void) -> ContextMenuItem? {
        guard AssistantSettings().isEnabled else { return nil }
        return ContextMenuItem((areShown ? L.assistant.chatHide : L.assistant.chatShow) + "  ⇧⌘D", handler: toggle, itemImage: (areShown ? MenuAnimation.menu_hide : MenuAnimation.menu_show).value)
    }

    public static let chatTexts = AssistantChatTexts(media: { media in
        let kind: String
        switch media.kind {
        case .photo: return L.assistant.archivePhotoNotSaved
        case .video: kind = L.chat.listVideo
        case .roundVideo: kind = L.chat.listInstantVideo
        case .voice: kind = L.chat.listVoice
        case .music: kind = L.peerMedia.music
        case .gif: kind = L.chat.listGIF
        case .sticker: kind = L.customAvatar.titleSticker
        case .file: kind = L.inputAttach.popoverFile
        case .contact: kind = L.chat.listContact
        case .location: kind = L.chat.listMap
        case .poll: kind = L.inputAttach.popoverPoll
        case .checklist: kind = L.newTodo.sectionChecklist
        case .story: kind = L.chatList.story
        case .other: kind = L.peerMedia.media
        }
        return L.assistant.chatNotSaved(media.name.map { "\(kind) \($0)" } ?? kind)
    }, mark: { deletion in
        let date = Date(timeIntervalSince1970: TimeInterval(deletion.noticedAt))
        let isToday = Calendar.current.isDateInToday(date)
        let clock = AssistantLoomScreens.time.string(from: date)
        let time = isToday ? clock : "\(AssistantLoomScreens.day(date, "dMMM")), \(clock)"
        if deletion.wasFoundMissing {
            return AssistantMarkAttribute(title: isToday ? L.assistant.chatMissingToday(time) : L.assistant.chatMissingEarlier(time), badge: L.assistant.chatMissing(time))
        }
        return AssistantMarkAttribute(title: isToday ? L.assistant.chatDeletedToday(time) : L.assistant.chatDeletedEarlier(time), badge: L.assistant.chatDeleted(time))
    })

    static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("jmm")
        return formatter
    }()

    private static let dayFormatters = Atomic<[String: DateFormatter]>(value: [:])

    static func day(_ date: Date, _ template: String = "dMMMM") -> String {
        return formatter(template).string(from: date)
    }

    static func formatter(_ template: String) -> DateFormatter {
        let language = appCurrentLanguage.languageCode
        let name = language + template
        if let formatter = dayFormatters.with({ $0[name] }) { return formatter }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.setLocalizedDateFormatFromTemplate(template)
        _ = dayFormatters.modify { $0.merging([name: formatter]) { $1 } }
        return formatter
    }

    public static func menuItem(_ context: any AccountContextProtocol, chat: PeerId?) -> ContextMenuItem? {
        guard AssistantSettings().isEnabled, chat?.namespace != Namespaces.Peer.SecretChat, chat != context.peerId else { return nil }
        return ContextMenuItem(L.assistant.archiveTitle, handler: { [weak context] in
            guard let context else { return }
            LoomScreens.open(archive, context: context, state: ["chat": .string(chat.map { "\($0.toInt64())" } ?? "")], presentation: .push)
        }, itemImage: MenuAnimation.menu_edited.value)
    }
}
