import AppKit
import AssistantKit
import HiddenChatHooks
import InputDataUI
import LoomCore
import LoomTelegram
import Postbox
import SelectPeersUI
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TelegramMediaImages
import TGUIKit

enum AssistantArchiveLoomLibrary {
    static func make(context: any AccountContextProtocol, hooks: AssistantUIHooks) -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.library("assistantArchive")])
        let weakContext = WeakContext(context)
        let account = context.peerId.toInt64()
        let feed = ArchiveFeed(changes: hooks.changes(context), access: combineLatest(hooks.access(context), hooks.isLocked()) |> map { $1 }, load: { [weak context] request in
            context.map { hooks.page($0, request) } ?? .complete()
        })
        libraries.implementSource("assistantArchive.records") { args, _, update in
            let texts = args.map(\.text)
            let request = ArchiveRequest(chat: Int64(texts[2]), kind: .init(rawValue: texts[0]) ?? .all, query: texts[1])
            return feed.show(request, update)
        }
        libraries.implementSource("assistantArchive.versions") { [weak context] args, _, update in
            guard let context, args.count == 2, let chat = Int64(args[0].text), let message = args[1].asInt else { return {} }
            let disposable = hooks.versions(context, chat, Int32(clamping: message)).start(next: { entries in
                update(.record(["ready": .bool(true), "rows": .list(entries.map(row))]))
            })
            return { disposable.dispose() }
        }
        libraries.implementAction("assistantArchive.loadMore") { _, _ in feed.loadMore() }
        libraries.implementSource("assistantArchive.pauses") { _, _, update in
            let disposable = hooks.pauses().start(next: { pauses in
                update(.list(pauses.map { .record(["began": .int(Int($0.began)), "ended": .int(Int($0.ended))]) }))
            })
            return { disposable.dispose() }
        }
        libraries.implementAction("assistantArchive.setImportant") { args, _ in
            guard args.count == 2, let version = args[0].asInt else { return }
            feed.setImportant(args[1].isTruthy, version: Int64(version))
            hooks.setImportant(args[1].isTruthy, Int64(version))
        }
        libraries.implementAction("assistantArchive.openChat") { [weak context] args, _ in
            guard let context, let chat = args.first?.text, let id = Int64(chat), args.count == 3, let message = args[1].asInt, let sentAt = args[2].asInt else { return }
            hooks.openChat(context, .init(account: account, chat: id, message: Int32(clamping: message)), Int32(clamping: sentAt))
        }
        let state = Promise<AssistantArchiveState>()
        state.set(hooks.state())
        libraries.implementSource("assistantArchive.isSaved") { [weak context] args, _, update in
            guard let context, let chat = args.first.flatMap({ Int64($0.text) }) else {
                update(.bool(true))
                return {}
            }
            let disposable = (hooks.isSaved(context, PeerId(chat)) |> deliverOnMainQueue).start(next: { update(.bool($0)) })
            return { disposable.dispose() }
        }
        libraries.implementSource("assistantArchive.settings") { [weak context] _, _, update in
            guard let context else { return {} }
            let disposable = (combineLatest(state.get(), hooks.panel.counts(), hooks.excluded(context)) |> deliverOnMainQueue).start(next: { state, counts, excluded in
                let preferences = state.preferences
                let rules = preferences.rules
                update(.record([
                    "ready": .bool(true),
                    "isOn": .bool(preferences.isOn),
                    "keepDays": .int(preferences.keepDays),
                    "keepChoices": .list(ArchivePreferences.keepChoices.map { .int($0) }),
                    "chosen": preferences.chosenChats(account: account).map { .int(Set($0.map { PeerId($0) }).subtracting(hiddenChats(context)).count) } ?? .null,
                    "excluded": .int(excluded.count),
                    "hasFile": .bool(state.hasFile),
                    "hasUnreadableFile": .bool(state.hasUnreadableFile),
                    "rules": .list(RiskRule.allCases.map { .record(["name": .string($0.rawValue), "on": .bool(rules.contains($0))]) }),
                    "hasPanel": .bool(preferences.hasPanel),
                    "shown": .int(counts.shown),
                    "helped": .int(counts.helped),
                    "falseAlarms": .int(counts.falseAlarms),
                ]))
            })
            return { disposable.dispose() }
        }
        func apply(_ change: ArchivePreferenceChange, _ navigation: NavigationViewController?) {
            guard let context = weakContext.value else { return }
            Self.apply(change, context, hooks, navigation)
        }
        func pick(_ title: String, selected: Set<PeerId>, _ completion: @escaping (any AccountContextProtocol, [PeerId]) -> Void) {
            guard let context = weakContext.value else { return }
            let everyChat = SelectChatsBehavior(settings: [.contacts, .groups, .bots], excludePeerIds: [context.peerId] + hiddenChats(context))
            let picked = selectModalPeers(window: context.window, context: context, title: title, behavior: everyChat, selectedPeerIds: selected)
            _ = (picked |> deliverOnMainQueue).start(next: { chats in
                if let context = weakContext.value { completion(context, chats) }
            })
        }
        libraries.implementAction("assistantArchive.change") { [weak context] args, call in
            let navigation = (call.origin as? NSView).flatMap { LoomScreenController.owner(of: $0) }?.navigationController ?? context?.bindings.rootNavigation()
            switch args.first?.text {
            case "on": apply(.turnOn, navigation)
            case "off": apply(.turnOff, navigation)
            case "keepDays":
                guard args.count == 2, let days = args[1].asInt else { return }
                apply(.keepDays(days), navigation)
            case "rule":
                guard args.count == 2, case let .list(choice) = args[1], choice.count == 2, let rule = RiskRule(rawValue: choice[0].text) else { return }
                apply(.useRule(rule, choice[1].isTruthy), navigation)
            case "panel":
                guard args.count == 2 else { return }
                apply(.showPanel(args[1].isTruthy), navigation)
            case "allChats": apply(.saveAllChats(account: account), navigation)
            case "deleteEverything": apply(.deleteEverything, navigation)
            case "chooseChats":
                _ = (state.get() |> take(1) |> deliverOnMainQueue).start(next: { state in
                    guard let context = weakContext.value else { return }
                    let hidden = hiddenChats(context)
                    let chosen = Set((state.preferences.chosenChats(account: account) ?? []).map { PeerId($0) })
                    pick(L.assistant.settingsChooseChats, selected: chosen.subtracting(hidden)) { context, chats in
                        _ = (hooks.contents(context, chats) |> take(1) |> deliverOnMainQueue).start(next: { found in
                            apply(.saveOnly(Set(chats).union(chosen.intersection(hidden)).map { $0.toInt64() }, account: account, formerly: found.flatMap(\.numbers.all)), navigation)
                        })
                    }
                })
            case "chooseExcluded":
                guard let context else { return }
                _ = (hooks.excluded(context) |> take(1) |> deliverOnMainQueue).start(next: { excluded in
                    pick(L.assistant.settingsExcludeChats, selected: Set(excluded.map { PeerId($0.chat) })) { context, chats in
                        let change = ArchiveChatNumbers.compare(excluded, with: Set(chats.map { $0.toInt64() }))
                        exclude(Set(change.added.map { PeerId($0) }), saveAgain: change.removed, context, hooks, navigation)
                    }
                })
            default: break
            }
        }
        implementPanel(libraries, context: context, hooks: hooks)
        return libraries
    }

    private final class WeakContext {
        weak var value: (any AccountContextProtocol)?

        init(_ value: any AccountContextProtocol) {
            self.value = value
        }
    }

    private static func hiddenChats(_ context: any AccountContextProtocol) -> Set<PeerId> {
        let visibility = FeatureHiddenChatsHooks.context(for: context.account).current
        return visibility.hiddenPeerIds.union(visibility.privatePeerIds ?? [])
    }

    static func apply(_ change: ArchivePreferenceChange, _ context: any AccountContextProtocol, _ hooks: AssistantUIHooks, _ navigation: NavigationViewController?) {
        _ = (hooks.state() |> take(1) |> deliverOnMainQueue).start(next: { [weak context] state in
            guard change.weakens(state.preferences) else {
                hooks.change(change)
                return
            }
            guard let context, let navigation else { return }
            hooks.confirm(context, navigation, L.assistant.settingsTouchIdReason) { hooks.change(change) }
        })
    }

    static func exclude(_ chats: Set<PeerId>, saveAgain: [ArchiveChatNumbers] = [], _ context: any AccountContextProtocol, _ hooks: AssistantUIHooks, _ navigation: NavigationViewController?) {
        guard !chats.isEmpty || !saveAgain.isEmpty else { return }
        _ = (hooks.contents(context, Array(chats)) |> take(1) |> deliverOnMainQueue).start(next: { [weak context] found in
            guard let context else { return }
            let change = { [weak context] (isAtOnce: Bool) in
                guard let context else { return }
                apply(.changeExclusions(add: found.map(\.numbers), remove: saveAgain.flatMap(\.all), account: context.peerId.toInt64(), at: isAtOnce ? ArchiveExclusion.atOnce : nil), context, hooks, navigation)
            }
            guard found.contains(where: { $0.contents.records > 0 }) else { return change(false) }
            AssistantLoomScreens.askBeforeExcluding(context, found, change)
        })
    }

    static func row(_ entry: ArchiveEntry) -> Value {
        let message = entry.event.message
        let kind: String
        var after: ArchiveEvent.Content?
        switch entry.outcome {
        case .deleted: kind = "deleted"
        case .missing: kind = "missing"
        case .gone: kind = "gone"
        case let .edited(content):
            kind = "edited"
            after = content
        }
        let parts = after.map { ArchiveDiff.compare(message.text, $0.text) } ?? (before: [.init(message.text, isChanged: false)], after: [])
        return .record([
            "id": .int(Int(entry.event.position.version)),
            "chat": .string("\(message.id.chat)"),
            "message": .int(Int(message.id.message)),
            "title": .string(message.chatTitle),
            "author": .string(message.authorName),
            "incoming": .bool(message.isIncoming),
            "sentAt": .int(Int(message.sentAt)),
            "at": .int(Int(entry.event.position.noticedAt)),
            "kind": .string(kind),
            "before": side(parts.before, message.media),
            "after": side(parts.after, after?.media ?? []),
            "important": .bool(entry.event.isImportant),
        ])
    }

    private static func side(_ parts: [ArchiveDiff.Part], _ media: [ArchivedMedia]) -> Value {
        return .record([
            "parts": .list(parts.filter { !$0.text.isEmpty }.map { .record(["text": .string($0.text), "changed": .bool($0.isChanged)]) }),
            "media": .list(media.map { item in
                .record([
                    "kind": .string(item.kind.rawValue),
                    "name": .string(item.name ?? ""),
                    "id": .string(item.id ?? ""),
                    "image": .string(item.photo.map(pictureName) ?? ""),
                    "width": .int(item.photo?.width ?? 0),
                    "height": .int(item.photo?.height ?? 0),
                    "small": .bool(item.photo?.isSmall == true),
                ])
            }),
        ])
    }

    static func pictureName(_ photo: ArchivedPhoto) -> String {
        return LoomMediaImages.name(photo.isSmall ? AssistantLoomScreens.smallPicture + photo.file : photo.file)
    }

    static func pictures(_ context: any AccountContextProtocol, _ hooks: AssistantUIHooks) -> LoomMediaImages {
        let media = TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: 0), representations: [], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
        return LoomMediaImages(fallback: (context as? LoomUIContextProviding)?.loomImages, itemForKey: { [weak context] name in
            context.map { context in
                .init(media: media, dimensions: nil, usesSharedCache: false, signal: { scale in hooks.picture(context, name, scale) })
            }
        })
    }
}

