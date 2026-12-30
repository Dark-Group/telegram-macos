import ChatHistoryModel
import HiddenChats
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore

enum ChatLockedMessages {
    static func covered(context: any AccountContextProtocol, chat: PeerId, queue: Queue) -> (Signal<ChatAssistantRows.Update, NoError>) -> Signal<ChatAssistantRows.Update, NoError> {
        let closed = HiddenChatsContext.context(for: context.account).locked.closed |> map { $0.subtracting([chat]) } |> distinctUntilChanged
        return { updates in
            ChatAssistantRows.joined(updates, closed |> map { closed in closed.isEmpty ? nil : { view, _ in LockedChats.cover(view, closed) } }, queue: queue, withTags: true)
        }
    }

    static func covered(_ entries: [MessageHistoryEntry], context: any AccountContextProtocol, chat: PeerId) -> [MessageHistoryEntry] {
        guard !LockedChats.isOpen else { return entries }
        return LockedChats.cover(entries, HiddenChatsContext.context(for: context.account).locked.current.subtracting([chat])) ?? entries
    }

    static func reply(_ context: any AccountContextProtocol, _ subject: EngineMessageReplySubject, _ message: Message?) -> (message: Message?, quote: EngineMessageReplyQuote?) {
        let chat = subject.messageId.peerId
        guard HiddenChatsContext.context(for: context.account).locked.isClosed(chat) else { return (message, subject.quote) }
        return (LockedChats.quoted(chat, message, timestamp: 0), nil)
    }

    static func forwarded(_ context: any AccountContextProtocol, _ messages: [Message]) -> [Message] {
        let locked = HiddenChatsContext.context(for: context.account).locked
        return messages.map { locked.isClosed($0.id.peerId) ? LockedChats.quoted($0.id.peerId, $0, timestamp: $0.timestamp) : $0 }
    }

    static func changes(_ context: any AccountContextProtocol, _ state: ChatPresentationInterfaceState) -> Signal<Void, NoError> {
        let chats = Set(state.interfaceState.forwardMessages.map(\.id.peerId) + [state.interfaceState.replyMessageId?.messageId.peerId].compactMap { $0 })
        guard !chats.isEmpty else { return .never() }
        let locked = HiddenChatsContext.context(for: context.account).locked, areClosed = chats.contains(where: locked.isClosed)
        return locked.closed |> filter { !$0.isDisjoint(with: chats) != areClosed } |> map { _ in }
    }
}
