@testable import HiddenChats
import Postbox
import ProtectedChats
import SwiftSignalKit
@testable import TelegramCore
import XCTest

final class LockedChatsTests: StateSyncTestCase {
    private static let secrets = ["meet me at nine", "Carol Sender", "half written draft", "Secret Topic", "holiday.jpg", "poll question"]

    private let owner = StateSyncFixture.userPeerId(1)
    private let alice = StateSyncFixture.userPeerId(10)
    private let bob = StateSyncFixture.userPeerId(11)
    private let carol = StateSyncFixture.userPeerId(12)

    private let passcode = ValuePromise(false, ignoreRepeated: true)

    override func setUpWithError() throws {
        try super.setUpWithError()
        LockedChats.hasPasscode = { [passcode] _ in passcode.get() }
        retainedPostboxAtCloseReason = "the account of the test keeps its Postbox"
        HiddenChatsStorage.accountManager = fixture.accountManager
        HiddenChatsEntry.shared.protectedPeerIds = { _ in [] }
    }

    private func makeAccount(_ id: PeerId) -> Account {
        let arguments = NetworkInitializationArguments(apiId: 1, apiHash: "", languagesCategory: "", appVersion: "", voipMaxLayer: 0, voipVersions: [], appData: .single(nil), externalRequestVerificationStream: .never(), externalRecaptchaRequestVerification: { _, _ in .never() }, autolockDeadine: .single(nil), encryptionProvider: UnusedEncryptionProvider(), deviceModelName: nil, useBetaFeatures: false, isICloudEnabled: false)
        return Account(accountManager: fixture.accountManager, id: AccountRecordId(rawValue: .random(in: 1 ... .max)), basePath: fixture.basePath, testingEnvironment: true, postbox: fixture.postbox, network: network, networkArguments: arguments, peerId: id, auxiliaryMethods: StateSyncFixture.makeAuxiliaryMethods(), supplementary: true, isSupportUser: false)
    }

    private func setPasscode(_ isOn: Bool) {
        passcode.set(isOn)
    }

    private func makeStore(isOn: Bool = true) -> ProtectedChatsStore {
        let store = ProtectedChatsStore(fixture.accountManager)
        fixture.wait(store.settings |> take(1))
        store.change { $0.isOn = isOn }
        return store
    }

    func testLockedChatsStayInTheListAndAreNotHidden() {
        setPasscode(true)
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        store.setLocked([alice], of: owner)
        fixture.eventually { context.locked.current == [self.alice] }
        XCTAssertTrue(context.current.isVisible(alice))
        XCTAssertTrue(context.current.allowsActivity(from: alice))
        XCTAssertFalse(context.current.opensWithoutHistory(alice))
        XCTAssertTrue(context.locked.contains(alice))
        XCTAssertFalse(context.locked.contains(bob))
        let hidden = fixture.wait(fixture.accountManager.transaction { $0.getSharedData(HiddenChatsStorage.key)?.get(HiddenChatsSharedData.self)?.settings(for: self.owner).peerIds ?? [] })
        XCTAssertEqual(hidden, [])
    }

    func testChangingTheLevelMovesTheChatInBothLists() {
        setPasscode(true)
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        store.setLocked([alice, bob], of: owner)
        fixture.eventually { context.locked.current == [self.alice, self.bob] }
        store.set([alice], of: owner)
        fixture.eventually { context.locked.current == [self.bob] && context.current.hiddenPeerIds == [self.alice] }
        store.setLocked([alice, bob], of: owner)
        fixture.eventually { context.locked.current == [self.alice, self.bob] && context.current.hiddenPeerIds.isEmpty }
        XCTAssertEqual(store.chats(of: owner), [])
    }

    func testNothingIsLockedWithoutAPasscodeOrWithTheSwitchOff() {
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        store.setLocked([alice], of: owner)
        let seen = fixture.observe(context.locked.value)
        seen.wait { $0.last == [] }
        setPasscode(true)
        seen.wait { $0.last == [self.alice] }
        setPasscode(false)
        seen.wait { $0.last == [] }
        XCTAssertFalse(context.locked.contains(alice))
        setPasscode(true)
        seen.wait { $0.last == [self.alice] }
        store.change { $0.isOn = false }
        seen.wait { $0.last == [] }
        XCTAssertEqual(store.locked(of: owner), [alice])
    }

