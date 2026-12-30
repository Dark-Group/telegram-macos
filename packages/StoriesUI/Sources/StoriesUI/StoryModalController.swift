import AppAnalytics
import HiddenChatHooks
import InputDataUI
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TelegramUtils
import TGUIKit

public enum StoryModalController<Context: AccountContextProtocol> {
    public static func make(context: Context, stories: StoryContentContext, initialId: StoryInitialIndex?, analyticsContext: AnalyticsContext? = nil) -> ModalViewController? {
        guard let environment = InputDataUIHooks.shared.loomEnvironment(darkAppearance) else { return nil }
        let screen = StoryViewerLoomLibrary.make(context: context, stories: stories, initialId: initialId, analyticsContext: analyticsContext)
        let closing = MetaDisposable() // ASSISTANT-HOOK
        let controller = LoomScreens.make( // ASSISTANT-HOOK
            .bundled(id: "stories.viewer", bundle: .module),
            environment: environment,
            account: context,
            state: screen.state,
            libraries: screen.libraries,
            media: screen.media,
            layers: screen.layers,
            images: screen.images,
            modal: screen.modal,
            presentation: darkAppearance,
            meta: screen.meta,
            onClose: { // ASSISTANT-HOOK
                closing.dispose()
                screen.onClose()
            }
        ) as? ModalViewController
        var isClosed = false // ASSISTANT-HOOK
        let closed = FeatureHiddenChatsHooks.context(for: context.account).closed // ASSISTANT-HOOK
        closing.set((combineLatest(stories.state, closed) |> filter { shows($0.0, storyOf: $0.1) } |> take(1) |> deliverOnMainQueue).start(next: { [weak controller] _ in // ASSISTANT-HOOK
            isClosed = true
            controller?.close()
        }))
        return isClosed ? nil : controller // ASSISTANT-HOOK
    }

    private static func shows(_ state: StoryContentContextState, storyOf chats: Set<PeerId>) -> Bool { // ASSISTANT-HOOK
        let slices: [StoryContentContextState.FocusedSlice] = [state.slice, state.previousSlice, state.nextSlice].compactMap { $0 }
        let shown: [PeerId] = slices.flatMap { [$0.peer.id, $0.item.peer?.id].compactMap { $0 } }
        return !chats.isDisjoint(with: shown)
    }

    public static func ShowStories(context: Context, isHidden: Bool, initialId: StoryInitialIndex?, singlePeer: Bool = false, analyticsContext: AnalyticsContext? = nil) {
        if let initialId, FeatureHiddenChatsHooks.holds(context, initialId.peerId, { ShowStories(context: context, isHidden: isHidden, initialId: initialId, singlePeer: singlePeer, analyticsContext: analyticsContext) }) { return initialId.setProgress?(.complete()) ?? () } // ASSISTANT-HOOK
        StoryViewerLoomLibrary.showStories(context: context, isHidden: isHidden, initialId: initialId, singlePeer: singlePeer, analyticsContext: analyticsContext, make: make)
    }

    public static func ShowSingleStory(context: Context, storyId: StoryId, initialId: StoryInitialIndex?, readGlobally: Bool = true, emptyCallback: (() -> Void)? = nil, analyticsContext: AnalyticsContext? = nil) {
        if FeatureHiddenChatsHooks.holds(context, storyId.peerId, { ShowSingleStory(context: context, storyId: storyId, initialId: initialId, readGlobally: readGlobally, emptyCallback: emptyCallback, analyticsContext: analyticsContext) }) { return } // ASSISTANT-HOOK
        StoryViewerLoomLibrary.showSingleStory(context: context, storyId: storyId, initialId: initialId, readGlobally: readGlobally, emptyCallback: emptyCallback, analyticsContext: analyticsContext, make: make)
    }

    public static func ShowListStory(context: Context, listContext: StoryListContext, peerId: PeerId, initialId: StoryInitialIndex?, analyticsContext: AnalyticsContext? = nil) {
        if FeatureHiddenChatsHooks.holds(context, initialId?.peerId ?? peerId, { ShowListStory(context: context, listContext: listContext, peerId: peerId, initialId: initialId, analyticsContext: analyticsContext) }) { return } // ASSISTANT-HOOK
        StoryViewerLoomLibrary.showListStory(context: context, listContext: listContext, peerId: peerId, initialId: initialId, analyticsContext: analyticsContext, make: make)
    }
}
