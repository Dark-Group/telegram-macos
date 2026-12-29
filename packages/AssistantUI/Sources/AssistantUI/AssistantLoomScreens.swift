import AssistantKit
import InputDataUI
import LocalAnimations
import LoomCore
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit

public enum AssistantLoomScreens {
    public static let archive = "assistant.archive"

    public static func register() {
        LoomScreenRegistry.registerScreen(archive, bundle: .module, requiresAccount: true) { _, arguments in
            guard let context = arguments.context, let hooks = AssistantUIHooks.shared else { return nil }
            let closing = MetaDisposable()
            return LoomScreenConfiguration(libraries: AssistantArchiveLoomLibrary.make(context: context, hooks: hooks), onClose: { closing.dispose() }, configure: { controller in
                closing.set((hooks.isLocked() |> filter { $0 } |> deliverOnMainQueue).start(next: { [weak controller] _ in
                    guard let controller, let navigation = controller.navigationController, navigation.controller === controller else { return }
                    navigation.back(animated: false)
                }))
            })
        }
        LoomScreenRegistry.register("assistant.settings", bundle: .module) { context, _ in
            AssistantUIHooks.shared.map { AssistantArchiveLoomLibrary.make(context: context, hooks: $0) }
        }
    }

    public static func menuItem(_ context: any AccountContextProtocol, chat: PeerId?) -> ContextMenuItem? {
        guard AssistantSettings().isEnabled, chat?.namespace != Namespaces.Peer.SecretChat, chat != context.peerId else { return nil }
        return ContextMenuItem(L.assistant.archiveTitle, handler: { [weak context] in
            guard let context else { return }
            LoomScreens.open(archive, context: context, state: ["chat": .string(chat.map { "\($0.toInt64())" } ?? "")], presentation: .push)
        }, itemImage: MenuAnimation.menu_edited.value)
    }
}
