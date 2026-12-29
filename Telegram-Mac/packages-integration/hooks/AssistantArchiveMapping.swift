import AssistantKit
import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore

struct ArchiveSettings: Codable, Equatable {
    static let key = applicationSpecificPreferencesKey(1002)

    var databaseKey: Data
    var keepDays: Int32
    var choices: [ArchivePreferences.Choice]?

    enum CodingKeys: String, CodingKey {
        case databaseKey = "k"
        case keepDays = "d"
        case choices = "c"
    }

    mutating func apply(_ preferences: ArchivePreferences) {
        keepDays = Int32(preferences.keepDays)
        choices = preferences.choices
    }

    static func load(_ accountManager: AccountManager<TelegramAccountManagerTypes>) -> Signal<ArchiveSettings?, NoError> {
        return accountManager.transaction(read)
    }

    static func update(_ accountManager: AccountManager<TelegramAccountManagerTypes>, _ change: @escaping (inout ArchiveSettings) -> Void) -> Signal<ArchiveSettings?, NoError> {
        return accountManager.transaction { transaction in
            guard var settings = read(transaction) else { return nil }
            change(&settings)
            transaction.updateSharedData(key, { _ in PreferencesEntry(settings) })
            return settings
        }
    }

    private static func read(_ transaction: AccountManagerModifier<TelegramAccountManagerTypes>) -> ArchiveSettings? {
        if let entry = transaction.getSharedData(key) { return entry.get(ArchiveSettings.self) }
        let settings = ArchiveSettings(databaseKey: ArchiveStore.makeKey(), keepDays: 365)
        transaction.updateSharedData(key, { _ in PreferencesEntry(settings) })
        return settings
    }
}

struct ArchiveBatch {
    let account: PeerId
    let change: AssistantMessageHook.Change
    let messages: [Message]
    let spentInTransaction: Double

    struct Item {
        let candidate: ArchiveCandidate
        let chat: PeerId
        let linkedChat: PeerId?

        func checked(_ rules: ArchiveChatRules?, hiddenChats: Set<PeerId>, choices: [ArchivePreferences.Choice] = []) -> ArchiveCandidate {
            var candidate = candidate
            let message = candidate.message.id
            candidate.isInAutoDeleteChat = rules?.deletesMessages == true
            candidate.isCopyProtected = candidate.isCopyProtected || rules?.protectsMessages == true
            candidate.areChatSettingsUnknown = rules?.isKnown != true
            candidate.isInHiddenChat = [chat, linkedChat, rules?.linkedChat].contains { $0.map(hiddenChats.contains) == true }
            let preferences = ArchivePreferences(isOn: true, choices: choices)
            candidate.isChatNotChosen = ![message.chat, rules?.migratedFrom?.toInt64()].contains { $0.map { preferences.saves(account: message.account, chat: $0) } == true }
            return candidate
        }
    }
}

struct ArchiveChatRules {
    var deletesMessages = false
    var protectsMessages = false
    var linkedChat: PeerId?
    var migratedFrom: PeerId?
    var isKnown = false

    init(_ data: CachedPeerData?) {
        switch data {
        case let data as CachedUserData:
            deletesMessages = Self.deletes(data.autoremoveTimeout) == true
            protectsMessages = data.flags.contains(.copyProtectionEnabled) || data.flags.contains(.myCopyProtectionEnabled)
            if case .known = data.personalPhoto { isKnown = true }
        case let data as CachedGroupData:
            deletesMessages = Self.deletes(data.autoremoveTimeout) == true
            isKnown = Self.deletes(data.autoremoveTimeout) != nil
        case let data as CachedChannelData:
            deletesMessages = Self.deletes(data.autoremoveTimeout) == true
            migratedFrom = data.migrationReference?.maxMessageId.peerId
            if case let .known(linked) = data.linkedDiscussionPeerId {
                linkedChat = linked
                isKnown = Self.deletes(data.autoremoveTimeout) != nil
            }
        default:
            break
        }
    }

    private static func deletes(_ timeout: CachedPeerAutoremoveTimeout) -> Bool? {
        guard case let .known(value) = timeout else { return nil }
        return (value?.effectiveValue ?? 0) > 0
    }
}

struct ArchiveCheck {
    private struct Chat {
        var isProtected: Bool
        var related: [PeerId]
    }