    func testListPerAccountSurvivesARestart() {
        setPasscode(true)
        let store = makeStore()
        store.setLocked([alice], of: owner)
        store.setLocked([carol], of: bob)
        fixture.wait(fixture.accountManager.transaction { _ in })
        let next = ProtectedChatsStore(fixture.accountManager)
        fixture.wait(next.settings |> take(1))
        XCTAssertEqual(next.locked(of: owner), [alice])
        XCTAssertEqual(next.locked(of: bob), [carol])
        let context = HiddenChatsContext.context(for: makeAccount(bob))
        fixture.eventually { context.locked.current == [self.carol] }
    }

    func testUntilTheLinksAreKnownEveryChatCountsAsLocked() {
        setPasscode(true)
        let store = makeStore()
        store.setLocked([alice], of: owner)
        fixture.wait(fixture.accountManager.transaction { _ in })
        let waiting = LockedChats(userId: owner, postbox: fixture.postbox, links: { _ in .never() })
        let ready = LockedChats(userId: owner, postbox: fixture.postbox, links: { _ in .single([:]) })
        fixture.eventually { ready.current == [self.alice] }
        XCTAssertTrue(waiting.contains(bob))
        XCTAssertEqual(waiting.current, [])
        XCTAssertFalse(ready.contains(bob))
    }

