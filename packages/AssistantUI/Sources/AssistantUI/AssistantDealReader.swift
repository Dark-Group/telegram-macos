import AssistantKit
import Foundation
import Postbox
import TelegramCore

public final class AssistantDealReader {
    public static let mostMessages = 2_000
    private static let mostRecentMessages = 30

    private let content: (Message) -> ArchiveEvent.Content
    private var texts = [String: DealText]()

    public init(content: @escaping (Message) -> ArchiveEvent.Content) {
        self.content = content
    }

    public static func isPerson(_ peer: Peer?, account: PeerId) -> Bool {
        guard let user = peer as? TelegramUser, user.id != account, user.botInfo == nil, !user.flags.contains(.isSupport) else { return false }
        return !user.id.isReplies && !user.id.isVerificationCodes && ![777_000, 333_000].contains(user.id.id._internalGetInt64Value())
    }

    public static func stored(_ transaction: Transaction, _ chat: PeerId, limit: Int = mostMessages) -> [Message] {
        var messages = [Message]()
        transaction.scanTopMessages(peerId: chat, namespace: Namespaces.Message.Cloud, limit: limit) { message in
            if isRead(message) { messages.append(message) }
            return true
        }
        return messages
    }

    private static func isRead(_ message: Message) -> Bool {
        return !message.isCopyProtected() && !message.isSelfExpiring && !message.media.contains { $0 is TelegramMediaAction || $0 is TelegramMediaExpiredContent }
    }

    public func messages(stored: [Message], events: [ArchiveEvent]) -> [DealMessage] {
        var used = [String: DealText]()
        func read(_ text: String) -> DealText {
            if let known = used[text] { return known }
            let result = texts[text] ?? DealText(text)
            used[text] = result
            return result
        }
        defer { texts = used }
        let changes = Dictionary(grouping: events) { $0.message.id.message }.mapValues { $0.sorted { $0.position.version < $1.position.version } }
        var result = stored.map { message -> DealMessage in
            let changes = changes[message.id.id] ?? []
            var versions = Self.versions(changes, read)
            let text = content(message).text
            if let last = changes.last, last.message.text != text {
                let editedAt = message.attributes.lazy.compactMap { $0 as? EditedMessageAttribute }.first?.date
                versions.append(.init(text: read(text), since: Self.time(editedAt, noticedAt: last.position.noticedAt)))
            } else if changes.isEmpty {
                versions = [.init(text: read(text), since: message.timestamp)]
            }
            return DealMessage(id: message.id.id, isIncoming: message.flags.contains(.Incoming), isForwarded: message.forwardInfo != nil, sentAt: message.timestamp, versions: versions)
        }
        let known = Set(stored.map(\.id.id))
        for (id, changes) in changes where !known.contains(id) {
            guard let last = changes.last, last.next == nil, let deletion = last.deletion, !deletion.wasFoundMissing else { continue }
            result.append(DealMessage(id: id, isIncoming: last.message.isIncoming, sentAt: last.message.sentAt, versions: Self.versions(changes, read), deletedAt: Int32(clamping: deletion.noticedAt)))
        }
        return result
    }

    private static func versions(_ changes: [ArchiveEvent], _ read: (String) -> DealText) -> [DealMessage.Version] {
        return changes.enumerated().map { place, change in
            let since = place == 0 ? change.message.editedAt ?? change.message.sentAt : time(change.message.editedAt, noticedAt: changes[place - 1].position.noticedAt)
            return .init(text: read(change.message.text), since: since)
        }
    }

    private static func time(_ editedAt: Int32?, noticedAt: Int64) -> Int32 {
        return min(editedAt ?? .max, Int32(clamping: noticedAt))
    }

    public static func unanswered(_ transaction: Transaction, _ chat: PeerId, now: Int32) -> (question: UnansweredQuestion, message: Message)? {
        let messages = stored(transaction, chat, limit: mostRecentMessages)
        let question = UnansweredQuestion.find(newestFirst: messages.map { message in
            let hasYourReaction = message.attributes.contains { ($0 as? ReactionsMessageAttribute)?.reactions.contains(where: \.isSelected) == true }
            return .init(id: message.id.id, isIncoming: message.flags.contains(.Incoming), sentAt: message.timestamp, asksQuestion: DealText(message.text).asksQuestion, hasYourReaction: hasYourReaction)
        }, now: now)
        guard let question, let message = messages.first(where: { $0.id.id == question.message }) else { return nil }
        return (question, message)
    }
}
