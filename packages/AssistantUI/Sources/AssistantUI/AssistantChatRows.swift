import AssistantKit
import Foundation
import Postbox
import TelegramCore

public struct AssistantChatTexts {
    public var media: (ArchivedMedia) -> String
    public var mark: (ArchiveStore.Deletion) -> AssistantMarkAttribute

    public init(media: @escaping (ArchivedMedia) -> String, mark: @escaping (ArchiveStore.Deletion) -> AssistantMarkAttribute) {
        self.media = media
        self.mark = mark
    }
}

public final class AssistantChatRows {
    private static let firstStableId: UInt32 = 3_000_000_000
    private static let stableIds: Int64 = 1_000_000_000
    private static let markedVersion: UInt32 = 1 << 31
    private static let warnedVersion: UInt32 = 1 << 30

    private let deleted: [Message]
    private let edited: [MessageId: [ArchiveEvent]]
    public static let reminderBadge = "reminder"

    private let warnings: [Int32: String]
    private let reminders: [Int32: String]
    private let content: (Message) -> ArchiveEvent.Content
    private var marked = [MessageId: (original: Message, shown: Message)]()
    private var placed = [MessageId: Message]()

    public init?(events: [ArchiveEvent], warnings: [Int32: String] = [:], reminders: [Int32: String] = [:], chat: PeerId, peers: [PeerId: Peer], texts: AssistantChatTexts, content: @escaping (Message) -> ArchiveEvent.Content) {
        guard !events.isEmpty || !warnings.isEmpty || !reminders.isEmpty else { return nil }
        var deleted = [Message]()
        var edited = [MessageId: [ArchiveEvent]]()
        for event in events {
            if event.next == nil, let deletion = event.deletion {
                deleted.append(Self.message(event, deletion, warnings[event.message.id.message], chat, peers, texts))
            } else {
                edited[MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: event.message.id.message), default: []].append(event)
            }
        }
        self.deleted = deleted.sorted { $0.index < $1.index }
        self.edited = edited
        self.warnings = warnings
        self.reminders = reminders
        self.content = content
    }

    public func merge(into view: MessageHistoryView, threadId: Int64?) -> MessageHistoryView {
        guard !view.isAnchorOnlyWhileLoading, !view.isLoading || !view.entries.isEmpty else { return view }
        var isChanged = false
        var entries = view.entries.map { entry -> MessageHistoryEntry in
            let message = marking(entry.message)
            guard message !== entry.message else { return entry }
            isChanged = true
            return MessageHistoryEntry(message: message, isRead: entry.isRead, location: entry.location, monthLocation: entry.monthLocation, attributes: entry.attributes)
        }
        let missing = missing(in: view, threadId: threadId)
        guard isChanged || !missing.isEmpty else { return view }
        var groups = [Int64: MessageGroupInfo]()
        var threads = [Int64: Message.AssociatedThreadInfo]()
        for entry in entries {
            if let key = entry.message.groupingKey, let info = entry.message.groupInfo { groups[key] = info }
            if let thread = entry.message.threadId, let info = entry.message.associatedThreadInfo { threads[thread] = info }
        }
        for message in missing {
            let group = message.groupingKey.map { groups[$0] ?? MessageGroupInfo(stableId: message.stableId) }
            if let key = message.groupingKey { groups[key] = group }
            Self.insert(placing(message, group, message.threadId.flatMap { threads[$0] }), into: &entries)
        }
        return MessageHistoryView(base: view, entries: entries)
    }

    private func missing(in view: MessageHistoryView, threadId: Int64?) -> [Message] {
        let stored = Set(view.entries.lazy.map(\.message.id).filter { $0.namespace == Namespaces.Message.Cloud }.map(\.id))
        let first = view.earlierId == nil && !view.holeEarlier ? Int32.min : view.entries.first?.index.timestamp ?? .max
        let last = view.laterId == nil && !view.holeLater ? Int32.max : view.entries.last?.index.timestamp ?? .min
        let cleared = view.entries.last { $0.message.media.contains(where: Self.isHistoryCleared) }?.index.timestamp ?? .min
        return deleted.filter { message in
            (threadId == nil || message.threadId == threadId) && message.timestamp >= first && message.timestamp <= last && message.timestamp > cleared && !stored.contains(message.id.id)
        }
    }

    private static func isHistoryCleared(_ media: Media) -> Bool {
        guard case .historyCleared? = (media as? TelegramMediaAction)?.action else { return false }
        return true
    }

    private static func insert(_ message: Message, into entries: inout [MessageHistoryEntry]) {
        let entry = MessageHistoryEntry(message: message, isRead: true, location: nil, monthLocation: nil, attributes: MutableMessageHistoryEntryAttributes(authorIsContact: false))
        if let info = message.groupInfo, let group = entries.firstIndex(where: { $0.message.groupInfo == info }) {
            let next = entries[group...].firstIndex { $0.message.groupInfo != info || $0.message.id.id > message.id.id }
            entries.insert(entry, at: next ?? entries.endIndex)
            return
        }
        var low = 0
        var high = entries.count
        while low < high {
            let middle = (low + high) / 2
            if entries[middle].index < message.index { low = middle + 1 } else { high = middle }
        }
        entries.insert(entry, at: low)
    }

    private func marking(_ message: Message) -> Message {
        let isStored = message.id.namespace == Namespaces.Message.Cloud
        let warning = isStored ? warnings[message.id.id] : nil
        let reminder = isStored ? reminders[message.id.id] : nil
        let title = [warning, reminder].compactMap { $0 }.joined(separator: "\n")
        let versions = edited[message.id] ?? []
        guard !title.isEmpty || !versions.isEmpty, !message.isCopyProtected() else { return message }
        if let known = marked[message.id], known.original === message { return known.shown }
        let current = content(message)
        let isDifferent = versions.contains { !current.isSame(as: .init(text: $0.message.text, media: $0.message.media)) }
        let marks = [isDifferent ? AssistantMarkAttribute() : nil, title.isEmpty ? nil : AssistantMarkAttribute(title: title, badge: warning == nil ? Self.reminderBadge : nil)].compactMap { $0 }
        let version = message.stableVersion ^ (isDifferent ? Self.markedVersion : 0) ^ (title.isEmpty ? 0 : Self.warnedVersion | title.unicodeScalars.reduce(5_381) { ($0 &* 33 ^ $1.value) & (Self.warnedVersion - 1) })
        let shown = marks.isEmpty ? message : message.withUpdatedAttributes(message.attributes + marks).withUpdatedStableVersion(stableVersion: version)
        marked[message.id] = (message, shown)
        return shown
    }

    private func placing(_ message: Message, _ group: MessageGroupInfo?, _ thread: Message.AssociatedThreadInfo?) -> Message {
        if group == nil, thread == nil { return message }
        if let known = placed[message.id], known.groupInfo == group, known.associatedThreadInfo == thread { return known }
        let result = Message(stableId: message.stableId, stableVersion: message.stableVersion, id: message.id, globallyUniqueId: nil, groupingKey: message.groupingKey, groupInfo: group, threadId: message.threadId, timestamp: message.timestamp, flags: message.flags, tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil, author: message.author, text: message.text, attributes: message.attributes, media: message.media, peers: message.peers, associatedMessages: message.associatedMessages, associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: thread, associatedStories: [:])
        placed[message.id] = result
        return result
    }

    private static func message(_ event: ArchiveEvent, _ deletion: ArchiveStore.Deletion, _ warning: String?, _ chat: PeerId, _ peers: [PeerId: Peer], _ texts: AssistantChatTexts) -> Message {
        let archived = event.message
        let photo = archived.media.count == 1 ? archived.media[0].photo : nil
        let named = photo == nil ? archived.media.map(texts.media).filter { !$0.isEmpty }.joined(separator: "\n") : ""
        let mark = texts.mark(deletion)
        var attributes: [MessageAttribute] = [AssistantMarkAttribute(title: [mark.title, warning].compactMap { $0 }.joined(separator: "\n"), badge: mark.badge)]
        if !named.isEmpty {
            attributes.append(TextEntitiesMessageAttribute(entities: [MessageTextEntity(range: 0 ..< named.utf16.count, type: .Italic)]))
        }
        let media = photo.map { photo -> TelegramMediaImage in
            let size = PixelDimensions(width: Int32(clamping: max(photo.width, 1)), height: Int32(clamping: max(photo.height, 1)))
            let representation = TelegramMediaImageRepresentation(dimensions: size, resource: AssistantPhotoResource(file: photo.file, isSmall: photo.isSmall), progressiveSizes: [], immediateThumbnailData: nil)
            return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: event.position.version), representations: [representation], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
        }
        let author = archived.author.map { PeerId($0) }
        var known = SimpleDictionary<PeerId, Peer>()
        let isMonoforum = (peers[chat] as? TelegramChannel)?.flags.contains(.isMonoforum) == true
        for id in Set([chat, author, isMonoforum ? archived.thread.map { PeerId($0) } : nil].compactMap { $0 }) { known[id] = peers[id] }
        return Message(
            stableId: firstStableId + UInt32(event.position.version % stableIds),
            stableVersion: UInt32(truncatingIfNeeded: deletion.noticedAt),
            id: MessageId(peerId: chat, namespace: AssistantMessageHook.deletedNamespace, id: archived.id.message),
            globallyUniqueId: nil,
            groupingKey: photo == nil ? nil : archived.album,
            groupInfo: nil,
            threadId: archived.thread,
            timestamp: archived.sentAt,
            flags: archived.isIncoming ? [.Incoming] : [],
            tags: [], globalTags: [], localTags: [], customTags: [],
            forwardInfo: nil,
            author: author.flatMap { peers[$0] },
            text: [named, archived.text].filter { !$0.isEmpty }.joined(separator: "\n"),
            attributes: attributes,
            media: media.map { [$0] } ?? [],
            peers: known,
            associatedMessages: SimpleDictionary(), associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:]
        )
    }
}