private final class ArchiveFeed {
    private static let pageSize = 100

    private let queue = Queue(name: "ArchiveFeed", qos: .userInitiated)
    private let changes: Signal<Void, NoError>
    private let access: Signal<Bool, NoError>
    private let load: (ArchiveRequest) -> Signal<ArchivePage, NoError>
    private var request = ArchiveRequest()
    private var page = ArchivePage()
    private var rows = [Value]()
    private var send: (Value) -> Void = { _ in }
    private var showing = 0
    private var isLoadingNewest = false
    private var isLoadingMore = false
    private var revision = 0
    private var isLocked = false
    private let watching = MetaDisposable()
    private let loading = MetaDisposable()

    init(changes: Signal<Void, NoError>, access: Signal<Bool, NoError>, load: @escaping (ArchiveRequest) -> Signal<ArchivePage, NoError>) {
        self.changes = changes
        self.access = access
        self.load = load
    }

    func show(_ request: ArchiveRequest, _ send: @escaping (Value) -> Void) -> () -> Void {
        queue.async {
            self.showing += 1
            self.request = request
            self.loading.set(nil)
            self.page = ArchivePage()
            self.send = send
            self.isLocked = true
            let events = DisposableSet()
            events.add((self.access |> inOrder(on: self.queue)).start(next: { [weak self] isLocked in
                self?.isLocked = isLocked
                self?.reload()
            }))
            events.add((self.changes |> inOrder(on: self.queue)).start(next: { [weak self] in self?.refresh() }))
            self.watching.set(events)
        }
        return {
            self.queue.async {
                self.showing -= 1
                guard self.showing == 0 else { return }
                self.watching.set(nil)
                self.loading.set(nil)
                self.page = ArchivePage()
                self.rows = []
                self.send = { _ in }
            }
        }
    }