    func testSecretChatUpgradedGroupAndDiscussionAreLockedWithTheirChat() {
        setPasscode(true)
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(5))
        let old = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(20)), new = StateSyncFixture.channelPeerId(21)
        let channel = StateSyncFixture.channelPeerId(30), discussion = StateSyncFixture.channelPeerId(31)
        let group = TelegramGroup(id: old, title: "Old", photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: TelegramGroupToChannelMigrationReference(peerId: new, accessHash: 1), creationDate: 0, version: 1)
        fixture.seedPeers([StateSyncFixture.makeUser(id: alice, firstName: "Alice"), group, TelegramSecretChat(id: secret, creationDate: 0, regularPeerId: alice, accessHash: 1, role: .creator, embeddedState: .active, messageAutoremoveTimeout: nil)])
        for (id, title) in [(new, "New"), (channel, "News"), (discussion, "Talk")] { fixture.seedChannel(StateSyncFixture.makeChannel(id: id, accessHash: 1, title: title, isBroadcast: id == channel), state: nil) }
        for peer in [secret, old, new, channel, discussion] { fixture.seedChat(peerId: peer) }
        fixture.wait(fixture.postbox.transaction { transaction in
            transaction.updatePeerCachedData(peerIds: [channel]) { _, current in (current as? CachedChannelData ?? CachedChannelData()).withUpdatedLinkedDiscussionPeerId(.known(discussion)) }
        })
        let store = makeStore(), account = makeAccount(owner), context = HiddenChatsContext.context(for: account)
        store.setLocked([alice, old, channel], of: owner)
        withExtendedLifetime(account) { fixture.eventually { context.locked.current == [self.alice, secret, old, new, channel, discussion] } }
        XCTAssertEqual(context.locked.owners(of: secret), [alice])
        XCTAssertEqual(context.locked.owners(of: new), [old])
        XCTAssertEqual(context.locked.owners(of: discussion), [channel])
        XCTAssertEqual(context.locked.owners(of: bob), [])
        store.setLocked([secret], of: owner)
        fixture.eventually { context.locked.current == [secret] }
        XCTAssertFalse(context.locked.contains(alice))
    }

    private func message(in chat: Peer, author: Peer, timestamp: Int32, peers: [Peer] = []) -> EngineMessage {
        var all = SimpleDictionary<PeerId, Peer>()
        for peer in peers + [chat, author] { all[peer.id] = peer }
        let file = TelegramMediaFile(fileId: MediaId(namespace: 0, id: 7), partialReference: nil, resource: LocalFileMediaResource(fileId: 7), previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "image/jpeg", size: 1, attributes: [.FileName(fileName: "holiday.jpg")], alternativeRepresentations: [])
        return EngineMessage(Message(stableId: 9, stableVersion: 3, id: MessageId(peerId: chat.id, namespace: Namespaces.Message.Cloud, id: 77), globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: 4, timestamp: timestamp, flags: [], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: MessageForwardInfo(author: author, source: nil, sourceMessageId: nil, date: 0, authorSignature: "Carol Sender", psaType: nil, flags: []), author: author, text: "meet me at nine", attributes: [], media: [file], peers: all, associatedMessages: SimpleDictionary(), associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: Message.AssociatedThreadInfo(title: "Secret Topic", icon: nil, iconColor: 0, isClosed: false), associatedStories: [:]))
    }

    private func item(_ chat: Peer, message: EngineMessage?, timestamp: Int32, unread: Int32 = 4) -> EngineChatList.Item {
        let peers = SimpleDictionary<PeerId, Peer>([chat.id: chat])
        let topic = EngineChatList.ForumTopicData(id: 4, title: "Secret Topic", iconFileId: nil, iconColor: 0, maxOutgoingReadMessageId: MessageId(peerId: chat.id, namespace: 0, id: 1), isUnread: true, threadPeer: nil)
        let state = CombinedPeerReadState(states: [(Namespaces.Message.Cloud, .idBased(maxIncomingReadId: 1, maxOutgoingReadId: 77, maxKnownId: 77, count: unread, markedUnread: false))])
        return EngineChatList.Item(id: .chatList(chat.id), index: .chatList(ChatListIndex(pinningIndex: nil, messageIndex: MessageIndex(id: MessageId(peerId: chat.id, namespace: Namespaces.Message.Cloud, id: 77), timestamp: timestamp))), messages: message.map { [$0] } ?? [], readCounters: EnginePeerReadCounters(state: state, isMuted: false), isMuted: true, draft: .init(text: "half written draft", entities: []), threadData: nil, renderedPeer: EngineRenderedPeer(RenderedPeer(peerId: chat.id, peers: peers, associatedMedia: [:])), presence: EnginePeer.Presence(status: .present(until: .max), lastActivity: 0), hasUnseenMentions: true, hasUnseenReactions: true, hasUnseenPollVotes: true, forumTopicData: topic, topForumTopicItems: [topic], hasFailed: true, isContact: true, autoremoveTimeout: 60, storyStats: nil, displayAsTopicList: false, isPremiumRequiredToMessage: false, mediaDraftContentType: .audio)
    }

    private func texts(_ value: Any) -> String {
        var result = ""
        dump(value, to: &result)
        return result
    }

    func testCoveredRowsHoldNothingOfAMessage() {
        let sender = StateSyncFixture.makeUser(id: carol, firstName: "Carol Sender")
        let user = StateSyncFixture.makeUser(id: alice, firstName: "Alice")
        let group = TelegramGroup(id: PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(20)), title: "Group", photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: nil, creationDate: 0, version: 1)
        let forum = StateSyncFixture.makeChannel(id: StateSyncFixture.channelPeerId(21), accessHash: 1, title: "Forum", isBroadcast: false)
        let channel = StateSyncFixture.makeChannel(id: StateSyncFixture.channelPeerId(22), accessHash: 1, title: "Channel", isBroadcast: true)
        let secret = TelegramSecretChat(id: PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(5)), creationDate: 0, regularPeerId: alice, accessHash: 1, role: .creator, embeddedState: .active, messageAutoremoveTimeout: nil)
        let chats: [Peer] = [user, group, forum, channel, secret]
        let items = chats.enumerated().map { item($0.element, message: message(in: $0.element, author: sender, timestamp: 1_000 + Int32($0.offset)), timestamp: 2_000 - Int32($0.offset)) }
        for secret in Self.secrets.dropLast() { XCTAssertTrue(texts(items[0]).contains(secret), "the test would not notice \(secret)") }
        let list = EngineChatList(items: items, groupItems: [], additionalItems: [], hasEarlier: true, hasLater: false, isLoading: false)
        let covered = LockedChats.cover(list, Set(chats.map(\.id)))
        let written = texts(covered)
        for secret in Self.secrets { XCTAssertFalse(written.contains(secret), secret) }
        XCTAssertFalse(written.contains(carol.description))
        XCTAssertEqual(covered.items.map(\.index), items.map(\.index))
        XCTAssertEqual(covered.items.map(\.id), items.map(\.id))
        XCTAssertEqual(covered.items.map { $0.readCounters?.count }, items.map { $0.readCounters?.count })
        XCTAssertEqual(covered.items.map(\.renderedPeer), items.map(\.renderedPeer))
        XCTAssertTrue(covered.hasEarlier)
        for (item, source) in zip(covered.items, items) {
            XCTAssertTrue(LockedChats.isCovered(item))
            XCTAssertTrue(LockedChats.showsLock(item))
            XCTAssertEqual(item.messages.count, 1)
            XCTAssertEqual(item.messages.first?.timestamp, source.messages.first?.timestamp)
            XCTAssertEqual(item.messages.first?.flags, [.Incoming])
            XCTAssertNil(item.messages.first?.author)
            XCTAssertFalse(item.hasUnseenMentions || item.hasUnseenReactions || item.hasUnseenPollVotes || item.hasFailed)
            XCTAssertNil(item.presence)
        }
        let lengths = Set(covered.items.compactMap { $0.messages.first?.text.count })
        XCTAssertEqual(lengths.count, 1)
    }

    func testAChatWithoutMessagesLooksLikeEveryOtherLockedChat() {
        let user = StateSyncFixture.makeUser(id: alice, firstName: "Alice")
        let list = EngineChatList(items: [item(user, message: nil, timestamp: 2_000)], groupItems: [], additionalItems: [], hasEarlier: false, hasLater: false, isLoading: false)
        let covered = LockedChats.cover(list, [alice])
        XCTAssertTrue(LockedChats.showsLock(covered.items[0]))
        XCTAssertEqual(covered.items[0].messages.first?.timestamp, 2_000)
        XCTAssertFalse(texts(covered).contains("half written draft"))
    }

    func testOtherRowsAndAnEmptyListOfLockedChatsStayTheSameObjects() {
        let user = StateSyncFixture.makeUser(id: alice, firstName: "Alice"), other = StateSyncFixture.makeUser(id: bob, firstName: "Bob")
        let items = [user, other].map { item($0, message: message(in: $0, author: $0, timestamp: 1), timestamp: 1) }
        let group = EngineChatList.GroupItem(id: .archive, topMessage: message(in: other, author: other, timestamp: 1), items: [], unreadCount: 2)
        let list = EngineChatList(items: items, groupItems: [group], additionalItems: [], hasEarlier: false, hasLater: false, isLoading: false)
        XCTAssertTrue(LockedChats.cover(list, []) === list)
        let covered = LockedChats.cover(list, [alice])
        XCTAssertFalse(covered.items[0] === items[0])
        XCTAssertTrue(covered.items[1] === items[1])
        XCTAssertTrue(covered.groupItems[0] === group)
        XCTAssertFalse(LockedChats.isCovered(covered.items[1]))
    }

    func testArchiveRowAndPromotedChatAreCovered() {
        let user = StateSyncFixture.makeUser(id: alice, firstName: "Alice"), sender = StateSyncFixture.makeUser(id: carol, firstName: "Carol Sender")
        let row = item(user, message: message(in: user, author: sender, timestamp: 5), timestamp: 5)
        let group = EngineChatList.GroupItem(id: .archive, topMessage: message(in: user, author: sender, timestamp: 5), items: [.init(peer: row.renderedPeer, isUnread: true)], unreadCount: 2)
        let list = EngineChatList(items: [], groupItems: [group], additionalItems: [.init(item: row, promoInfo: .init(content: .proxy))], hasEarlier: false, hasLater: false, isLoading: false)
        let covered = LockedChats.cover(list, [alice]), written = texts(covered)
        for secret in Self.secrets { XCTAssertFalse(written.contains(secret), secret) }
        XCTAssertEqual(covered.groupItems[0].unreadCount, 2)
        XCTAssertEqual(covered.groupItems[0].items.count, 1)
        XCTAssertEqual(covered.groupItems[0].topMessage?.timestamp, 5)
        XCTAssertEqual(covered.groupItems[0].topMessage?.enginePeers[alice], EnginePeer(user))
    }

    func testCommunityWithALastMessageFromALockedChatIsCoveredWithoutALock() {
        let community = TelegramCommunity(id: StateSyncFixture.channelPeerId(40), accessHash: nil, title: "Community", photo: [], creationDate: 0, participationStatus: .member, flags: [], collapsedInDialogs: nil, adminRights: nil, defaultBannedRights: nil)
        let child = StateSyncFixture.makeChannel(id: StateSyncFixture.channelPeerId(41), accessHash: 1, title: "Hidden Child", isBroadcast: false), sender = StateSyncFixture.makeUser(id: carol, firstName: "Carol Sender")
        let list = EngineChatList(items: [item(community, message: message(in: child, author: sender, timestamp: 5), timestamp: 5)], groupItems: [], additionalItems: [], hasEarlier: false, hasLater: false, isLoading: false)
        let covered = LockedChats.cover(list, [child.id]), written = texts(covered)
        for secret in Self.secrets + ["Hidden Child"] { XCTAssertFalse(written.contains(secret), secret) }
        XCTAssertTrue(LockedChats.isCovered(covered.items[0]))
        XCTAssertFalse(LockedChats.showsLock(covered.items[0]))
        XCTAssertFalse(LockedChats.isCovered(LockedChats.cover(list, [alice]).items[0]))
    }
}
