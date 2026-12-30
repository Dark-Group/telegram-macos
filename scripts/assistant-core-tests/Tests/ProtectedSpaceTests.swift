import HiddenChats
import HiddenSpace
import HiddenSpaceUI
import Postbox
import ProtectedChats
import SwiftSignalKit
@testable import TelegramCore
import XCTest

final class ProtectedSpaceTests: StateSyncTestCase {
    private let owner = StateSyncFixture.userPeerId(1)
    private let alice = StateSyncFixture.userPeerId(10)
    private let bob = StateSyncFixture.userPeerId(11)
    private let carol = StateSyncFixture.userPeerId(12)
    private var asked: [[PeerId]] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        retainedPostboxAtCloseReason = "the account of the test keeps its Postbox"
        asked = []
        HiddenChatsStorage.accountManager = fixture.accountManager
        HiddenChatsEntry.shared.protectedPeerIds = { _ in [] }
    }

    private func makeAccount(_ id: PeerId) -> Account {
        let arguments = NetworkInitializationArguments(apiId: 1, apiHash: "", languagesCategory: "", appVersion: "", voipMaxLayer: 0, voipVersions: [], appData: .single(nil), externalRequestVerificationStream: .never(), externalRecaptchaRequestVerification: { _, _ in .never() }, autolockDeadine: .single(nil), encryptionProvider: UnusedEncryptionProvider(), deviceModelName: nil, useBetaFeatures: false, isICloudEnabled: false)
        return Account(accountManager: fixture.accountManager, id: AccountRecordId(rawValue: .random(in: 1 ... .max)), basePath: fixture.basePath, testingEnvironment: true, postbox: fixture.postbox, network: network, networkArguments: arguments, peerId: id, auxiliaryMethods: StateSyncFixture.makeAuxiliaryMethods(), supplementary: true, isSupportUser: false)
    }

    private func makeStore() -> ProtectedChatsStore {
        let store = ProtectedChatsStore(fixture.accountManager)
        fixture.wait(store.settings |> take(1))
        HiddenChatsEntry.shared.protectedPeerIds = { Set(store.chats(of: $0)) }
        return store
    }

    private func slot(_ store: ProtectedChatsStore, _ account: PeerId? = nil) -> ProtectedSpaceSlot {
        return ProtectedSpaceSlot(account: account ?? owner, store: store, needsCheck: { [weak self] in self?.asked.append($0) })
    }

    private func hidden(_ account: PeerId? = nil) -> Set<PeerId> {
        let data = fixture.wait(fixture.accountManager.transaction { $0.getSharedData(HiddenChatsStorage.key)?.get(HiddenChatsSharedData.self) })
        return Set(data??.settings(for: account ?? owner).peerIds ?? [])
    }

    private func saved() -> ProtectedChatsSettings? {
        return fixture.wait(fixture.accountManager.transaction { $0.getSharedData(ProtectedChatsStore.key)?.get(ProtectedChatsSettings.self) }) ?? nil
    }

    private func waitUntilHidden(_ context: HiddenChatsContext, _ chats: Set<PeerId>) {
        fixture.eventually { context.current.hiddenPeerIds == chats && HiddenChatsStorage.cachedSettings(userId: self.owner).map { Set($0.peerIds) } == chats }
    }

    func testOurSlotOpensWithTheMachineryOfHiddenChats() {
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        store.set([alice], of: owner)
        waitUntilHidden(context, [alice])
        XCTAssertFalse(context.current.isVisible(alice))
        XCTAssertFalse(context.current.allowsActivity(from: alice))

        context.enterPrivate(slot: slot(store))
        XCTAssertEqual(context.activeSlotIndex, HiddenChatsEntry.protectedSlot)
        XCTAssertEqual(context.current.privatePeerIds, [alice])
        XCTAssertTrue(context.current.isVisible(alice))
        XCTAssertFalse(context.current.isVisible(bob))
        XCTAssertTrue(context.current.addHintDismissed)

        _ = context.hide([bob]).start()
        XCTAssertEqual(context.current.privatePeerIds, [alice, bob])
        XCTAssertEqual(store.chats(of: owner).sorted(), [alice, bob])
        XCTAssertEqual(hidden(), [alice, bob])

        context.leavePrivate()
        waitUntilHidden(context, [alice, bob])
        XCTAssertFalse(context.current.isVisible(alice))
        context.enterPrivate(slot: slot(store))
        XCTAssertEqual(context.current.privatePeerIds, [alice, bob])
        context.leavePrivate()
    }

    func testTakingAChatOutOfTheSpaceNeedsPermission() {
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        store.set([alice, bob], of: owner)
        waitUntilHidden(context, [alice, bob])
        context.enterPrivate(slot: slot(store))

        _ = context.unhide([alice]).start()
        XCTAssertEqual(context.current.privatePeerIds, [alice, bob])
        XCTAssertEqual(hidden(), [alice, bob])
        wait(for: [expectation(for: NSPredicate { _, _ in self.asked == [[self.alice]] }, evaluatedWith: nil)], timeout: 5)

        store.permit([alice]) { _ = context.unhide([alice]).start() }
        XCTAssertEqual(context.current.privatePeerIds, [bob])
        XCTAssertEqual(hidden(), [bob])
        XCTAssertEqual(saved()?.chats(of: owner.toInt64()), [bob.toInt64()])
        _ = context.unhide([bob]).start()
        XCTAssertEqual(hidden(), [bob])
        context.leavePrivate()
    }

    func testAChatCannotBeReleasedFromTheMainList() {
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        store.set([alice], of: owner)
        waitUntilHidden(context, [alice])
        _ = context.releaseFromMain(alice).start()
        XCTAssertFalse(context.current.isVisible(alice))
        XCTAssertEqual(hidden(), [alice])
    }

    func testPhraseSpaceStaysAsItWas() throws {
        installHiddenSpaceBackend()
        let folder = URL(fileURLWithPath: fixture.basePath).appendingPathComponent("hidden-space")
        HiddenChatsEntry.shared.configure(directory: folder)
        let phrases = try XCTUnwrap(HiddenChatsEntry.shared.spaceStore as? HiddenSpaceStore)
        fixture.eventually { phrases.usesUniformSlots && FileManager.default.fileExists(atPath: folder.appendingPathComponent("header").path) }
        let phrase = try XCTUnwrap(HiddenSpacePhrase.normalize("quiet river under seven bridges"))
        let phraseSlot = try phrases.create(phrase: phrase, avoiding: HiddenChatsEntry.shared.occupiedSlots).slot

        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        fixture.eventually { context.isLoaded }
        context.enterPrivate(slot: phraseSlot)
        _ = context.hide([carol]).start()
        context.leavePrivate()
        waitUntilHidden(context, [carol])
        let files = phraseSlot.directory

        store.set([alice], of: owner)
        waitUntilHidden(context, [alice, carol])
        context.enterPrivate(slot: slot(store))
        XCTAssertEqual(context.current.privatePeerIds, [alice])
        XCTAssertFalse(context.current.isVisible(carol))
        XCTAssertThrowsError(try context.changePhrase(to: phrase, store: phrases))
        XCTAssertEqual(context.activeSlotIndex, HiddenChatsEntry.protectedSlot)

        context.enterPrivate(slot: phraseSlot)
        XCTAssertEqual(context.current.privatePeerIds, [carol])
        XCTAssertFalse(context.current.isVisible(alice))
        context.leavePrivate()
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.path))

        store.change { $0.set([], of: self.owner.toInt64()) }
        waitUntilHidden(context, [carol])
        XCTAssertTrue(context.current.isVisible(alice))
        XCTAssertFalse(context.current.isVisible(carol))
        let second = try phrases.create(phrase: try XCTUnwrap(HiddenSpacePhrase.normalize("another long phrase of words")), avoiding: HiddenChatsEntry.shared.occupiedSlots).slot
        XCTAssertLessThan(second.index, HiddenSpaceStore.slotCount)
        XCTAssertNotEqual(second.index, phraseSlot.index)
    }

    func testListSurvivesARestartAndForgetsChatsThatAreNoLongerHidden() {
        let store = makeStore()
        store.change { $0.isOn = true; $0.setMinutes(15) }
        store.set([alice, bob], of: owner)
        store.set([carol], of: bob)
        XCTAssertEqual(hidden(bob), [carol])
        fixture.wait(fixture.accountManager.transaction { transaction in
            transaction.updateSharedData(HiddenChatsStorage.key) { entry in
                (entry?.get(HiddenChatsSharedData.self)?.updating(self.owner) { $0.releasing(self.alice) }).flatMap { PreferencesEntry($0) }
            }
        })
        let next = makeStore()
        XCTAssertEqual(next.current?.isOn, true)
        XCTAssertEqual(next.current?.minutes, 15)
        XCTAssertEqual(next.chats(of: owner), [bob])
        XCTAssertEqual(next.chats(of: bob), [carol])
        XCTAssertEqual(saved()?.chats(of: owner.toInt64()), [bob.toInt64()])
    }

    func testSwitchingOffBringsBackEveryAccountAndLeavesOtherHiddenChats() {
        let store = makeStore()
        fixture.wait(fixture.accountManager.transaction { transaction in
            transaction.updateSharedData(HiddenChatsStorage.key) { _ in PreferencesEntry(HiddenChatsSharedData(entries: []).updating(self.owner) { $0.adding([self.carol]) }) }
        })
        store.set([alice], of: owner)
        store.set([carol], of: bob)
        store.change { $0 = ProtectedChatsSettings() }
        XCTAssertEqual(hidden(), [carol])
        XCTAssertEqual(hidden(bob), [])
        XCTAssertEqual(saved(), ProtectedChatsSettings())
    }

    func testCallsOfAClosedSpaceAreNotShownAndDoNotHideOtherCalls() {
        let store = makeStore(), account = makeAccount(owner), context = HiddenChatsContext.context(for: account)
        let phraseChats = fixture.accountManager.transaction { transaction in
            transaction.updateSharedData(HiddenChatsStorage.key) { _ in PreferencesEntry(HiddenChatsSharedData(entries: []).updating(self.owner) { $0.adding([self.carol]) }) }
        }
        fixture.wait(phraseChats)
        store.set([alice], of: owner)
        waitUntilHidden(context, [alice, carol])
        let calls = [alice, bob, carol].map { CallSessionRingingState(id: CallSessionInternalId(), peerId: $0, isVideo: false, isVideoPossible: true, conferenceSource: nil, otherParticipants: []) }
        let shown = fixture.observe(audibleCalls(.single(calls), account, fixture.accountManager))
        shown.wait { $0.last?.map(\.peerId) == [self.bob, self.carol] }
        context.enterPrivate(slot: slot(store))
        shown.wait { $0.last?.map(\.peerId) == [self.alice, self.bob, self.carol] }
        context.leavePrivate()
        shown.wait { $0.last?.map(\.peerId) == [self.bob, self.carol] }
        store.change { $0.set([], of: self.owner.toInt64()) }
        shown.wait { $0.last?.map(\.peerId) == [self.alice, self.bob, self.carol] }
    }

    func testSecretChatAndUpgradedGroupGoWithTheirChat() {
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(5))
        let old = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(20)), new = StateSyncFixture.channelPeerId(21)
        let group = TelegramGroup(id: old, title: "Old", photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: TelegramGroupToChannelMigrationReference(peerId: new, accessHash: 1), creationDate: 0, version: 1)
        let secretChat = TelegramSecretChat(id: secret, creationDate: 0, regularPeerId: alice, accessHash: 1, role: .creator, embeddedState: .active, messageAutoremoveTimeout: nil)
        fixture.seedPeers([StateSyncFixture.makeUser(id: alice, firstName: "Alice"), group, secretChat])
        fixture.seedChannel(StateSyncFixture.makeChannel(id: new, accessHash: 1, title: "New", isBroadcast: false), state: nil)
        for peer in [secret, old, new] { fixture.seedChat(peerId: peer) }
        let store = makeStore(), account = makeAccount(owner), context = HiddenChatsContext.context(for: account)
        store.set([alice, old], of: owner)
        fixture.eventually { context.current.hiddenPeerIds == [self.alice, secret, old, new] }
        XCTAssertEqual(context.withAssociated([alice]), [alice, secret])
        XCTAssertEqual(context.withAssociated([old]), [old, new])
        context.enterPrivate(slot: slot(store))
        withExtendedLifetime(account) { XCTAssertEqual(context.current.privatePeerIds, [alice, secret, old, new]) }
        context.leavePrivate()
    }

    private func phraseSlot(_ words: String) throws -> any HiddenChatsSpaceSlot {
        installHiddenSpaceBackend()
        let folder = URL(fileURLWithPath: fixture.basePath).appendingPathComponent("hidden-space")
        HiddenChatsEntry.shared.configure(directory: folder)
        let phrases = try XCTUnwrap(HiddenChatsEntry.shared.spaceStore as? HiddenSpaceStore)
        fixture.eventually { phrases.usesUniformSlots && FileManager.default.fileExists(atPath: folder.appendingPathComponent("header").path) }
        return try phrases.create(phrase: try XCTUnwrap(HiddenSpacePhrase.normalize(words)), avoiding: HiddenChatsEntry.shared.occupiedSlots).slot
    }

    func testChatThatLeftAPhraseSpaceDoesNotComeBackThereWhenItIsProtected() throws {
        let phrase = try phraseSlot("quiet river under seven bridges")
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        fixture.eventually { context.isLoaded }
        context.enterPrivate(slot: phrase)
        _ = context.hide([alice, carol]).start()
        context.leavePrivate()
        waitUntilHidden(context, [alice, carol])
        _ = context.releaseFromMain(alice).start()
        waitUntilHidden(context, [carol])
        store.set([alice], of: owner)
        waitUntilHidden(context, [alice, carol])
        context.enterPrivate(slot: phrase)
        XCTAssertEqual(context.current.privatePeerIds, [carol])
        context.leavePrivate()
        context.enterPrivate(slot: slot(store))
        XCTAssertEqual(context.current.privatePeerIds, [alice])
        context.leavePrivate()
        store.set([], of: owner)
        waitUntilHidden(context, [carol])
        context.enterPrivate(slot: phrase)
        XCTAssertEqual(context.current.privatePeerIds, [carol])
        context.leavePrivate()
    }

    func testLinkedChatsStayInTheSpaceTheyWereChosenFor() throws {
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(5))
        let phrase = try phraseSlot("quiet river under seven bridges")
        fixture.seedPeers([StateSyncFixture.makeUser(id: alice, firstName: "Alice"), TelegramSecretChat(id: secret, creationDate: 0, regularPeerId: alice, accessHash: 1, role: .creator, embeddedState: .active, messageAutoremoveTimeout: nil)])
        fixture.seedChat(peerId: secret)
        let store = makeStore(), context = HiddenChatsContext.context(for: makeAccount(owner))
        store.set([secret], of: owner)
        waitUntilHidden(context, [secret])
        context.enterPrivate(slot: phrase)
        _ = context.hide([alice]).start()
        fixture.eventually { context.withAssociated([self.alice]) == [self.alice, secret] }
        XCTAssertEqual(context.current.privatePeerIds, [alice])
        context.enterPrivate(slot: slot(store))
        XCTAssertEqual(context.current.privatePeerIds, [secret])
        context.leavePrivate()

        store.set([], of: owner)
        waitUntilHidden(context, [alice, secret])
        context.enterPrivate(slot: phrase)
        XCTAssertEqual(context.current.privatePeerIds, [alice, secret])
        context.leavePrivate()
    }
}