    private let chats: [Int64: Chat]
    private let stored: [ArchivedMessage.ID: Message]

    init(_ transaction: Transaction, _ events: [ArchiveEvent]) {
        chats = Dictionary(uniqueKeysWithValues: Set(events.map(\.message.id.chat)).map { id in
            let chat = PeerId(id)
            let peer = transaction.getPeer(chat)
            let rules = ArchiveChatRules(transaction.getPeerCachedData(peerId: chat))
            return (id, Chat(isProtected: rules.protectsMessages || peer?.isCopyProtectionEnabled == true, related: [chat, peer?.associatedPeerId, rules.linkedChat].compactMap { $0 }))
        })
        var stored = [ArchivedMessage.ID: Message]()
        for id in Set(events.map(\.message.id)) {
            stored[id] = transaction.getMessage(MessageId(peerId: PeerId(id.chat), namespace: Namespaces.Message.Cloud, id: id.message))
        }
        self.stored = stored
    }

    func entries(_ events: [ArchiveEvent], hiddenChats: Set<PeerId>) -> [ArchiveEntry] {
        return events.compactMap { event in
            guard let chat = chats[event.message.id.chat], !chat.isProtected, hiddenChats.isDisjoint(with: chat.related) else { return nil }
            let message = stored[event.message.id]
            guard message?.isCopyProtected() != true else { return nil }
            return event.outcome(stored: message.map(\.archivedContent)).map { ArchiveEntry(event: event, outcome: $0) }
        }
    }
}

func archivePage(_ request: ArchiveRequest, step: Int = 200, found: [ArchiveEntry] = [], read: @escaping (ArchiveEvent.Position?, Int) -> Signal<[ArchiveEvent], NoError>, check: @escaping ([ArchiveEvent]) -> Signal<[ArchiveEntry], NoError>) -> Signal<ArchivePage, NoError> {
    let search = ArchiveSearch(request.query)
    return read(request.after, step) |> mapToSignal { events in
        let matching = events.filter(search.matches)
        let entries = matching.isEmpty ? .single([]) : check(matching)
        return entries |> mapToSignal { entries in
            let found = found + entries.filter(request.includes)
            guard events.count == step, let last = events.last else { return .single(ArchivePage(entries: found)) }
            guard found.count < request.count else { return .single(ArchivePage(entries: found, next: last.position)) }
            var rest = request
            rest.after = last.position
            return archivePage(rest, step: step, found: found, read: read, check: check)
        }
    }
}

extension AssistantMessageHook.Change {
    var kind: ArchiveChange {
        switch self {
        case .deleted: return .deleted
        case .missing: return .missing
        case .edited: return .edited
        }
    }
}

extension ArchiveBatch {
    func candidates() -> [Item] {
        var replacement: ArchiveCandidate.Content?
        if case let .edited(updated) = change {
            replacement = .init(text: archiveText(updated.text, updated.attributes) { $0.instantPage }, mediaIds: archiveMedia(updated.media, updated.attributes).compactMap(\.archiveId) + archiveCutMark(updated.attributes))
        }
        return messages.map { message in
            let chat = message.id.peerId
            let archived = message.archivedContent
            var candidate = ArchiveCandidate(
                message: ArchivedMessage(
                    id: .init(account: account.toInt64(), chat: chat.toInt64(), message: message.id.id),
                    thread: message.threadId,
                    album: message.groupingKey,
                    author: message.author?.id.toInt64(),
                    authorName: message.author?.debugDisplayTitle ?? "",
                    chatTitle: message.peers[chat]?.debugDisplayTitle ?? "",
                    isIncoming: message.flags.contains(.Incoming),
                    sentAt: message.timestamp,
                    editedAt: message.attributes.lazy.compactMap { $0 as? EditedMessageAttribute }.first?.date,
                    text: archived.text,
                    media: archived.media
                ),
                chat: message.archiveChat(account: account),
                content: .init(text: archiveText(message.text, message.attributes) { $0.instantPage }, mediaIds: message.effectiveMedia.compactMap(\.archiveId) + archiveCutMark(message.attributes)),
                replacement: replacement
            )
            candidate.isRegular = message.id.namespace == Namespaces.Message.Cloud
            candidate.isService = message.media.contains { $0 is TelegramMediaAction }
            candidate.isExpiring = message.isSelfExpiring || message.media.contains { $0 is TelegramMediaExpiredContent }
            candidate.isCopyProtected = message.isCopyProtected()
            return Item(candidate: candidate, chat: chat, linkedChat: message.peers[chat]?.associatedPeerId)
        }
    }
}

