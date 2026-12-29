import AssistantKit
import Postbox
import TelegramCore

struct ArchiveBatch {
    let account: PeerId
    let change: AssistantMessageHook.Change
    let messages: [Message]
    let spentInTransaction: Double

    struct Item {
        let candidate: ArchiveCandidate
        let chat: PeerId
        let linkedChat: PeerId?

        func checked(_ rules: ArchiveChatRules?, hiddenChats: Set<PeerId>) -> ArchiveCandidate {
            var candidate = candidate
            candidate.isInAutoDeleteChat = rules?.deletesMessages == true
            candidate.isCopyProtected = candidate.isCopyProtected || rules?.protectsMessages == true
            candidate.areChatSettingsUnknown = rules?.isKnown != true
            candidate.isInHiddenChat = [chat, linkedChat, rules?.linkedChat].contains { $0.map(hiddenChats.contains) == true }
            return candidate
        }
    }
}

struct ArchiveChatRules {
    var deletesMessages = false
    var protectsMessages = false
    var linkedChat: PeerId?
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
                    text: archiveText(message.text, message.attributes) { $0.fullInstantPage ?? $0.instantPage },
                    media: message.effectiveMedia.compactMap(\.archived)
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
