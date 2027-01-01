@testable import HiddenChats
import Postbox
import ProtectedChats
import SwiftSignalKit
@testable import TelegramCore
import XCTest

final class QuietChatsTests: StateSyncTestCase {
    private let owner = StateSyncFixture.userPeerId(1)
    private let alice = StateSyncFixture.userPeerId(10)
    private let group = StateSyncFixture.channelPeerId(20)
    private let news = StateSyncFixture.channelPeerId(21)
    private let cloud = Namespaces.Message.Cloud

    override func setUpWithError() throws {
        try super.setUpWithError()
        retainedPostboxAtCloseReason = "the account of the test keeps its Postbox"
        HiddenChatsStorage.accountManager = fixture.accountManager
        HiddenChatsEntry.shared.protectedPeerIds = { _ in [] }
        QuietChats.newMessages = { "New messages" }
        QuietChats.start()
    }

    private func makeAccount() -> Account {
        let arguments = NetworkInitializationArguments(apiId: 1, apiHash: "", languagesCategory: "", appVersion: "", voipMaxLayer: 0, voipVersions: [], appData: .single(nil), externalRequestVerificationStream: .never(), externalRecaptchaRequestVerification: { _, _ in .never() }, autolockDeadine: .single(nil), encryptionProvider: UnusedEncryptionProvider(), deviceModelName: nil, useBetaFeatures: false, isICloudEnabled: false)
        return Account(accountManager: fixture.accountManager, id: AccountRecordId(rawValue: .random(in: 1 ... .max)), basePath: fixture.basePath, testingEnvironment: true, postbox: fixture.postbox, network: network, networkArguments: arguments, peerId: owner, auxiliaryMethods: StateSyncFixture.makeAuxiliaryMethods(), supplementary: true, isSupportUser: false)
    }

    private func seedGroup(_ id: PeerId, status: TelegramChannelParticipationStatus = .member, read: Int32 = 10, known: Int32 = 15, messages: ClosedRange<Int32> = 11 ... 15, mention: Int32? = nil) {
        fixture.seedPeers([StateSyncFixture.makeUser(id: alice, firstName: "Alice")])
        fixture.seedChannel(StateSyncFixture.makeChannel(id: id, accessHash: 1, title: "Work", participationStatus: status, isBroadcast: false), state: nil)
        fixture.seedChat(peerId: id)
        count(id, upTo: messages.lowerBound - 1)
        for message in messages { store(id, message, mention: message == mention) }
        fixture.removeAllHoles(peerId: id)
        fixture.seedReadState(peerId: id, maxIncomingReadId: read, maxOutgoingReadId: 0, maxKnownId: known, count: known - read)
    }

