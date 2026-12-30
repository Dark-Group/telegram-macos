import Foundation
import XCTest
import SwiftSignalKit
import Postbox
import TelegramApi
@testable import TelegramCore

final class AssistantHookTests: StateSyncTestCase {
    private struct Seen: Equatable {
        var change: String
        var id: MessageId
        var old: String
        var new: String?
    }

    private let seen = Atomic<[Seen]>(value: [])
    private let transactionMs = Atomic<Double>(value: 0)

    override func setUpWithError() throws {
        try super.setUpWithError()
        AssistantMessageHook.observer = { [seen] transaction, _, change, messages in
            _ = seen.modify { current in
                current + messages.map { message in
                    switch change {
                    case .deleted: return Seen(change: "deleted", id: message.id, old: message.text)
                    case .missing: return Seen(change: "missing", id: message.id, old: message.text)
                    case let .edited(updated): return Seen(change: "edited", id: message.id, old: message.text, new: updated.text)
                    }
                }
            }
        }
    }

    override func tearDown() {
        AssistantMessageHook.observer = nil
        super.tearDown()
    }

    private func result() -> [Seen] { return seen.with { $0 } }

    private func seedPrivate(_ ids: ClosedRange<Int32>, user: Int64 = 500) -> PeerId {
        let peerId = seedUserChat(user)
        for id in ids { fixture.storeMessage(peerId: peerId, id: id, timestamp: baseDate + id, authorId: peerId, text: "text \(id)") }
        return peerId
    }

    private func seedGroup(_ ids: ClosedRange<Int32>, invalidatedPts: Int32? = nil) -> PeerId {
        let peerId = StateSyncFixture.channelPeerId(301)
        fixture.seedChannel(StateSyncFixture.makeChannel(id: peerId, accessHash: 1, title: "G", isBroadcast: false), state: ChannelState(pts: 60, invalidatedPts: invalidatedPts, synchronizedUntilMessageId: nil))
        fixture.seedChat(peerId: peerId)
        for id in ids { fixture.storeMessage(peerId: peerId, id: id, timestamp: baseDate + id, authorId: nil, text: "text \(id)") }
        fixture.removeAllHoles(peerId: peerId)
        return peerId
    }

    private func push(_ updates: [Api.Update]) {
        server.push(StateSyncApi.updates(updates, users: [StateSyncApi.user(id: 500, firstName: "U500")], date: baseDate + 20, seq: 0))
        drainOperationQueue()
    }

    func testDeletionInAPrivateChat() {
        let chat = seedPrivate(1 ... 3)
        launchIdle()
        push([.updateDeleteMessages(.init(messages: [1, 3, 99], pts: 103, ptsCount: 3))])
        XCTAssertEqual(result(), [Seen(change: "deleted", id: messageId(chat, 1), old: "text 1"), Seen(change: "deleted", id: messageId(chat, 3), old: "text 3")])
        XCTAssertNil(fixture.message(messageId(chat, 1)))
        XCTAssertNotNil(fixture.message(messageId(chat, 2)))
    }

    func testDeletionInASupergroup() {
        let chat = seedGroup(1 ... 3)
        launchIdle()
        push([StateSyncApi.updateDeleteChannelMessages(channelId: 301, messages: [2], pts: 61, ptsCount: 1)])
        XCTAssertEqual(result(), [Seen(change: "deleted", id: messageId(chat, 2), old: "text 2")])
        XCTAssertNil(fixture.message(messageId(chat, 2)))
    }

    func testEditedTwice() {
        let chat = seedPrivate(1 ... 1)
        launchIdle()
        push([.updateEditMessage(.init(message: StateSyncApi.privateMessage(id: 1, peerUserId: 500, fromUserId: 500, date: baseDate + 1, text: "second", editDate: baseDate + 5), pts: 101, ptsCount: 1))])
        push([.updateEditMessage(.init(message: StateSyncApi.privateMessage(id: 1, peerUserId: 500, fromUserId: 500, date: baseDate + 1, text: "third", editDate: baseDate + 6), pts: 102, ptsCount: 1))])
        XCTAssertEqual(result(), [Seen(change: "edited", id: messageId(chat, 1), old: "text 1", new: "second"), Seen(change: "edited", id: messageId(chat, 1), old: "second", new: "third")])
        XCTAssertEqual(fixture.message(messageId(chat, 1))?.text, "third")
    }

    func testDeletionAndEditMadeWhileTheAppWasClosed() {
        let chat = seedPrivate(1 ... 2)
        fixture.seedAccount(state: state(pts: 100))
        makeStateManager()
        server.on(Name.getDifference, .result(StateSyncApi.difference(otherUpdates: [
            .updateEditMessage(.init(message: StateSyncApi.privateMessage(id: 2, peerUserId: 500, fromUserId: 500, date: baseDate + 2, text: "changed", editDate: baseDate + 5), pts: 101, ptsCount: 1)),
            .updateDeleteMessages(.init(messages: [1], pts: 102, ptsCount: 1)),
        ], users: [StateSyncApi.user(id: 500, firstName: "U500")], state: StateSyncApi.state(pts: 102, qts: 5, date: baseDate + 10, seq: 10))))
        fixture.resetStateManager()
        isUpdating.wait { $0.last == false }
        drainOperationQueue()
        XCTAssertEqual(Set(result().map(\.change)), ["edited", "deleted"])
        XCTAssertEqual(Set(result().map(\.old)), ["text 1", "text 2"])
        XCTAssertNil(fixture.message(messageId(chat, 1)))
    }

