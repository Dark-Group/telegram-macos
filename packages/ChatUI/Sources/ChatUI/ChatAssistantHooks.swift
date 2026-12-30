import AppKit
import ChatHistoryModel
import ChatModeTypes
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TelegramMediaImages
import TelegramTheme
import TGUIKit

public struct ChatAssistantHooks {
    public typealias Merge = (MessageHistoryView, Int64?) -> MessageHistoryView

    public static var shared: ChatAssistantHooks?

    public var rows: (any AccountContextProtocol, PeerId) -> Signal<Merge?, NoError>
    public var open: (any AccountContextProtocol, Message) -> Void
    public var menu: (any AccountContextProtocol, Message, String?) -> [ContextMenuItem]

    public init(rows: @escaping (any AccountContextProtocol, PeerId) -> Signal<Merge?, NoError>, open: @escaping (any AccountContextProtocol, Message) -> Void, menu: @escaping (any AccountContextProtocol, Message, String?) -> [ContextMenuItem]) {
        self.rows = rows
        self.open = open
        self.menu = menu
    }
}

enum ChatAssistantRows {
    typealias Update = (ChatHistoryViewUpdate, TableSavingSide?, ChatHistoryLocationInput, ChatLocation, Int)

    static func added(context: any AccountContextProtocol, peerId: PeerId, mode: ChatMode, isHidden: Bool, queue: Queue) -> (Signal<Update, NoError>) -> Signal<Update, NoError> {
        return { updates in
            guard let hooks = ChatAssistantHooks.shared, !isHidden, mode == .history || mode.isThreadMode || mode.isTopicMode, peerId != context.peerId else { return updates }
            return joined(updates, hooks.rows(context, peerId), queue: queue)
        }
    }

    static func joined(_ updates: Signal<Update, NoError>, _ rows: Signal<ChatAssistantHooks.Merge?, NoError>, queue: Queue) -> Signal<Update, NoError> {
        return Signal { subscriber in
            var merge: ChatAssistantHooks.Merge?
            var isReady = false
            var waiting = [Update]()
            var last: Update?
            func send(_ update: Update) {
                last = update
                guard let merge, update.2.tag == nil, case let .HistoryView(view, type, position, data) = update.0 else { return subscriber.putNext(update) }
                subscriber.putNext((.HistoryView(view: merge(view, update.3.threadId), type: type, scrollPosition: position, initialData: data), update.1, update.2, update.3, update.4))
            }
            let disposables = DisposableSet()
            disposables.add((rows |> deliverOn(queue)).start(next: { next in
                merge = next
                if isReady {
                    if let last { send(last) }
                } else {
                    isReady = true
                    waiting.forEach(send)
                    waiting = []
                }
            }))
            disposables.add((updates |> deliverOn(queue)).start(next: { update in
                if isReady { send(update) } else { waiting.append(update) }
            }))
            return disposables
        }
    }

    static func hasEarlierVersions(_ message: Message) -> Bool {
        return !message.isAssistantCopy && mark(message) != nil
    }

    static func title(_ message: Message) -> String? {
        return message.isAssistantCopy ? mark(message)?.title : nil
    }

    static func stored(_ messages: [Message]) -> [Message] {
        return messages.contains(where: \.isAssistantCopy) ? messages.filter { !$0.isAssistantCopy } : messages
    }

    static func isMixed(_ messages: [Message]) -> Bool {
        return messages.contains(where: \.isAssistantCopy) && !messages.allSatisfy(\.isAssistantCopy)
    }

    static func open(_ message: Message, context: any AccountContextProtocol) -> Bool {
        guard message.isAssistantCopy || hasEarlierVersions(message), let hooks = ChatAssistantHooks.shared else { return false }
        hooks.open(context, message)
        return true
    }

    static func menuItems(_ message: Message, text: ChatDrawnSelectableText?, context: any AccountContextProtocol) -> [ContextMenuItem]? {
        guard message.isAssistantCopy else { return nil }
        var selected: String?
        if let text, text.selectedRange.hasSelectText, let range = text.attributedString.range.intersection(text.selectedRange.range) {
            selected = text.attributedString.attributedSubstring(from: range).string
        }
        return ChatAssistantHooks.shared?.menu(context, message, selected) ?? []
    }

    static func cellBadge(_ message: Message, size: CGSize) -> ChatLoomTextBubble.Check? {
        guard message.isAssistantCopy, let title = mark(message)?.badge, size.width > 40, size.height > 32 else { return nil }
        let text = NSAttributedString.initialize(string: title, color: .white, font: .medium(.small))
        let isShort = size.width < text.size().width + 36
        let bounds = CGSize(width: isShort ? 24 : ceil(text.size().width) + 30, height: 20)
        let scale = System.backingScale
        let color = theme.colors.redUI
        let key = "\(text.string)\(isShort)\(scale)\(color.hexString)"
        if let image = badges.with({ $0[key] }) { return .init(image: image, frame: CGRect(origin: CGPoint(x: 6, y: 6), size: bounds)) }
        let icon = TelegramThemeHooks.shared.image(.menuDelete).precomposed(.white, scale: scale)
        guard let image = generateImage(bounds, contextGenerator: { size, context in
            context.clear(CGRect(origin: .zero, size: size))
            context.setFillColor(color.withAlphaComponent(0.9).cgColor)
            context.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 10, cornerHeight: 10, transform: nil))
            context.fillPath()
            context.draw(icon, in: CGRect(x: 5, y: 3, width: 14, height: 14))
            guard !isShort else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            text.draw(at: CGPoint(x: 22, y: (size.height - text.size().height) / 2))
            NSGraphicsContext.restoreGraphicsState()
        }, scale: scale) else { return nil }
        _ = badges.modify { $0.merging([key: image]) { $1 } }
        return .init(image: image, frame: CGRect(origin: CGPoint(x: 6, y: 6), size: bounds))
    }

    private static let badges = Atomic<[String: CGImage]>(value: [:])

    private static func mark(_ message: Message) -> AssistantMarkAttribute? {
        return message.attributes.lazy.compactMap { $0 as? AssistantMarkAttribute }.first
    }
}

extension ChatCompactChrome {
    static func earlierVersions(_ messages: [Message], presentation: TelegramPresentationTheme, lead: CGFloat, isList: Bool, color: NSColor?) -> Edit? {
        guard messages.contains(where: ChatAssistantRows.hasEarlierVersions) else { return nil }
        let string = NSMutableAttributedString(attributedString: .initialize(string: L.chat.messageEdited, color: color ?? presentation.colors.accent, font: isList ? .normal(.short) : .normal(.small)))
        string.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: string.range)
        guard let label = line(string, interactions: TextViewInteractions()) else { return nil }
        var frame = NSMakeSize(.greatestFiniteMagnitude, ChatCompactRowGeometry.rightHeight).bounds.focus(label.layoutSize)
        frame.origin.x = lead + 2
        return Edit(label: label, frame: frame, lead: frame.maxX, fullDateSuffix: "")
    }

    static func earlierVersionsRegion(_ messages: [Message], _ edit: Edit, stamp: CGRect) -> [(region: ChatLoomTextBubble.Region, frame: CGRect)] {
        guard let frame = edit.frame, messages.contains(where: ChatAssistantRows.hasEarlierVersions) else { return [] }
        return [(.guestBadge, frame.offsetBy(dx: stamp.minX, dy: stamp.minY).insetBy(dx: -4, dy: -4))]
    }
}