    private func store(_ chat: PeerId, _ id: Int32, mention: Bool = false, topic: Int64? = 1) {
        let attributes: [MessageAttribute] = mention ? [ConsumablePersonalMentionMessageAttribute(consumed: false, pending: false)] : []
        let message = StoreMessage(id: MessageId(peerId: chat, namespace: cloud, id: id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: topic, timestamp: baseDate + id, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: alice, text: "check something in mobile \(id)", attributes: attributes, media: [])
        fixture.transaction { _ = $0.addMessages([message], location: .UpperHistoryBlock) }
    }

    private func count(_ chat: PeerId, topic: Int64? = nil, upTo top: Int32, mentions: Int32 = 0, isConfirmed: Bool = true) {
        fixture.transaction { $0.resetMessageCounter(MessageCounterKey(peerId: chat, threadId: topic, kind: .mention), holeUpperBound: top, count: mentions, confirmed: isConfirmed, answerMessageIds: []) }
    }

    private func eventually(file: StaticString = #filePath, line: UInt = #line, _ isMet: () -> Bool) {
        let end = Date().addingTimeInterval(10)
        while Date() < end {
            if isMet() { return }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTFail("condition not met in 10 s", file: file, line: line)
    }

    private func plan(_ chats: PeerId...) -> QuietPlan {
        return fixture.wait(fixture.postbox.transaction { QuietPlan($0, chats) })!
    }

    private func step(_ chat: PeerId, _ id: Int32) -> QuietPlan.Step {
        return step(chat, id, sentAt: id)
    }

    private func step(_ chat: PeerId, _ id: Int32, topic: Int64? = nil, sentAt: Int32) -> QuietPlan.Step {
        return QuietPlan.Step(place: .init(chat: chat, topic: topic), index: MessageIndex(id: MessageId(peerId: chat, namespace: cloud, id: id), timestamp: baseDate + sentAt))
    }

    private func unread(_ chat: PeerId) -> Int32? {
        return fixture.combinedReadState(chat)?.count
    }

    private func mentions(_ chat: PeerId, topic: Int64? = nil) -> Int32 {
        return fixture.wait(fixture.postbox.transaction { $0.getMessageCounterStats(MessageCounterKey(peerId: chat, threadId: topic, kind: .mention))?.count ?? 0 })!
    }

    private func choose(_ chats: [PeerId], _ level: QuietChats.Level?) {
        QuietChats.change { settings in
            settings.isOn = true
            settings.set(chats.map { $0.toInt64() }, to: level, account: self.owner.toInt64())
        }
    }

    func testReadsTheWholeChatAndKeepsItsMessages() {
        seedGroup(group)
        let account = makeAccount()
        XCTAssertEqual(plan(group).steps, [step(group, 15)])
        XCTAssertEqual(plan(group).held, 0)
        QuietPlan.carryOut(plan(group).steps, account)
        eventually { self.unread(self.group) == 0 }
        XCTAssertEqual(plan(group).steps, [])
        XCTAssertEqual(fixture.message(MessageId(peerId: group, namespace: cloud, id: 12))?.text, "check something in mobile 12")
    }

    func testStopsBeforeAMentionAndKeepsIt() {
        seedGroup(group, mention: 13)
        XCTAssertEqual(mentions(group), 1)
        XCTAssertEqual(plan(group).steps, [step(group, 12)])
        XCTAssertEqual(plan(group).held, 1)
        let account = makeAccount()
        QuietPlan.carryOut(plan(group).steps, account)
        eventually { self.unread(self.group) == 3 }
        XCTAssertEqual(plan(group).steps, [])
        XCTAssertEqual(plan(group).held, 1)
        XCTAssertEqual(mentions(group), 1)
        store(group, 16)
        fixture.seedReadState(peerId: group, maxIncomingReadId: 12, maxOutgoingReadId: 0, maxKnownId: 16, count: 4)
        XCTAssertEqual(plan(group).steps, [])
    }

    func testAMentionThatTheUserHasPassedDoesNotHoldTheChat() {
        seedGroup(group, read: 13, mention: 12)
        XCTAssertEqual(mentions(group), 1)
        XCTAssertEqual(plan(group).steps, [step(group, 15)])
    }

    func testNothingIsReadWhileThePlaceOfAMentionIsNotKnown() {
        seedGroup(group)
        count(group, upTo: 15, mentions: 1)
        XCTAssertEqual(plan(group).steps, [])
        XCTAssertEqual(plan(group).held, 1)
        XCTAssertEqual(plan(group).unknown, [])
        count(group, upTo: 15)
        XCTAssertEqual(plan(group).steps, [step(group, 15)])
    }

    func testNothingIsReadUntilTheServerHasConfirmedTheMentions() {
        seedGroup(group)
        let key = MessageCounterKey(peerId: group, threadId: nil, kind: .mention)
        count(group, upTo: 15, isConfirmed: false)
        XCTAssertEqual(plan(group).steps, [])
        XCTAssertEqual(plan(group).unknown, [key])
        let reader = QuietReader(makeAccount(), first: 0.05, pause: 0.05) { [] }
        choose([group], .readsItself)
        eventually { QuietChats.isQuiet(self.group, of: self.owner) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(unread(group), 5)
        count(group, upTo: 15)
        eventually { self.unread(self.group) == 0 }
        withExtendedLifetime(reader) {}
    }

    func testAGroupWithoutACounterWaitsAndAChannelDoesNot() {
        fixture.seedChannel(StateSyncFixture.makeChannel(id: news, accessHash: 1, title: "News"), state: nil)
        let other = StateSyncFixture.channelPeerId(22)
        fixture.seedChannel(StateSyncFixture.makeChannel(id: other, accessHash: 1, title: "Work", isBroadcast: false), state: nil)
        for chat in [news, other] {
            fixture.seedChat(peerId: chat)
            store(chat, 15)
            fixture.seedReadState(peerId: chat, maxIncomingReadId: 10, maxOutgoingReadId: 0, maxKnownId: 15, count: 1)
        }
        XCTAssertEqual(plan(news, other).steps, [step(news, 15)])
        XCTAssertEqual(plan(news, other).held, 1)
        XCTAssertEqual(plan(news, other).unknown, [MessageCounterKey(peerId: other, threadId: nil, kind: .mention)])
    }

    func testReadsAChannelUpToTheNewestMessageOfTheServerButAGroupOnlyWhatIsStored() {
        fixture.seedChannel(StateSyncFixture.makeChannel(id: news, accessHash: 1, title: "News"), state: nil)
        fixture.seedChat(peerId: news)
        store(news, 15)
        fixture.seedReadState(peerId: news, maxIncomingReadId: 10, maxOutgoingReadId: 0, maxKnownId: 20, count: 5)
        XCTAssertEqual(plan(news).steps, [step(news, 20, sentAt: 15)])
        seedGroup(group, known: 20)
        XCTAssertEqual(plan(group).steps, [step(group, 15)])
        XCTAssertEqual(plan(group).held, 1)
        XCTAssertEqual(plan(group).unknown, [MessageCounterKey(peerId: group, threadId: nil, kind: .mention)])
    }

    func testACounterThatIsNotConfirmedHoldsTheChatAlsoWithoutAGap() {
        seedGroup(group)
        let key = MessageCounterKey(peerId: group, threadId: nil, kind: .mention)
        XCTAssertEqual(plan(group).steps, [step(group, 15)])
        fixture.transaction { $0.setMessageCounterConfirmed(key, confirmed: false) }
        XCTAssertEqual(fixture.wait(fixture.postbox.transaction { $0.getMessageCounterHoles(key) }), [])
        XCTAssertEqual(plan(group).steps, [])
        XCTAssertEqual(plan(group).unknown, [key])
    }

    func testLeavesOutSecretChatsMarkedChatsAndChannelsThatWereLeft() {
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(5))
        fixture.seedPeers([TelegramSecretChat(id: secret, creationDate: 0, regularPeerId: alice, accessHash: 1, role: .creator, embeddedState: .active, messageAutoremoveTimeout: nil)])
        fixture.seedReadState(peerId: secret, maxIncomingReadId: 1, maxOutgoingReadId: 0, maxKnownId: 5, count: 4)
        seedGroup(news, status: .left)
        seedGroup(group)
        fixture.transaction { $0.applyMarkUnread(peerId: self.group, namespace: self.cloud, value: true, interactive: false) }
        XCTAssertEqual(plan(group, news, secret, alice), plan())
    }

    func testReadsEveryTopicButTheOneWithAMention() {
        seedGroup(group, read: 0, known: 1, messages: 1 ... 1)
        fixture.transaction { transaction in
            transaction.updatePeersInternal([transaction.getPeer(self.group) as! TelegramChannel]) { _, peer in (peer as? TelegramChannel)?.withUpdatedFlags([.isForum]) }
        }
        let topics = Int64(1) ... 25
        for topic in topics {
            count(group, topic: topic, upTo: 100)
            store(group, 100 + Int32(topic), mention: topic == 3, topic: topic)
        }
        fixture.transaction { transaction in
            for topic in topics {
                let data = MessageHistoryThreadData(creationDate: 0, isOwnedByMe: false, author: self.alice, info: .init(title: "Topic \(topic)", icon: nil, iconColor: 0), incomingUnreadCount: 1, isMarkedUnread: topic == 7, maxIncomingReadId: 100, maxKnownMessageId: 200, maxOutgoingReadId: 0, isClosed: false, isHidden: false, notificationSettings: .defaultSettings, isMessageFeeRemoved: false)
                transaction.setMessageHistoryThreadInfo(peerId: self.group, threadId: topic, info: StoredMessageHistoryThreadInfo(data))
            }
        }
        let found = plan(group)
        XCTAssertEqual(found.steps.count, 23)
        XCTAssertEqual(found.held, 1)
        XCTAssertEqual(Set(found.steps.compactMap(\.place.topic)), Set(topics).subtracting([3, 7]))
        XCTAssertTrue(found.steps.contains(step(group, 125, topic: 25, sentAt: 125)))
        let account = makeAccount()
        QuietPlan.carryOut(found.steps, account)
        eventually { self.plan(self.group).steps.isEmpty }
        XCTAssertEqual(mentions(group, topic: 3), 1)
        XCTAssertEqual(plan(group).held, 1)
        count(group, topic: 3, upTo: 200, mentions: 1)
        XCTAssertEqual(plan(group).steps, [])
    }

    func testReaderReadsOnlyChosenChatsAndWaitsForTheOneOnTheScreen() {
        seedGroup(group)
        seedGroup(news)
        let account = makeAccount(), shown = Atomic<Set<PeerId>>(value: [news])
        let reader = QuietReader(account, first: 0.05, pause: 0.05) { shown.with { $0 } }
        choose([group, news], .readsItself)
        eventually { self.unread(self.group) == 0 }
        XCTAssertEqual(unread(news), 5)
        _ = shown.swap([])
        eventually { self.unread(self.news) == 0 }
        choose([group], .showsNothing)
        eventually { QuietChats.isSilent(self.group, of: self.owner) }
        for chat in [group, news] {
            store(chat, 16)
            fixture.seedReadState(peerId: chat, maxIncomingReadId: 15, maxOutgoingReadId: 0, maxKnownId: 16, count: 1)
        }
        eventually { self.unread(self.news) == 0 }
        XCTAssertEqual(unread(group), 1)
        withExtendedLifetime(reader) {}
    }

    func testAChatThatTheServerCallsUnreadAgainIsNotReadForever() {
        seedGroup(group)
        let reader = QuietReader(makeAccount(), first: 0.02, pause: 0.02) { [] }
        choose([group], .readsItself)
        eventually { self.unread(self.group) == 0 }
        fixture.seedReadState(peerId: group, maxIncomingReadId: 10, maxOutgoingReadId: 0, maxKnownId: 15, count: 5)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(unread(group), 5)
        store(group, 16)
        fixture.seedReadState(peerId: group, maxIncomingReadId: 10, maxOutgoingReadId: 0, maxKnownId: 16, count: 6)
        eventually { self.unread(self.group) == 0 }
        withExtendedLifetime(reader) {}
    }

    func testOneClickReadsBothKindsAndCountsWhatIsLeft() {
        let account = makeAccount(), other = StateSyncFixture.channelPeerId(22)
        seedGroup(group)
        seedGroup(news, mention: 13)
        seedGroup(other)
        fixture.seedChat(peerId: alice)
        store(alice, 15, topic: nil)
        fixture.seedReadState(peerId: alice, maxIncomingReadId: 10, maxOutgoingReadId: 0, maxKnownId: 15, count: 1)
        choose([alice, news], .showsNothing)
        eventually { QuietChats.isQuiet(self.news, of: self.owner) }
        let reader = QuietReader(account, first: 0.05, pause: 0.05) { [self.group] }
        choose([group], .readsItself)
        eventually { QuietChats.isQuiet(self.group, of: self.owner) }
        XCTAssertEqual(fixture.wait(QuietReader.readAll(account)), 1)
        eventually { self.unread(self.group) == 0 && self.unread(self.alice) == 0 && self.unread(self.news) == 3 }
        XCTAssertEqual(mentions(news), 1)
        XCTAssertEqual(unread(other), 5)
        withExtendedLifetime(reader) {}
    }

    func testOneClickFollowsWhenTheServerConfirmsTheMentions() {
        seedGroup(group)
        count(group, upTo: 15, isConfirmed: false)
        choose([group], .showsNothing)
        eventually { QuietChats.isSilent(self.group, of: self.owner) }
        let account = makeAccount(), reader = QuietReader(account, first: 0.05, pause: 0.05) { [] }
        eventually { QuietReader.hasUnread(self.owner) }
        XCTAssertEqual(fixture.wait(QuietReader.readAll(account)), 0)
        XCTAssertEqual(unread(group), 5)
        count(group, upTo: 15)
        eventually { self.unread(self.group) == 0 }
        eventually { !QuietReader.hasUnread(self.owner) }
        withExtendedLifetime(reader) {}
    }

    func testReaderTakesManyChatsInPasses() {
        let chats = (100 ..< 125).map { StateSyncFixture.channelPeerId($0) }
        for chat in chats { seedGroup(chat, messages: 15 ... 15) }
        let account = makeAccount()
        choose(chats, .readsItself)
        eventually { QuietChats.isQuiet(chats[0], of: self.owner) }
        let reader = QuietReader(account, first: 0.05, pause: 1) { [] }
        eventually { chats.contains { self.unread($0) == 0 } }
        XCTAssertLessThanOrEqual(chats.filter { unread($0) == 0 }.count, 10)
        eventually { chats.allSatisfy { self.unread($0) == 0 } }
        withExtendedLifetime(reader) {}
    }

    func testSwitchedOffNothingIsQuiet() {
        seedGroup(group)
        choose([group], .readsItself)
        QuietChats.change { $0.isOn = false }
        eventually { !QuietChats.current.isOn && QuietChats.current.hasChats(.readsItself) }
        let reader = QuietReader(makeAccount(), first: 0.01, pause: 0.01) { [] }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(unread(group), 5)
        XCTAssertFalse(QuietChats.isQuiet(group, of: owner))
        XCTAssertEqual(fixture.wait(QuietChats.chats(of: owner, .readsItself) |> take(1)), [])
        withExtendedLifetime(reader) {}
    }

    func testAGroupThatMovedKeepsItsLevel() {
        let old = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(20))
        let basic = { (moved: TelegramGroupToChannelMigrationReference?) in TelegramGroup(id: old, title: "Old", photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: moved, creationDate: 0, version: 1) }
        fixture.seedPeers([basic(nil)])
        choose([old], .showsNothing)
        eventually { QuietChats.isSilent(old, of: self.owner) }
        let reader = QuietReader(makeAccount()) { [] }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertTrue(QuietChats.isSilent(old, of: owner))
        fixture.seedPeers([basic(TelegramGroupToChannelMigrationReference(peerId: group, accessHash: 1))])
        eventually { QuietChats.isSilent(self.group, of: self.owner) && !QuietChats.isSilent(old, of: self.owner) }
        withExtendedLifetime(reader) {}
    }

    func testOneClickReachesEveryChatThatWaitedForItsMentions() {
        let chats = (100 ..< 125).map { StateSyncFixture.channelPeerId($0) }
        for chat in chats {
            seedGroup(chat, messages: 15 ... 15)
            count(chat, upTo: 15, isConfirmed: false)
        }
        choose(chats, .showsNothing)
        eventually { QuietChats.isSilent(chats[24], of: self.owner) }
        let account = makeAccount(), reader = QuietReader(account, first: 0.05, pause: 0.05) { [] }
        XCTAssertEqual(fixture.wait(QuietReader.readAll(account)), 0)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        for chat in chats { count(chat, upTo: 15) }
        eventually { chats.allSatisfy { self.unread($0) == 0 } }
        withExtendedLifetime(reader) {}
    }

    func testOneClickEndsWithTheSwitchAndReadsNothingThatCameLater() {
        seedGroup(group)
        seedGroup(news)
        for chat in [group, news] { count(chat, upTo: 15, isConfirmed: false) }
        choose([group, news], .showsNothing)
        eventually { QuietChats.isSilent(self.group, of: self.owner) }
        let account = makeAccount(), reader = QuietReader(account, first: 0.05, pause: 0.05) { [] }
        XCTAssertEqual(fixture.wait(QuietReader.readAll(account)), 0)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        choose([news], nil)
        eventually { !QuietChats.isSilent(self.news, of: self.owner) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        for chat in [group, news] {
            count(chat, upTo: 15)
            store(chat, 16)
            fixture.seedReadState(peerId: chat, maxIncomingReadId: 10, maxOutgoingReadId: 0, maxKnownId: 16, count: 6)
        }
        eventually { self.unread(self.group) == 1 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(unread(group), 1)
        XCTAssertEqual(unread(news), 6)
        withExtendedLifetime(reader) {}
    }

    func testTheMenuSaysNothingAboutChatsThatAreOutOfTheList() {
        seedGroup(group, mention: 13)
        choose([group], .showsNothing)
        eventually { QuietChats.isSilent(self.group, of: self.owner) }
        let account = makeAccount(), reader = QuietReader(account, first: 0.05, pause: 0.05) { [] }
        eventually { QuietReader.hasUnread(self.owner) }
        XCTAssertEqual(fixture.wait(QuietReader.readAll(account)), 1)
        _ = HiddenChatsStorage.update(postbox: fixture.postbox, userId: owner) { $0.adding([self.group]) }.start()
        eventually { !QuietReader.hasUnread(self.owner) }
        XCTAssertEqual(fixture.wait(QuietReader.readAll(account)), 0)
        withExtendedLifetime(reader) {}
    }

    func testAPreviewInACommunityIsSilentToo() {
        seedGroup(group)
        choose([group], .showsNothing)
        eventually { QuietChats.isSilent(self.group, of: self.owner) }
        let message = fixture.message(MessageId(peerId: group, namespace: cloud, id: 15))!, counters = EnginePeerReadCounters(incomingReadId: 1, outgoingReadId: 1, count: 3, markedUnread: false)
        let shown = QuietChats.preview(owner, group, [message], counters)
        XCTAssertEqual(shown.0.map(\.text), ["New messages"])
        XCTAssertTrue(QuietChats.isHushed(shown.0[0]))
        XCTAssertEqual(shown.1.count, 0)
        XCTAssertEqual(QuietChats.preview(owner, news, [message], counters).1.count, 3)
        let locked = QuietChats.preview(owner, group, [LockedChats.covered(message)], counters)
        XCTAssertTrue(LockedChats.isCovered(locked.0[0]))
        XCTAssertEqual(locked.1.count, 0)
    }

    func testWhichChatsCanReadThemselves() {
        let person = StateSyncFixture.makeUser(id: alice, firstName: "Alice"), me = StateSyncFixture.makeUser(id: owner, firstName: "Me")
        let service = StateSyncFixture.makeUser(id: StateSyncFixture.userPeerId(777_000), firstName: "Telegram"), codes = StateSyncFixture.makeUser(id: StateSyncFixture.userPeerId(489_000), firstName: "Codes")
        let channel = StateSyncFixture.makeChannel(id: news, accessHash: 1, title: "News")
        XCTAssertEqual(QuietChats.levels(for: channel, account: owner), [.readsItself, .showsNothing])
        XCTAssertEqual(QuietChats.levels(for: person, account: owner), [.showsNothing])
        XCTAssertEqual(QuietChats.levels(for: channel.withUpdatedFlags([.isMonoforum]), account: owner), [.showsNothing])
        for peer in [me, service, codes] { XCTAssertEqual(QuietChats.levels(for: peer, account: owner), []) }
    }

    private func item(_ peer: Peer, count: Int32, mention: Bool = false, reaction: Bool = false, text: String = "secret plan", from chat: PeerId? = nil) -> EngineChatList.Item {
        let author = StateSyncFixture.makeUser(id: StateSyncFixture.userPeerId(12), firstName: "Carol Sender")
        var peers = SimpleDictionary<PeerId, Peer>()
        peers[peer.id] = peer
        peers[author.id] = author
        let message = Message(stableId: 7, stableVersion: 1, id: MessageId(peerId: chat ?? peer.id, namespace: cloud, id: 9), globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: 50, flags: [.Incoming], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil, author: author, text: text, attributes: [], media: [], peers: peers, associatedMessages: SimpleDictionary(), associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])
        return EngineChatList.Item(id: .chatList(peer.id), index: .chatList(ChatListIndex(pinningIndex: nil, messageIndex: message.index)), messages: [EngineMessage(message)], readCounters: EnginePeerReadCounters(incomingReadId: 1, outgoingReadId: 1, count: count, markedUnread: false), isMuted: false, draft: nil, threadData: nil, renderedPeer: EngineRenderedPeer(RenderedPeer(peer: peer)), presence: nil, hasUnseenMentions: mention, hasUnseenReactions: reaction, hasUnseenPollVotes: false, forumTopicData: nil, topForumTopicItems: [], hasFailed: false, isContact: false, autoremoveTimeout: nil, storyStats: nil, displayAsTopicList: false, isPremiumRequiredToMessage: false, mediaDraftContentType: nil)
    }

    private func list(_ items: [EngineChatList.Item], groups: [EngineChatList.GroupItem] = []) -> EngineChatList {
        return EngineChatList(items: items, groupItems: groups, additionalItems: [], hasEarlier: false, hasLater: false, isLoading: false)
    }

    func testASilentRowShowsNeitherNumberNorAuthorNorText() {
        let person = StateSyncFixture.makeUser(id: alice, firstName: "Alice"), other = StateSyncFixture.makeChannel(id: news, accessHash: 1, title: "News")
        let rows = QuietChats.hush(list([item(person, count: 3, reaction: true), item(other, count: 2)]), [alice], archivedUnread: 0).items
        XCTAssertTrue(QuietChats.isHushed(rows[0]))
        XCTAssertEqual(rows[0].messages.map(\.text), ["New messages"])
        XCTAssertNil(rows[0].messages[0].author)
        XCTAssertEqual(rows[0].messages[0].timestamp, 50)
        XCTAssertEqual(rows[0].readCounters?.count, 0)
        XCTAssertEqual(rows[0].readCounters?.markedUnread, true)
        XCTAssertEqual(rows[0].readCounters?.isMuted, true)
        XCTAssertFalse(rows[0].hasUnseenReactions)
        XCTAssertFalse(QuietChats.isHushed(rows[1]))
        XCTAssertEqual(rows[1].readCounters?.count, 2)
    }

    func testASilentRowKeepsTheMentionAndIsStockAfterReading() {
        let channel = StateSyncFixture.makeChannel(id: group, accessHash: 1, title: "Work", isBroadcast: false)
        let source = list([item(channel, count: 3, mention: true)])
        XCTAssertTrue(QuietChats.hush(source, [group], archivedUnread: 0).items[0].hasUnseenMentions)
        let read = item(channel, count: 0)
        XCTAssertTrue(QuietChats.hush(list([read]), [group], archivedUnread: 0).items[0] === read)
        let marked = QuietChats.hush(list([item(channel, count: 0, reaction: true)]), [group], archivedUnread: 0).items[0]
        XCTAssertFalse(marked.hasUnseenReactions)
        XCTAssertEqual(marked.messages[0].text, "secret plan")
    }

    func testALockedAndSilentRowStaysCoveredWithoutANumber() {
        let person = StateSyncFixture.makeUser(id: alice, firstName: "Alice")
        let row = QuietChats.hush(LockedChats.cover(list([item(person, count: 3)]), [alice]), [alice], archivedUnread: 0).items[0]
        XCTAssertTrue(LockedChats.isCovered(row))
        XCTAssertTrue(LockedChats.showsLock(row))
        XCTAssertEqual(row.readCounters?.count, 0)
        XCTAssertEqual(row.readCounters?.markedUnread, true)
    }

    func testArchiveRowAndCommunityGiveNothingAway() {
        let person = StateSyncFixture.makeUser(id: alice, firstName: "Alice"), row = item(person, count: 1)
        let archive = { (isUnread: Bool) in EngineChatList.GroupItem(id: .archive, topMessage: row.messages[0], items: [.init(peer: row.renderedPeer, isUnread: isUnread)], unreadCount: 3) }
        let quiet = QuietChats.hush(list([], groups: [archive(true)]), [alice], archivedUnread: 1).groupItems[0]
        XCTAssertEqual(quiet.unreadCount, 2)
        XCTAssertEqual(quiet.topMessage?.text, "New messages")
        XCTAssertFalse(quiet.items[0].isUnread)
        XCTAssertEqual(QuietChats.hush(list([], groups: [archive(false)]), [alice], archivedUnread: 0).groupItems[0].topMessage?.text, "secret plan")
        XCTAssertEqual(QuietChats.hush(list([], groups: [archive(false)]), [alice], archivedUnread: 1).groupItems[0].topMessage?.text, "New messages")
        let community = TelegramCommunity(id: StateSyncFixture.channelPeerId(40), accessHash: nil, title: "Community", photo: [], creationDate: 0, participationStatus: .member, flags: [], collapsedInDialogs: nil, adminRights: nil, defaultBannedRights: nil)
        let child = QuietChats.hush(list([item(community, count: 4, from: group)]), [group], archivedUnread: 0).items[0]
        XCTAssertEqual(child.messages[0].text, "New messages")
        XCTAssertEqual(child.readCounters?.count, 4)
    }

    func testNumbersOfSilentArchivedChatsAreTakenOut() {
        seedGroup(group)
        fixture.seedChat(peerId: group, groupId: Namespaces.PeerGroup.archive)
        let account = makeAccount(), seen = fixture.observe(QuietChats.hushing(account))
        let archive = EngineChatList.GroupItem(id: .archive, topMessage: nil, items: [], unreadCount: 1)
        seen.wait { !$0.isEmpty }
        XCTAssertTrue(seen.values.last!(list([], groups: [archive])).groupItems[0] === archive)
        choose([group], .showsNothing)
        seen.wait { $0.last!(self.list([], groups: [archive])).groupItems[0].unreadCount == 0 }
    }
}
