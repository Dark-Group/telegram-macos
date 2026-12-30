@testable import AssistantKit
import Foundation
@testable import Postbox
import SwiftSignalKit
@testable import TelegramCore
import XCTest

final class AssistantChatRowsTests: StateSyncTestCase {
    private lazy var friend = seedUserChat(500)
    private var version: Int64 = 0

    private func image(_ id: Int64) -> TelegramMediaImage {
        return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.CloudImage, id: id), representations: [], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
    }

    private func store(_ ids: [Int32], media: ((Int32) -> [Media])? = nil, album: Int64? = nil, thread: Int64? = nil, flags: StoreMessageFlags = [.Incoming], text: ((Int32) -> String)? = nil) {
        let messages = ids.map { id in
            StoreMessage(id: messageId(friend, id), customStableId: nil, globallyUniqueId: nil, groupingKey: album, threadId: thread, timestamp: baseDate + (album == nil ? id * 10 : 0), flags: flags, tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: friend, text: text?(id) ?? "text \(id)", attributes: [], media: media?(id) ?? [])
        }
        _ = fixture.transaction { $0.addMessages(messages, location: .Random) }
        fixture.removeAllHoles(peerId: friend)
    }

    private func view(count: Int = 50, anchor: HistoryViewInputAnchor = .upperBound) throws -> MessageHistoryView {
        let signal = fixture.postbox.aroundMessageHistoryViewForLocation(.peer(peerId: friend, threadId: nil), anchor: anchor, ignoreMessagesInTimestampRange: nil, ignoreMessageIds: Set(), count: count, fixedCombinedReadStates: nil, topTaggedMessageIdNamespaces: [], tag: nil, appendMessagesFromTheSameGroup: false, namespaces: .not(Namespaces.Message.allNonRegular), orderStatistics: [], additionalData: [])
        return try XCTUnwrap(fixture.wait(signal |> take(1) |> map { $0.0 }))
    }

    private func event(_ id: Int32, _ text: String? = nil, deletion: Bool? = nil, next: String? = nil, media: [ArchivedMedia] = [], album: Int64? = nil, thread: Int64? = nil) -> ArchiveEvent {
        version += 1
        let message = ArchivedMessage(id: .init(account: StateSyncFixture.accountPeerId.toInt64(), chat: friend.toInt64(), message: id), thread: thread, album: album, author: friend.toInt64(), authorName: "U500", isIncoming: true, sentAt: baseDate + (album == nil ? id * 10 : 0), text: text ?? "text \(id)", media: media)
        return ArchiveEvent(position: .init(noticedAt: 1, version: version), message: message, next: next.map { .init(text: $0, media: []) }, deletion: deletion.map { .init(noticedAt: 5, wasFoundMissing: $0) }, isImportant: false)
    }

    private func photo(_ file: String = "F") -> ArchivedMedia {
        return .init(kind: .photo, id: "0 9", photo: .init(file: file, width: 640, height: 480, isSmall: true))
    }

    private func rows(_ events: [ArchiveEvent]) throws -> AssistantChatRows {
        let friend = self.friend
        let peers = fixture.transaction { transaction in [friend: transaction.getPeer(friend)].compactMapValues { $0 } } ?? [:]
        let texts = AssistantChatTexts(media: { "[\($0.kind.rawValue)]" }, mark: { AssistantMarkAttribute(title: $0.wasFoundMissing ? "missing" : "deleted") })
        return try XCTUnwrap(AssistantChatRows(events: events, chat: friend, peers: peers, texts: texts, content: \.archivedContent))
    }

    private func shown(_ view: MessageHistoryView) -> [String] {
        return view.entries.map { entry in
            let mark = entry.message.attributes.lazy.compactMap { $0 as? AssistantMarkAttribute }.first
            return "\(entry.message.id.id)" + (entry.message.id.namespace == AssistantMessageHook.deletedNamespace ? " \(mark?.title ?? "?")" : mark == nil ? "" : " edited")
        }
    }

    func testADeletedMessageStaysInItsPlace() throws {
        store([1, 2, 4, 5])
        let rows = try rows([event(3, deletion: false), event(6, deletion: true), event(0, deletion: false)])
        let view = try view()
        let merged = rows.merge(into: view, threadId: nil)
        XCTAssertEqual(shown(merged), ["0 deleted", "1", "2", "3 deleted", "4", "5", "6 missing"])
        XCTAssertEqual(merged.entries.map(\.index), merged.entries.map(\.index).sorted())
        let message = try XCTUnwrap(merged.entries.first { $0.message.id.id == 3 }?.message)
        XCTAssertEqual([message.text, message.author?.debugDisplayTitle], ["text 3", "U500"])
        XCTAssertTrue(message.flags.contains(.Incoming))
        XCTAssertTrue(Namespaces.Message.allEphemeral.contains(message.id.namespace))
        XCTAssertTrue(merged.earlierId == nil && merged.laterId == nil && merged.maxReadIndex == view.maxReadIndex)
        XCTAssertNil(fixture.message(messageId(friend, 3)), "nothing is written into Telegram's database")
    }

    func testRowsKeepTheirIdentitySoOnlyChangedRowsAreBuiltAgain() throws {
        store([1, 2], text: { $0 == 1 ? "new" : "text" })
        let rows = try rows([event(1, "old"), event(3, deletion: false)])
        let first = rows.merge(into: try view(), threadId: nil)
        store([4])
        let second = rows.merge(into: try view(), threadId: nil)
        XCTAssertEqual(shown(second), ["1 edited", "2", "3 deleted", "4"])
        XCTAssertTrue(first.entries[2].message === second.entries[2].message)
        XCTAssertNotEqual(second.entries[0].message.stableVersion, fixture.message(messageId(friend, 1))?.stableVersion, "an open chat draws the mark although nothing else changed")
        let view = try view()
        XCTAssertTrue(rows.merge(into: view, threadId: nil).entries[0].message === rows.merge(into: view, threadId: nil).entries[0].message)
    }

    func testAChatWithoutRecordsInViewIsTheSameObject() throws {
        store([1, 2])
        let view = try view()
        XCTAssertTrue(try rows([event(1), event(9, next: "x")]).merge(into: view, threadId: nil) === view)
        XCTAssertNil(AssistantChatRows(events: [], chat: friend, peers: [:], texts: .init(media: { _ in "" }, mark: { _ in AssistantMarkAttribute() }), content: \.archivedContent))
    }

    func testOnlyWhatBelongsToTheLoadedPartIsShown() throws {
        store(Array(10 ... 60))
        let rows = try rows([event(5, deletion: false), event(35, deletion: false), event(70, deletion: false)])
        _ = fixture.transaction { $0.deleteMessages([self.messageId(self.friend, 35)], forEachMedia: nil) }
        let newest = try view(count: 10)
        XCTAssertNotNil(newest.earlierId)
        XCTAssertEqual(shown(rows.merge(into: newest, threadId: nil)).filter { $0.contains("deleted") }, ["70 deleted"])
        let middle = try view(count: 10, anchor: .index(MessageIndex(id: messageId(friend, 35), timestamp: baseDate + 350)))
        XCTAssertEqual(shown(rows.merge(into: middle, threadId: nil)).filter { $0.contains("deleted") }, ["35 deleted"])
    }

    func testOurIndexAsAnAnchorLoadsTheSamePart() throws {
        store(Array(1 ... 80))
        func ids(_ namespace: MessageId.Namespace) throws -> [Int32] {
            return try view(count: 20, anchor: .index(MessageIndex(id: MessageId(peerId: friend, namespace: namespace, id: 40), timestamp: baseDate + 400))).entries.map(\.message.id.id)
        }
        let stored = try ids(Namespaces.Message.Cloud)
        let ours = try ids(AssistantMessageHook.deletedNamespace)
        XCTAssertGreaterThan(Set(stored).intersection(ours).count, 17)
    }

    func testAMessageThatCameBackIsNotShownTwice() throws {
        store([1, 2, 3])
        XCTAssertEqual(shown(try rows([event(2, deletion: true)]).merge(into: try view(), threadId: nil)), ["1", "2", "3"])
    }

    func testAnAlbumWithOneDeletedPhoto() throws {
        store([1, 2, 4], media: { [self.image(Int64($0))] }, album: 77)
        let rows = try rows([event(3, deletion: false, media: [photo()], album: 77), event(5, deletion: false, media: [.init(kind: .video)], album: 77)])
        let merged = rows.merge(into: try view(), threadId: nil)
        XCTAssertEqual(shown(merged).prefix(4), ["1", "2", "3 deleted", "4"])
        let info = try XCTUnwrap(merged.entries[0].message.groupInfo)
        XCTAssertEqual(merged.entries.map { $0.message.groupInfo == info }, [true, true, true, true, false])
        XCTAssertTrue(rows.merge(into: try view(), threadId: nil).entries[2].message === merged.entries[2].message)
        let resource = try XCTUnwrap((merged.entries[2].message.media.first as? TelegramMediaImage)?.representations.first?.resource as? AssistantPhotoResource)
        XCTAssertEqual(resource.file, "F")
        XCTAssertTrue(resource.isSmall)
        XCTAssertEqual(merged.entries[4].message.text, "[video]\ntext 5")
        XCTAssertEqual(merged.entries[4].message.media.count, 0)
    }

    func testADeletedAlbumStaysAnAlbum() throws {
        store([9])
        let merged = try rows([event(2, deletion: false, media: [photo("B")], album: 77), event(1, deletion: false, media: [photo("A")], album: 77)]).merge(into: try view(), threadId: nil)
        XCTAssertEqual(shown(merged), ["1 deleted", "2 deleted", "9"])
        XCTAssertNotNil(merged.entries[0].message.groupInfo)
        XCTAssertEqual(merged.entries[0].message.groupInfo, merged.entries[1].message.groupInfo)
        XCTAssertEqual(Set(merged.entries.map(\.message.stableId)).count, 3)
    }

    func testOnlyRealDifferencesAreMarkedAsEdited() throws {
        store([1, 2, 3], flags: [.Incoming], text: { _ in "now" })
        store([4], flags: [.Incoming, .CopyProtected], text: { _ in "now" })
        let rows = try rows([event(1, "before"), event(2, "now"), event(3, "now", next: "between"), event(3, "between"), event(4, "before")])
        XCTAssertEqual(shown(rows.merge(into: try view(), threadId: nil)), ["1 edited", "2", "3 edited", "4"])
    }

    func testATopicAndAClearedHistory() throws {
        store([1, 5])
        let rows = try rows([event(2, deletion: false, thread: 7), event(3, deletion: false, thread: 8), event(6, deletion: false)])
        XCTAssertEqual(shown(rows.merge(into: try view(), threadId: 7)), ["1", "2 deleted", "5"])
        store([5], media: { _ in [TelegramMediaAction(action: .historyCleared)] })
        _ = fixture.transaction { $0.deleteMessages([self.messageId(self.friend, 1)], forEachMedia: nil) }
        XCTAssertEqual(shown(rows.merge(into: try view(), threadId: nil)), ["5", "6 deleted"], "what the user cleared stays cleared")
    }

    func testOurCopyIsNeverStoredByTelegram() throws {
        store([1])
        let message = try XCTUnwrap(rows([event(3, deletion: false)]).merge(into: try view(), threadId: nil).entries.last?.message)
        XCTAssertTrue(message.isAssistantCopy)
        _ = fixture.transaction { _internal_storeMessageFromSearch(transaction: $0, message: message) }
        XCTAssertNil(fixture.message(message.id))
        XCTAssertEqual(message.index.withoutAssistantCopy, MessageIndex(id: messageId(friend, 3), timestamp: message.timestamp))
        XCTAssertEqual(try view().entries.count, 1)
    }

    func testATopicKeepsItsNameNextToADeletedMessage() throws {
        store([1, 2], thread: 7)
        let base = try view()
        let info = Message.AssociatedThreadInfo(title: "Topic", icon: nil, iconColor: 0, isClosed: false)
        let entries = base.entries.map { entry in
            let old = entry.message
            let message = Message(stableId: old.stableId, stableVersion: old.stableVersion, id: old.id, globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: 7, timestamp: old.timestamp, flags: old.flags, tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil, author: old.author, text: old.text, attributes: [], media: [], peers: old.peers, associatedMessages: old.associatedMessages, associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: info, associatedStories: [:])
            return MessageHistoryEntry(message: message, isRead: true, location: nil, monthLocation: nil, attributes: entry.attributes)
        }
        let rows = try rows([event(3, deletion: false, thread: 7)])
        let view = MessageHistoryView(base: base, entries: entries)
        let shown = try XCTUnwrap(rows.merge(into: view, threadId: nil).entries.last?.message)
        XCTAssertEqual(shown.associatedThreadInfo, info)
        XCTAssertTrue(shown === rows.merge(into: view, threadId: nil).entries.last?.message)
    }

    func testAnEmptyChatShowsWhatWasDeleted() throws {
        store([1])
        _ = fixture.transaction { $0.deleteMessages([self.messageId(self.friend, 1)], forEachMedia: nil) }
        XCTAssertEqual(shown(try rows([event(1, deletion: false)]).merge(into: try view(), threadId: nil)), ["1 deleted"])
    }

    func testManyRowsAreMergedQuickly() throws {
        store(Array(1 ... 200))
        let rows = try rows((1_000 ... 5_999).map { event($0, deletion: false) } + (1 ... 200).map { event($0, "old") })
        let view = try view(count: 200)
        _ = rows.merge(into: view, threadId: nil)
        let began = CFAbsoluteTimeGetCurrent()
        for _ in 0 ..< 10 { _ = rows.merge(into: view, threadId: nil) }
        let ms = (CFAbsoluteTimeGetCurrent() - began) * 100
        print("MERGETIME", ms, "ms for 5,000 deleted and 200 edited")
        XCTAssertLessThan(ms, 200)
    }

    private func marks(_ message: Message) -> [String] {
        return message.attributes.compactMap { ($0 as? AssistantMarkAttribute).map { $0.title ?? "edited" } }
    }

    func testAWarningIsAMarkOfItsOwn() throws {
        store([1, 2, 3], text: { $0 == 2 ? "new" : "text \($0)" })
        let peers = fixture.transaction { transaction in [self.friend: transaction.getPeer(self.friend)].compactMapValues { $0 } } ?? [:]
        let texts = AssistantChatTexts(media: { _ in "" }, mark: { _ in AssistantMarkAttribute(title: "deleted", badge: "badge") })
        func rows(_ warnings: [Int32: String], _ events: [ArchiveEvent]) throws -> AssistantChatRows {
            return try XCTUnwrap(AssistantChatRows(events: events, warnings: warnings, chat: self.friend, peers: peers, texts: texts, content: \.archivedContent))
        }
        let view = try view()
        let warned = try rows([1: "card", 2: "price", 4: "promise"], [event(2, "old"), event(4, deletion: false)]).merge(into: view, threadId: nil)
        XCTAssertEqual(warned.entries.map { marks($0.message) }, [["card"], ["edited", "price"], [], ["deleted\npromise"]])
        XCTAssertEqual(Set(warned.entries.map(\.message.id.namespace)), [Namespaces.Message.Cloud, AssistantMessageHook.deletedNamespace])
        XCTAssertEqual(warned.entries[1].message.text, "new")
        XCTAssertTrue(warned.entries[2].message === view.entries[2].message)
        let versions = [try rows([1: "card"], []).merge(into: view, threadId: nil), view].map { $0.entries[0].message.stableVersion }
        XCTAssertNotEqual(versions[0], versions[1], "an open chat draws the warning and takes it away")
        XCTAssertNil(fixture.message(messageId(friend, 1))?.attributes.first { $0 is AssistantMarkAttribute }, "nothing is written into Telegram's database")
        XCTAssertTrue(try rows([9: "not here"], []).merge(into: view, threadId: nil) === view)
    }

    func testAReminderIsAMarkThatFollowsItsTime() throws {
        store([1, 2])
        let view = try view()
        func shown(_ warnings: [Int32: String], _ reminders: [Int32: String]) throws -> Message {
            let rows = try XCTUnwrap(AssistantChatRows(events: [], warnings: warnings, reminders: reminders, chat: friend, peers: [:], texts: .init(media: { _ in "" }, mark: { _ in AssistantMarkAttribute() }), content: \.archivedContent))
            return rows.merge(into: view, threadId: nil).entries[0].message
        }
        func mark(_ message: Message) -> AssistantMarkAttribute? { message.attributes.lazy.compactMap { $0 as? AssistantMarkAttribute }.first }
        let first = try shown([:], [1: "at 18:00"])
        XCTAssertEqual([mark(first)?.title, mark(first)?.badge], ["at 18:00", AssistantChatRows.reminderBadge])
        XCTAssertNotEqual(first.stableVersion, try shown([:], [1: "at 19:00"]).stableVersion, "a postponed reminder is drawn again")
        let both = try shown([1: "card"], [1: "at 18:00"])
        XCTAssertEqual([mark(both)?.title, mark(both)?.badge], ["card\nat 18:00", nil], "a warning keeps its colour")
    }
}
