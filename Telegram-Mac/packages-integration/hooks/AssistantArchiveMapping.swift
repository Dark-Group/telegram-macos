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
    var rulesInUse: [String]?
    var rulesNotInUse: [String]?
    var hasPanel: Bool?
    var exclusions: [ArchiveExclusion]?

    enum CodingKeys: String, CodingKey {
        case databaseKey = "k"
        case keepDays = "d"
        case choices = "c"
        case rulesInUse = "r"
        case rulesNotInUse = "o"
        case hasPanel = "p"
        case exclusions = "x"
    }

    mutating func apply(_ preferences: ArchivePreferences) {
        keepDays = Int32(preferences.keepDays)
        choices = preferences.choices
        rulesInUse = preferences.ruleChoices.filter(\.value).map(\.key.rawValue)
        rulesNotInUse = preferences.ruleChoices.filter { !$0.value }.map(\.key.rawValue)
        hasPanel = preferences.hasPanel
        exclusions = preferences.exclusions.isEmpty ? nil : preferences.exclusions
    }

    mutating func apply(_ change: ArchivePreferenceChange) {
        var changed = preferences(isOn: true)
        change.apply(to: &changed)
        apply(changed)
        if change == .deleteEverything { databaseKey = ArchiveStore.makeKey() }
    }

    func preferences(isOn: Bool) -> ArchivePreferences {
        var preferences = ArchivePreferences(isOn: isOn, keepDays: Int(keepDays), choices: choices ?? [], hasPanel: hasPanel ?? true, exclusions: exclusions ?? [])
        for rule in (rulesInUse ?? []).compactMap(RiskRule.init) { preferences.ruleChoices[rule] = true }
        for rule in (rulesNotInUse ?? []).compactMap(RiskRule.init) { preferences.ruleChoices[rule] = false }
        return preferences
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
    var knownRules: [PeerId: ArchiveChatRules] = [:]
    var spentInTransaction = 0.0
    var secured: [SecuredPhoto]?

    struct SecuredPhoto {
        let message: MessageId
        let photo: ArchiveFoundPhoto
        let link: URL
    }

    struct Item {
        let candidate: ArchiveCandidate
        let chat: PeerId
        let linkedChat: PeerId?

        func checked(_ rules: ArchiveChatRules?, hiddenChats: Set<PeerId>, choices: [ArchivePreferences.Choice] = [], exclusions: [ArchiveExclusion] = []) -> ArchiveCandidate {
            var candidate = candidate
            let message = candidate.message.id
            candidate.isInAutoDeleteChat = rules?.deletesMessages == true
            candidate.isCopyProtected = candidate.isCopyProtected || rules?.protectsMessages == true
            candidate.areChatSettingsUnknown = rules?.isKnown != true
            candidate.isInHiddenChat = [chat, linkedChat, rules?.linkedChat].contains { $0.map(hiddenChats.contains) == true }
            let preferences = ArchivePreferences(isOn: true, choices: choices, exclusions: exclusions)
            candidate.isChatNotChosen = !preferences.saves(account: message.account, chat: message.chat, formerly: rules?.migratedFrom?.toInt64())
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

extension ArchiveChatNumbers {
    init(_ transaction: Transaction, _ chat: PeerId) {
        let current = (transaction.getPeer(chat) as? TelegramGroup)?.migrationReference?.peerId ?? chat
        let formerly = ArchiveChatRules(transaction.getPeerCachedData(peerId: current)).migratedFrom ?? (current == chat ? nil : chat)
        self.init(current.toInt64(), formerly: formerly?.toInt64())
    }

    static func excluded(_ transaction: Transaction, _ exclusions: [ArchiveExclusion], hiddenChats: Set<PeerId>) -> [ArchiveChatNumbers] {
        var found = [ArchiveChatNumbers]()
        for exclusion in exclusions {
            let chat = PeerId(exclusion.chat)
            var numbers = ArchiveChatNumbers(transaction, chat)
            if numbers.formerly == nil { numbers.formerly = exclusion.formerly }
            let current = PeerId(numbers.chat)
            guard let peer = transaction.getPeer(current) else { continue }
            let related = numbers.all.map { PeerId($0) } + [peer.associatedPeerId, ArchiveChatRules(transaction.getPeerCachedData(peerId: current)).linkedChat].compactMap { $0 }
            guard hiddenChats.isDisjoint(with: related), !found.contains(where: { $0.chat == numbers.chat }) else { continue }
            found.append(numbers)
        }
        return found
    }
}

struct ArchiveCheck {
    private struct Chat {
        var isProtected: Bool
        var related: [PeerId]
    }

    private let chats: [Int64: Chat]
    private let stored: [ArchivedMessage.ID: Message]
    private let mediaBox: MediaBox?

    init(_ transaction: Transaction, _ events: [ArchiveEvent], mediaBox: MediaBox? = nil) {
        self.mediaBox = mediaBox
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
            var outcome = event.outcome(stored: message.map(\.archivedContent))
            if let message, case let .edited(content) = outcome { outcome = .edited(message.withChatPhotos(content, mediaBox)) }
            return outcome.map { ArchiveEntry(event: event, outcome: $0) }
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

struct ArchiveChatPhoto {
    let message: MessageId
    let place: Int

    var name: String { "chat_\(message.peerId.toInt64())_\(message.id)_\(place)" }

    init(message: MessageId, place: Int) {
        self.message = message
        self.place = place
    }

    init?(_ name: String) {
        let parts = name.split(separator: "_")
        guard parts.count == 4, parts[0] == "chat", let chat = Int64(parts[1]), let id = Int32(parts[2]), let place = Int(parts[3]) else { return nil }
        self.init(message: MessageId(peerId: PeerId(chat), namespace: Namespaces.Message.Cloud, id: id), place: place)
    }

    func find(_ transaction: Transaction) -> (message: Message, image: TelegramMediaImage)? {
        guard let message = transaction.getMessage(message) else { return nil }
        let media = message.effectiveMedia.filter { $0.archived != nil }
        guard media.indices.contains(place), let image = media[place] as? TelegramMediaImage else { return nil }
        return (message, image)
    }
}

private extension Message {
    func withChatPhotos(_ content: ArchiveEvent.Content, _ mediaBox: MediaBox?) -> ArchiveEvent.Content {
        var content = content
        for (place, media) in effectiveMedia.filter({ $0.archived != nil }).enumerated() {
            guard let image = media as? TelegramMediaImage, let size = largestImageRepresentation(image.representations)?.dimensions,
                  let index = content.media.firstIndex(where: { $0.photo == nil && $0.id != nil && $0.id == media.archived?.id }) else { continue }
            let isSmall = mediaBox.map { archivePhotos(in: $0).first { $0.place == place }?.isSmall != false } ?? false
            content.media[index].photo = ArchivedPhoto(file: ArchiveChatPhoto(message: id, place: place).name, width: Int(size.width), height: Int(size.height), isSmall: isSmall)
        }
        return content
    }
}

struct ArchiveFoundPhoto {
    static let mostBytes: Int64 = 10 * 1024 * 1024
    static let fileTypes: Set<String> = ["image/jpeg", "image/jpg", "image/png", "image/webp", "image/heic", "image/heif", "image/tiff", "image/gif"]

    let place: Int
    let size: PixelDimensions
    let isSmall: Bool
    let path: String
    let previewBytes: Int64?

    func read(_ mediaBox: MediaBox, path other: String? = nil) -> Data? {
        guard case let .reader(reader) = mediaBox.contentReader(path: other ?? path) else { return nil }
        let count = previewBytes ?? reader.contentSize
        guard count > 0, count <= Self.mostBytes, count <= reader.contentSize else { return nil }
        return previewBytes == nil ? reader.readAll() : reader.readData(offset: 0, count: Int(count))
    }

    func source(_ load: @escaping () -> Data?) -> ArchivePhotoSource {
        return ArchivePhotoSource(place: place, width: Int(size.width), height: Int(size.height), isSmall: isSmall, load: load)
    }
}

extension Message {
    var hasArchivePhotos: Bool {
        return effectiveMedia.contains { $0.isArchivePhoto }
    }

    func archivePhotos(in mediaBox: MediaBox) -> [ArchiveFoundPhoto] {
        return effectiveMedia.filter { $0.archived != nil }.enumerated().compactMap { place, media in
            guard media.isArchivePhoto else { return nil }
            func find(_ sizes: [TelegramMediaImageRepresentation], full: Int64) -> ArchiveFoundPhoto? {
                for photo in sizes.sorted(by: { $0.dimensions.area > $1.dimensions.area }) {
                    let paths = mediaBox.storePathsForId(photo.resource.id)
                    if FileManager.default.fileExists(atPath: paths.complete) {
                        return .init(place: place, size: photo.dimensions, isSmall: photo.dimensions.area < full, path: paths.complete, previewBytes: nil)
                    }
                    let whole = Int64(photo.progressiveSizes.last ?? 0)
                    if let ready = photo.progressiveSizes.reversed().map(Int64.init).first(where: { $0 > 0 && mediaBox.internal_resourceDataIsCached(id: photo.resource.id, size: whole, in: 0 ..< $0) }) {
                        return .init(place: place, size: photo.dimensions, isSmall: true, path: paths.partial, previewBytes: ready)
                    }
                }
                return nil
            }
            if let image = media as? TelegramMediaImage {
                return find(image.representations, full: image.representationForDisplayAtSize(PixelDimensions(width: 1280, height: 1280))?.dimensions.area ?? 0)
            }
            guard let file = media as? TelegramMediaFile else { return nil }
            let path = mediaBox.storePathsForId(file.resource.id).complete
            if (file.size ?? .max) <= ArchiveFoundPhoto.mostBytes, FileManager.default.fileExists(atPath: path) {
                return .init(place: place, size: file.dimensions ?? largestImageRepresentation(file.previewRepresentations)?.dimensions ?? PixelDimensions(width: 0, height: 0), isSmall: false, path: path, previewBytes: nil)
            }
            return find(file.previewRepresentations, full: .max)
        }
    }
}

private extension PixelDimensions {
    var area: Int64 { Int64(width) * Int64(height) }
}

extension ArchiveBatch {
    static func offer(_ transaction: Transaction, _ mediaBox: MediaBox?, _ change: AssistantMessageHook.Change, _ messages: [Message], folder: URL, to queue: Queue, deliver: @escaping (ArchiveBatch) -> Void) {
        let began = CFAbsoluteTimeGetCurrent()
        guard let account = (transaction.getState() as? AuthorizedAccountState)?.peerId else { return }
        var batch = ArchiveBatch(account: account, change: change, messages: messages)
        guard let mediaBox, messages.contains(where: \.hasArchivePhotos) else {
            batch.spentInTransaction = CFAbsoluteTimeGetCurrent() - began
            return queue.async { deliver(batch) }
        }
        for chat in Set(messages.map(\.id.peerId)) {
            batch.knownRules[chat] = ArchiveChatRules(transaction.getPeerCachedData(peerId: chat))
        }
        batch.spentInTransaction = CFAbsoluteTimeGetCurrent() - began
        mediaBox.dataQueue.async { [batch] in
            let secured = batch.securingPhotos(in: mediaBox, folder: folder)
            queue.async { deliver(secured) }
        }
    }

    private func securingPhotos(in mediaBox: MediaBox, folder: URL) -> ArchiveBatch {
        let withPhotos = ArchiveBatch(account: account, change: change, messages: messages.filter(\.hasArchivePhotos)).candidates()
        let allowed = Set(withPhotos.filter { [nil, .unknownSettings].contains($0.checked(knownRules[$0.chat], hiddenChats: []).skip) }.map(\.candidate.message.id.message))
        var result = self
        result.secured = messages.filter { $0.hasArchivePhotos && allowed.contains($0.id.id) }.flatMap { message in
            message.archivePhotos(in: mediaBox).compactMap { photo -> SecuredPhoto? in
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let link = folder.appendingPathComponent(UUID().uuidString)
                guard (try? FileManager.default.linkItem(atPath: photo.path, toPath: link.path)) != nil else { return nil }
                return SecuredPhoto(message: message.id, photo: photo, link: link)
            }
        }
        return result
    }

    func photos(in mediaBox: MediaBox) -> [ArchivedMessage.ID: [ArchivePhotoSource]] {
        func id(_ message: MessageId) -> ArchivedMessage.ID { .init(account: account.toInt64(), chat: message.peerId.toInt64(), message: message.id) }
        if let secured {
            return Dictionary(grouping: secured) { id($0.message) }.mapValues { photos in
                photos.map { secured in secured.photo.source { secured.photo.read(mediaBox, path: secured.link.path) } }
            }
        }
        guard case let .edited(updated) = change else { return [:] }
        let kept = Set(archiveMedia(updated.media, updated.attributes).compactMap(\.archiveId))
        return Dictionary(uniqueKeysWithValues: messages.map { message in
            let media = message.effectiveMedia.filter { $0.archived != nil }
            return (id(message.id), message.archivePhotos(in: mediaBox).filter { photo in media[photo.place].archiveId.map(kept.contains) != true }.map { photo in photo.source { photo.read(mediaBox) } })
        })
    }

    func removeLinks() {
        for link in secured?.map(\.link) ?? [] {
            try? FileManager.default.removeItem(at: link)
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
        case let image as TelegramMediaImage: return ArchivedMedia(kind: .photo, id: "\(image.imageId.namespace) \(image.imageId.id)")
        case let file as TelegramMediaFile: return file.archivedFile
        case is TelegramMediaContact: return ArchivedMedia(kind: .contact)
        case is TelegramMediaMap: return ArchivedMedia(kind: .location)
        case is TelegramMediaPoll: return ArchivedMedia(kind: .poll)
        case is TelegramMediaTodo: return ArchivedMedia(kind: .checklist)
        case is TelegramMediaStory: return ArchivedMedia(kind: .story)
        default: return ArchivedMedia(kind: .other)
        }
    }

    var isArchivePhoto: Bool {
        if self is TelegramMediaImage { return true }
        guard let file = self as? TelegramMediaFile else { return false }
        return file.archivedFile.kind == .file && ArchiveFoundPhoto.fileTypes.contains(file.mimeType.lowercased())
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
        return ArchivedMedia(kind: kind, name: fileName, id: "\(fileId.namespace) \(fileId.id)")
    }
}
