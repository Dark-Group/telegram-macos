import BasicAlerts
import HiddenChats
import InputDataUI
import LocalAnimations
import LoomCore
import LoomTelegram
import Postbox
import SelectPeersUI
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TGUIKit

public enum QuietChatsScreen {
    static let id = "assistant.quiet"

    private typealias Chat = (id: PeerId, name: String)

    static func register() {
        QuietChats.newMessages = { L.assistant.quietNew }
        LoomScreenRegistry.register(id, bundle: .module) { context, _ in
            let libraries = LoomLibraries([LoomTelegramLibraries.quietChats])
            libraries.implementSource("quietChats.state") { [weak context] _, _, update in
                guard let context else { return {} }
                let disposable = (state(context) |> deliverOnMainQueue).start(next: { isOn, reads, silent, archiveTab in
                    let rows = { (chats: [Chat]) in Value.list(chats.map { .record(["id": .string("\($0.id.toInt64())"), "name": .string($0.name)]) }) }
                    update(.record(["ready": .bool(true), "isOn": .bool(isOn), "reads": rows(reads), "silent": rows(silent), "archiveTab": .bool(archiveTab)]))
                })
                return { disposable.dispose() }
            }
            libraries.implementAction("quietChats.change") { [weak context] args, _ in
                guard let context else { return }
                switch args.first?.text {
                case "on": QuietChats.change { $0.isOn = true }
                case "off": QuietChats.change { $0.isOn = false }
                case "tabArchive": QuietChats.change { $0.showsArchiveTab = true }
                case "listArchive": QuietChats.change { $0.showsArchiveTab = false }
                case "remove": if args.count > 1, let chat = Int64(args[1].text) { set([PeerId(chat)], to: nil, context) }
                case "choose": if args.count > 1 { pick(args[1].text == "reads" ? .readsItself : .showsNothing, context) }
                default: break
                }
            }
            return libraries
        }
    }

    private static func state(_ context: any AccountContextProtocol) -> Signal<(isOn: Bool, reads: [Chat], silent: [Chat], archiveTab: Bool), NoError> {
        let account = context.account
        return combineLatest(QuietChats.settings, HiddenChatsContext.context(for: account).visibility) |> mapToSignal { settings, visibility in
            account.postbox.transaction { transaction in
                let chats = { (level: QuietChats.Level) -> [Chat] in
                    settings.chosen(of: account.peerId.toInt64(), level).map { PeerId($0) }.filter(visibility.allowsActivity).compactMap { chat in transaction.getPeer(chat).map { (chat, $0.debugDisplayTitle) } }
                }
                return (settings.isOn, chats(.readsItself), chats(.showsNothing), settings.showsArchiveTab)
            }
        }
    }

    private static func set(_ chats: [PeerId], to level: QuietChats.Level?, _ context: any AccountContextProtocol) {
        let account = context.account.peerId.toInt64()
        QuietChats.change { $0.set(chats.map { $0.toInt64() }, to: level, account: account) }
    }

    private static func pick(_ level: QuietChats.Level, _ context: any AccountContextProtocol) {
        let visibility = HiddenChatsContext.context(for: context.account).current
        let chosen = Set(QuietChats.current.chosen(of: context.account.peerId.toInt64(), level).map { PeerId($0) }.filter(visibility.allowsActivity))
        let hidden = visibility.hiddenPeerIds.subtracting(visibility.privatePeerIds ?? [])
        let behavior = SelectChatsBehavior(settings: level == .readsItself ? [.groups, .channels, .bots] : [.contacts, .groups, .channels, .bots], excludePeerIds: [context.peerId] + hidden)
        let title = level == .readsItself ? L.assistant.quietReads : L.assistant.quietSilent
        _ = (selectModalPeers(window: context.window, context: context, title: title, behavior: behavior, selectedPeerIds: chosen) |> deliverOnMainQueue).start(next: { [weak context] picked in
            guard let context else { return }
            set(Array(chosen.subtracting(picked)), to: nil, context)
            choose(picked.filter { !chosen.contains($0) }, level, context) {}
        })
    }