extension Message {
    var archivedContent: ArchiveEvent.Content {
        return .init(text: archiveText(text, attributes) { $0.fullInstantPage ?? $0.instantPage }, media: effectiveMedia.compactMap(\.archived))
    }
}

private func archiveText(_ text: String, _ attributes: [MessageAttribute], page: (RichTextMessageAttribute) -> InstantPage) -> String {
    guard text.isEmpty, let rich = attributes.lazy.compactMap({ $0 as? RichTextMessageAttribute }).first else { return text }
    return richReplyQuoteFlatText(page(rich).quotableNodes)
}

private func archiveCutMark(_ attributes: [MessageAttribute]) -> [String] {
    let isCut = attributes.contains { ($0 as? RichTextMessageAttribute)?.instantPage.isComplete == false }
    guard isCut, let edit = attributes.lazy.compactMap({ $0 as? EditedMessageAttribute }).first, !edit.isHidden else { return [] }
    return ["edited \(edit.date)"]
}

private func archiveMedia(_ media: [Media], _ attributes: [MessageAttribute]) -> [Media] {
    guard media.isEmpty, let rich = attributes.lazy.compactMap({ $0 as? RichTextMessageAttribute }).first else { return media }
    return rich.instantPage.allMedia()
}

private extension Message {
    var isCopyOfChannelPost: Bool {
        guard let author = author as? TelegramChannel, case .broadcast = author.info else { return false }
        return forwardInfo?.source?.id == author.id || forwardInfo?.author?.id == author.id
    }

    func archiveChat(account: PeerId) -> ArchiveCandidate.Chat {
        if id.peerId == account { return .savedMessages }
        switch id.peerId.namespace {
        case Namespaces.Peer.SecretChat: return .secret
        case Namespaces.Peer.CloudUser: return .person
        case Namespaces.Peer.CloudGroup: return .group
        default:
            guard let channel = peers[id.peerId] as? TelegramChannel else { return .unknown }
            if case .broadcast = channel.info { return .channel }
            return isCopyOfChannelPost ? .channel : .supergroup
        }
    }
}

private extension Media {
    var archived: ArchivedMedia? {
        switch self {
        case is TelegramMediaWebpage, is TelegramMediaAction: return nil
        case is TelegramMediaImage: return ArchivedMedia(kind: .photo)
        case let file as TelegramMediaFile: return file.archivedFile
        case is TelegramMediaContact: return ArchivedMedia(kind: .contact)
        case is TelegramMediaMap: return ArchivedMedia(kind: .location)
        case is TelegramMediaPoll: return ArchivedMedia(kind: .poll)
        case is TelegramMediaTodo: return ArchivedMedia(kind: .checklist)
        case is TelegramMediaStory: return ArchivedMedia(kind: .story)
        default: return ArchivedMedia(kind: .other)
        }
    }

    var archiveId: String? {
        guard let kind = archived?.kind.rawValue else { return nil }
        switch self {
        case let map as TelegramMediaMap where map.liveBroadcastingTimeout == nil: return "\(kind) \(map.latitude) \(map.longitude)"
        case let contact as TelegramMediaContact: return "\(kind) \(contact.phoneNumber) \(contact.firstName) \(contact.lastName)"
        case let list as TelegramMediaTodo: return "\(kind) \(list.text) \(list.items.map(\.text))"
        default: return id.map { "\(kind) \($0.namespace) \($0.id)" } ?? kind
        }
    }
}

private extension TelegramMediaFile {
    var archivedFile: ArchivedMedia {
        let kind: ArchivedMedia.Kind
        if isSticker || isAnimatedSticker || isVideoSticker {
            kind = .sticker
        } else if isInstantVideo {
            kind = .roundVideo
        } else if isVoice {
            kind = .voice
        } else if isAnimated {
            kind = .gif
        } else if isVideo {
            kind = .video
        } else if isMusic {
            kind = .music
        } else {
            kind = .file
        }
        return ArchivedMedia(kind: kind, name: fileName)
    }
}
