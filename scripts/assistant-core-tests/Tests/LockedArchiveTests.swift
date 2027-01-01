@testable import HiddenChats
import Postbox
import ProtectedChats
import SwiftSignalKit
@testable import TelegramCore
import XCTest

final class LockedArchiveTests: StateSyncTestCase {
    private let owner = StateSyncFixture.userPeerId(1)
    private let alice = StateSyncFixture.userPeerId(10)
    private let bob = StateSyncFixture.userPeerId(11)
    private let news = StateSyncFixture.channelPeerId(20)
    private let talk = StateSyncFixture.channelPeerId(21)
    private let archive = Namespaces.PeerGroup.archive
    private let passcode = ValuePromise(true, ignoreRepeated: true)

    override func setUpWithError() throws {
        try super.setUpWithError()
        LockedChats.hasPasscode = { [passcode] _ in passcode.get() }
        LockedChats.isOpen = false
        retainedPostboxAtCloseReason = "the account of the test keeps its Postbox"
        HiddenChatsStorage.accountManager = fixture.accountManager
        HiddenChatsEntry.shared.protectedPeerIds = { _ in [] }
        fixture.seedPeers([StateSyncFixture.makeUser(id: alice, firstName: "Alice"), StateSyncFixture.makeUser(id: bob, firstName: "Bob")])
        fixture.seedChannel(StateSyncFixture.makeChannel(id: news, accessHash: 1, title: "News"), state: nil)
        fixture.seedChannel(StateSyncFixture.makeChannel(id: talk, accessHash: 1, title: "Talk", isBroadcast: false), state: nil)
        for chat in [alice, bob, news, talk] {
            fixture.storeMessage(peerId: chat, id: 5, timestamp: baseDate, authorId: alice, text: "meet me at nine")
            fixture.seedChat(peerId: chat)
        }
    }

    private func makeAccount() -> Account {
        let arguments = NetworkInitializationArguments(apiId: 1, apiHash: "", languagesCategory: "", appVersion: "", voipMaxLayer: 0, voipVersions: [], appData: .single(nil), externalRequestVerificationStream: .never(), externalRecaptchaRequestVerification: { _, _ in .never() }, autolockDeadine: .single(nil), encryptionProvider: UnusedEncryptionProvider(), deviceModelName: nil, useBetaFeatures: false, isICloudEnabled: false)
        return Account(accountManager: fixture.accountManager, id: AccountRecordId(rawValue: .random(in: 1 ... .max)), basePath: fixture.basePath, testingEnvironment: true, postbox: fixture.postbox, network: network, networkArguments: arguments, peerId: owner, auxiliaryMethods: StateSyncFixture.makeAuxiliaryMethods(), supplementary: true, isSupportUser: false)
    }

    private func makeStore(protectsArchive: Bool = true) -> ProtectedChatsStore {
        let store = ProtectedChatsStore(fixture.accountManager)
        fixture.wait(store.settings |> take(1))
        store.change { settings in
            settings.isOn = true
            settings.protectsArchive = protectsArchive
        }
        return store
    }