    private static func choose(_ chats: [PeerId], _ level: QuietChats.Level, _ context: any AccountContextProtocol, _ done: @escaping () -> Void) {
        let account = context.account.peerId
        let most = Int((context.appConfiguration.data?["chat_read_mark_size_threshold"] as? Double) ?? 100)
        let found = context.account.postbox.transaction { transaction -> (chats: [PeerId], hasSmall: Bool) in
            let peers = chats.compactMap(transaction.getPeer).filter { QuietChats.levels(for: $0, account: account).contains(level) }
            return (peers.map(\.id), peers.contains { showsReaders($0, transaction.getPeerCachedData(peerId: $0.id), most) })
        }
        _ = (combineLatest(found, QuietChats.settings |> take(1)) |> deliverOnMainQueue).start(next: { [weak context] found, settings in
            guard let context, !found.chats.isEmpty else { return }
            let change = { [weak context] in
                guard let context else { return }
                set(found.chats, to: level, context)
                done()
            }
            let isReading = level == .readsItself
            let first = settings.hasChats(level) ? nil : isReading ? L.assistant.quietFirstReadsInfo : L.assistant.quietFirstSilentInfo
            let info = [first, isReading && found.hasSmall ? L.assistant.quietSmall("\(most)") : nil].compactMap { $0 }
            guard !info.isEmpty else { return change() }
            verifyAlert_button(for: context.window, header: isReading ? L.assistant.quietFirstReadsTitle : L.assistant.quietFirstSilentTitle, information: info.joined(separator: "\n\n"), ok: L.assistant.quietOK, successHandler: { _ in change() })
        })
    }

    private static func showsReaders(_ peer: Peer, _ data: CachedPeerData?, _ most: Int) -> Bool {
        if let group = peer as? TelegramGroup { return group.participantCount <= most }
        guard let channel = peer as? TelegramChannel, case .group = channel.info else { return false }
        return (data as? CachedChannelData)?.participantsSummary.memberCount.map { Int($0) <= most } ?? true
    }

    public static func chatItem(_ context: any AccountContextProtocol, _ chat: PeerId) -> ContextMenuItem? {
        let account = context.account.peerId, settings = QuietChats.current
        guard settings.isOn, chat != account, !chat.isTelegramNotifications, !chat.isRepliesOrVerificationCodes else { return nil }
        let level = settings.level(of: chat.toInt64(), account: account.toInt64())
        let item = ContextMenuItem(L.assistant.quietChat, itemImage: MenuAnimation.menu_mute.value)
        let submenu = ContextMenu()
        submenu.asyncItemsProvider = { [weak context] show in
            guard let context else {
                show([])
                return EmptyDisposable
            }
            return (context.account.postbox.transaction { $0.getPeer(chat) } |> deliverOnMainQueue).start(next: { [weak context] peer in
                let choices: [(QuietChats.Level?, String, String)] = [(nil, L.assistant.quietLevelOff, ""), (.readsItself, L.assistant.quietLevelReads, L.assistant.quietDoneReads), (.showsNothing, L.assistant.quietLevelSilent, L.assistant.quietDoneSilent)]
                let levels = peer.map { QuietChats.levels(for: $0, account: account) } ?? []
                show(choices.filter { choice in choice.0.map(levels.contains) ?? true }.map { choice, title, done in
                    ContextMenuItem(title, handler: { [weak context] in
                        guard let context, choice != level else { return }
                        guard let choice else { return set([chat], to: nil, context) }
                        choose([chat], choice, context) { [weak context] in
                            if let context { showModalText(for: context.window, text: done) }
                        }
                    }, state: choice == level ? .on : nil)
                })
            })
        }
        item.submenu = submenu
        return item
    }

    public static func headerItem(_ context: any AccountContextProtocol) -> ContextMenuItem? {
        guard QuietReader.hasUnread(context.account.peerId) else { return nil }
        return ContextMenuItem(L.assistant.quietReadAll, handler: { [weak context] in
            guard let context else { return }
            _ = (QuietReader.readAll(context.account) |> deliverOnMainQueue).start(next: { [weak context] held in
                guard let context else { return }
                showModalText(for: context.window, text: held == 0 ? L.assistant.quietReadAllDone : L.assistant.quietReadAllHeld("\(held)"))
            })
        }, itemImage: MenuAnimation.menu_folder_read.value)
    }
}