    func loadMore() {
        queue.async {
            guard self.page.next != nil, !self.isLoadingNewest, !self.isLoadingMore, !self.isLocked else { return }
            self.isLoadingMore = true
            self.request.after = self.page.next
            self.request.count = Self.pageSize
            self.loading.set((self.load(self.request) |> inOrder(on: self.queue)).start(next: { [weak self] page in
                guard let self else { return }
                self.isLoadingMore = false
                self.page.entries += page.entries
                self.page.next = page.next
                self.rows += page.entries.map(AssistantArchiveLoomLibrary.row)
                self.deliver()
            }))
        }
    }

    func setImportant(_ isImportant: Bool, version: Int64) {
        queue.async {
            guard let index = self.page.entries.firstIndex(where: { $0.event.position.version == version }) else { return }
            self.page.entries[index].event.isImportant = isImportant
            self.rows[index] = AssistantArchiveLoomLibrary.row(self.page.entries[index])
            self.deliver()
        }
    }

    private func reload() {
        page = ArchivePage()
        rows = []
        guard isLocked else {
            loadNewest()
            return
        }
        loading.set(nil)
        isLoadingNewest = false
        isLoadingMore = false
        deliver()
    }

    private func refresh() {
        if !isLocked { loadNewest() }
    }

    private func loadNewest() {
        isLoadingNewest = true
        isLoadingMore = false
        request.after = nil
        request.count = Self.pageSize
        loading.set((load(request) |> inOrder(on: queue)).start(next: { [weak self] newest in
            guard let self else { return }
            self.isLoadingNewest = false
            let kept = self.page.renew(with: newest)
            self.rows = newest.entries.map(AssistantArchiveLoomLibrary.row) + kept.map { self.rows[$0] }
            self.deliver()
        }))
    }

    private func deliver() {
        revision += 1
        send(.record(["ready": .bool(true), "rows": .list(rows), "hasMore": .bool(page.next != nil), "revision": .int(revision)]))
    }
}