    func testEveryArchivedChatIsLockedAlsoANewOne() {
        fixture.seedChat(peerId: alice, groupId: archive)
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.alice] }
        XCTAssertTrue(locked.contains(alice))
        XCTAssertFalse(locked.contains(bob))
        XCTAssertEqual(store.locked(of: owner), [])
        XCTAssertTrue(locked.currentArchive?.holds(alice) == true)
        fixture.seedChat(peerId: bob, groupId: archive)
        fixture.eventually { locked.current == [self.alice, self.bob] }
    }

    func testAChatThatLeavesTheArchiveIsNeverOpenInBetween() {
        fixture.seedChat(peerId: alice, groupId: archive)
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.alice] }
        let seen = fixture.observe(locked.value), unstored = fixture.observe(locked.archiveLock |> map(\.unstored))
        fixture.seedChat(peerId: alice)
        unstored.wait { $0.last == [self.alice] }
        XCTAssertTrue(locked.contains(alice))
        XCTAssertFalse(locked.currentArchive?.holds(alice) == true)
        store.setLocked([alice], of: owner)
        unstored.wait { $0.last == [] }
        fixture.eventually { locked.owners(of: self.alice) == [self.alice] }
        XCTAssertTrue(seen.values.allSatisfy { $0.contains(self.alice) }, "\(seen.values)")
        store.setLocked([], of: owner)
        fixture.eventually { locked.current == [] }
        XCTAssertFalse(locked.contains(alice))
    }

    func testAChatThatComesBackToTheArchiveIsLockedWithItAgain() {
        fixture.seedChat(peerId: alice, groupId: archive)
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.alice] }
        fixture.seedChat(peerId: alice)
        fixture.eventually { locked.currentArchive?.unstored == [self.alice] }
        fixture.seedChat(peerId: alice, groupId: archive)
        fixture.eventually { locked.currentArchive?.holds(self.alice) == true }
        XCTAssertEqual(store.locked(of: owner), [])
    }

    func testNothingIsLockedWithoutThePasscodeOrWithASwitchOff() {
        fixture.seedChat(peerId: alice, groupId: archive)
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.alice] }
        passcode.set(false)
        fixture.eventually { locked.current == [] && !locked.contains(self.alice) }
        passcode.set(true)
        fixture.eventually { locked.current == [self.alice] }
        store.change { $0.protectsArchive = false }
        fixture.eventually { locked.current == [] }
        XCTAssertEqual(locked.currentArchive?.unstored, [])
        store.change { $0.protectsArchive = true }
        fixture.eventually { locked.current == [self.alice] }
        store.change { $0.isOn = false }
        fixture.eventually { locked.current == [] }
    }

    func testLinkedChatsComeFromTheDatabaseWithoutARequest() {
        let old = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(30)), secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(5))
        fixture.seedPeers([TelegramSecretChat(id: secret, creationDate: 0, regularPeerId: alice, accessHash: 1, role: .creator, embeddedState: .active, messageAutoremoveTimeout: nil)])
        fixture.transaction { transaction in
            transaction.updatePeerCachedData(peerIds: [self.news]) { _, current in
                (current as? CachedChannelData ?? CachedChannelData()).withUpdatedLinkedDiscussionPeerId(.known(self.talk)).withUpdatedMigrationReference(ChannelMigrationReference(maxMessageId: MessageId(peerId: old, namespace: 0, id: 1)))
            }
        }
        for chat in [news, alice] { fixture.seedChat(peerId: chat, groupId: archive) }
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.news, self.talk, old, self.alice, secret] }
        XCTAssertFalse(server.requests.contains { $0.name.contains("getFull") }, "\(server.requests.map(\.name))")
        withExtendedLifetime(store) {}
    }

    func testProgramsNeverSeeTheArchive() {
        fixture.seedChat(peerId: alice, groupId: archive)
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount())
        fixture.eventually { context.isKeptFromPrograms(self.alice) && !context.isKeptFromPrograms(self.bob) }
        LockedChats.isOpen = true
        XCTAssertTrue(context.isKeptFromPrograms(alice))
        LockedChats.isOpen = false
        withExtendedLifetime(store) {}
    }

    func testAChatOutOfTheListBelongsToTheOtherLevel() {
        fixture.seedChat(peerId: alice, groupId: archive)
        fixture.seedChat(peerId: bob, groupId: archive)
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        store.set([alice], of: owner)
        fixture.eventually { locked.current == [self.bob] && locked.currentOut == [self.alice] }
    }

    func testChatsOfAPhraseSpaceAreNeitherLockedNorCountedNorStored() {
        for chat in [alice, bob] { fixture.seedChat(peerId: chat, groupId: archive) }
        _ = HiddenChatsStorage.update(postbox: fixture.postbox, userId: owner) { $0.adding([self.alice]) }.start()
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.bob] && locked.currentArchive?.archived == [self.bob] }
        fixture.seedChat(peerId: alice)
        fixture.seedChat(peerId: news, groupId: archive)
        fixture.eventually { locked.current == [self.bob, self.news] }
        XCTAssertEqual(locked.currentArchive?.unstored, [])
        withExtendedLifetime(store) {}
    }

    func testAChatThatOnlyDisappearsIsNotStoredUntilItIsInTheListAgain() {
        for chat in [alice, bob] { fixture.seedChat(peerId: chat, groupId: archive) }
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.alice, self.bob] }
        fixture.transaction { $0.updatePeerChatListInclusion(self.alice, inclusion: .notIncluded) }
        fixture.eventually { locked.currentArchive?.archived == [self.bob] }
        XCTAssertTrue(locked.contains(alice))
        XCTAssertEqual(locked.currentArchive?.unstored, [])
        fixture.seedChat(peerId: alice)
        fixture.eventually { locked.currentArchive?.unstored == [self.alice] }
        withExtendedLifetime(store) {}
    }

    func testTheDiscussionOfAChannelThatLeftIsNotCalledArchived() {
        fixture.transaction { transaction in
            transaction.updatePeerCachedData(peerIds: [self.news]) { _, current in (current as? CachedChannelData ?? CachedChannelData()).withUpdatedLinkedDiscussionPeerId(.known(self.talk)) }
        }
        fixture.seedChat(peerId: news, groupId: archive)
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.currentArchive?.holds(self.talk) == true }
        fixture.seedChat(peerId: news)
        fixture.eventually { locked.currentArchive?.holds(self.talk) == false }
        XCTAssertTrue(locked.contains(talk))
        XCTAssertTrue(locked.contains(news))
        withExtendedLifetime(store) {}
    }

    func testADiscussionThatBecomesKnownIsLockedWithTheNextOpening() {
        fixture.seedChat(peerId: news, groupId: archive)
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        fixture.eventually { locked.current == [self.news] }
        LockedChats.isOpen = true
        fixture.transaction { transaction in
            transaction.updatePeerCachedData(peerIds: [self.news]) { _, current in (current as? CachedChannelData ?? CachedChannelData()).withUpdatedLinkedDiscussionPeerId(.known(self.talk)) }
        }
        LockedChats.isOpen = false
        fixture.eventually { locked.current == [self.news, self.talk] }
        withExtendedLifetime(store) {}
    }

    func testThePageIsClosedUntilTheCheck() {
        let store = makeStore(protectsArchive: false), locked = HiddenChatsContext.context(for: makeAccount()).locked
        let closed = fixture.observe(locked.isArchiveClosed)
        closed.wait { $0.last == false }
        store.change { $0.protectsArchive = true }
        closed.wait { $0.last == true }
        LockedChats.isOpen = true
        closed.wait { $0.last == false }
        LockedChats.isOpen = false
        closed.wait { $0.last == true }
    }

    func testTheRowOfALockedArchiveNamesNobody() {
        let store = makeStore(), locked = HiddenChatsContext.context(for: makeAccount()).locked
        let person = StateSyncFixture.makeUser(id: alice, firstName: "Alice"), message = EngineMessage(fixture.message(MessageId(peerId: alice, namespace: Namespaces.Message.Cloud, id: 5))!)
        let group = EngineChatList.GroupItem(id: .archive, topMessage: message, items: [.init(peer: EngineRenderedPeer(RenderedPeer(peer: person)), isUnread: true)], unreadCount: 2)
        let list = EngineChatList(items: [], groupItems: [group], additionalItems: [], hasEarlier: false, hasLater: false, isLoading: false)
        fixture.eventually { locked.currentArchive?.isOn == true }
        let covered = locked.cover(list, []).groupItems[0]
        XCTAssertEqual(covered.items, [])
        XCTAssertEqual(covered.unreadCount, 2)
        XCTAssertEqual(covered.topMessage?.text, LockedChats.coveredText)
        XCTAssertNil(covered.topMessage?.enginePeers[alice])
        store.change { $0.protectsArchive = false }
        fixture.eventually { locked.currentArchive?.isOn == false }
        XCTAssertTrue(locked.cover(list, []) === list)
    }

    func testTheTabCountsArchivedChatsWithSomethingNewButNoSilentOnes() {
        QuietChats.start()
        for chat in [alice, bob] {
            fixture.seedChat(peerId: chat, groupId: archive)
            fixture.seedReadState(peerId: chat, maxIncomingReadId: 1, maxOutgoingReadId: 0, maxKnownId: 5, count: 3)
        }
        fixture.seedReadState(peerId: news, maxIncomingReadId: 1, maxOutgoingReadId: 0, maxKnownId: 5, count: 3)
        let account = makeAccount(), counts = fixture.observe(QuietChats.archivedUnread(account))
        counts.wait { $0.last == 2 }
        QuietChats.change { settings in
            settings.isOn = true
            settings.set([self.bob.toInt64()], to: .showsNothing, account: self.owner.toInt64())
        }
        counts.wait { $0.last == 1 }
        withExtendedLifetime(account) {}
    }
}