    func testMessagesFoundMissingAfterALongAbsence() {
        let chat = seedPrivate(1 ... 2)
        let mediaBox = fixture.postbox.mediaBox
        fixture.transaction { transaction -> Void in
            deleteStoredMessagesAsReceivedDeletion(transaction: transaction, mediaBox: mediaBox, ids: [self.messageId(chat, 1)])
        }
        XCTAssertEqual(result(), [Seen(change: "missing", id: messageId(chat, 1), old: "text 1")])
    }

    func testASupergroupCheckedAfterALongAbsence() throws {
        try XCTSkipUnless(StateSyncFixture.useLeanSyncCore, "this path runs only on the Lean sync core")
        let chat = seedGroup(10 ... 11, invalidatedPts: 60)
        launchIdle()
        let chats = [StateSyncApi.broadcastChannel(id: 301, title: "G")]
        server.on("messages.getHistory", .result(StateSyncApi.channelMessages(pts: 60, [StateSyncApi.channelPost(id: 10, channelId: 301, date: baseDate + 10, text: "changed", editDate: baseDate + 30)], chats: chats)))
        server.on(Name.channelsGetMessages, .result(StateSyncApi.channelMessages(pts: 60, [], chats: chats)))
        let queue = Queue(name: "AssistantHookTests")
        let contexts = HistoryViewStateValidationContexts(queue: queue, postbox: fixture.postbox, network: network, accountPeerId: StateSyncFixture.accountPeerId, stateManager: stateManager)
        let location = ChatLocationInput.peer(peerId: chat, threadId: nil)
        let disposable = fixture.postbox.aroundMessageHistoryViewForLocation(location, anchor: .upperBound, ignoreMessagesInTimestampRange: nil, ignoreMessageIds: Set(), count: 50, fixedCombinedReadStates: nil, topTaggedMessageIdNamespaces: [], tag: nil, appendMessagesFromTheSameGroup: false, namespaces: .not(Namespaces.Message.allNonRegular), orderStatistics: [], additionalData: [.peerChatState(chat)]).start(next: { view, _, _ in
            queue.async { contexts.updateView(id: 1, view: view, location: location) }
        })
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline && fixture.message(messageId(chat, 11)) != nil {
            server.flush()
            Thread.sleep(forTimeInterval: 0.01)
        }
        disposable.dispose()
        queue.sync { contexts.updateView(id: 1, view: nil, location: location) }
        XCTAssertEqual(result(), [Seen(change: "edited", id: messageId(chat, 10), old: "text 10", new: "changed"), Seen(change: "missing", id: messageId(chat, 11), old: "text 11")])
    }

    func testOwnDeletionInThisAppIsNotOffered() {
        let chat = seedPrivate(1 ... 2)
        launchIdle()
        let manager = stateManager
        let postbox: Postbox = fixture.postbox
        fixture.transaction { transaction -> Void in
            deleteMessagesInteractively(transaction: transaction, stateManager: manager, postbox: postbox, messageIds: [self.messageId(chat, 1)], type: .forEveryone, removeIfPossiblyDelivered: true)
        }
        _ = fixture.wait(_internal_clearHistoryInteractively(postbox: postbox, peerId: chat, threadId: nil, type: .forEveryone) |> then(.single(Void())))
        push([.updateDeleteMessages(.init(messages: [1, 2], pts: 102, ptsCount: 2))])
        XCTAssertNil(fixture.message(messageId(chat, 1)))
        XCTAssertEqual(result().filter { !$0.old.isEmpty }, [])
    }

    func testAThousandDeletionsWithAndWithoutTheHook() {
        var times: [String: [Double]] = [:]
        for round in 0 ..< 3 {
            for (name, observer) in [("off", nil), ("on", AssistantMessageHook.observer)] {
                rebuildFixture()
                AssistantMessageHook.observer = observer
                let chat = seedUserChat(500)
                let mediaBox = fixture.postbox.mediaBox
                fixture.transaction { transaction -> Void in
                    let messages = (1 ... 1_000).map { id in
                        StoreMessage(id: MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: self.baseDate + id, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: chat, text: "text \(id)", attributes: [], media: [])
                    }
                    _ = transaction.addMessages(messages, location: .UpperHistoryBlock)
                }
                let ids = (1 ... 1_000).map { MessageId(peerId: chat, namespace: Namespaces.Message.Cloud, id: $0) }
                let ms = fixture.transaction { transaction -> Double in
                    let began = CFAbsoluteTimeGetCurrent()
                    deleteStoredMessagesAsReceivedDeletion(transaction: transaction, mediaBox: mediaBox, ids: ids)
                    return (CFAbsoluteTimeGetCurrent() - began) * 1_000
                }
                times[name, default: []].append(ms ?? -1)
                _ = round
            }
        }
        print("HOOKTIME", times.mapValues { $0.map { Int($0) } })
        XCTAssertEqual(result().count, 3_000)
    }
}
