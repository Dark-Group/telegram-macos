@testable import AssistantKit
import Foundation
@testable import Postbox
import SwiftSignalKit
@testable import TelegramCore
import XCTest

final class AssistantRisksTests: StateSyncTestCase {
    private lazy var friend = seedUserChat(500)
    private var version: Int64 = 0

    private func store(_ lines: [(id: Int32, text: String)], mine: Set<Int32> = [], editedAt: [Int32: Int32] = [:], media: [Media] = [], forwarded: Set<Int32> = [], reacted: Set<Int32> = []) {
        let messages = lines.map { line -> StoreMessage in
            var attributes = [MessageAttribute]()
            if let date = editedAt[line.id] { attributes.append(EditedMessageAttribute(date: date, isHidden: false)) }
            if reacted.contains(line.id) { attributes.append(ReactionsMessageAttribute(canViewList: false, isTags: false, reactions: [MessageReaction(value: .builtin("+"), count: 1, chosenOrder: 0)], recentPeers: [], topPeers: [])) }
            let forward = forwarded.contains(line.id) ? StoreMessageForwardInfo(authorId: friend, sourceId: nil, sourceMessageId: nil, date: 1, authorSignature: nil, psaType: nil, flags: []) : nil
            return StoreMessage(id: messageId(friend, line.id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: time(line.id), flags: mine.contains(line.id) ? [] : [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: forward, authorId: mine.contains(line.id) ? StateSyncFixture.accountPeerId : friend, text: line.text, attributes: attributes, media: media)
        }
        _ = fixture.transaction { $0.addMessages(messages, location: .Random) }
    }

    private func time(_ id: Int32) -> Int32 {
        return baseDate + id * 600
    }

    private func event(_ id: Int32, _ text: String, noticedAt: Int32, isDeleted: Bool = false, editedAt: Int32? = nil, next: String? = nil) -> ArchiveEvent {
        version += 1
        let message = ArchivedMessage(id: .init(account: StateSyncFixture.accountPeerId.toInt64(), chat: friend.toInt64(), message: id), isIncoming: true, sentAt: time(id), editedAt: editedAt, text: text)
        return ArchiveEvent(position: .init(noticedAt: Int64(noticedAt), version: version), message: message, next: next.map { .init(text: $0, media: []) }, deletion: isDeleted ? .init(noticedAt: Int64(noticedAt), wasFoundMissing: false) : nil, isImportant: false)
    }

    private func read(_ events: [ArchiveEvent] = []) -> [DealMessage] {
        let friend = self.friend
        return AssistantDealReader(content: \.archivedContent).messages(stored: fixture.transaction { AssistantDealReader.stored($0, friend) } ?? [], events: events)
    }

    private func found(_ events: [ArchiveEvent] = []) -> [String] {
        return RiskRules.warnings(in: read(events), rules: Set(RiskRule.allCases)).map { "\($0.rule.rawValue) \($0.message)" }
    }

    func testAnotherCardIsFoundInStoredMessages() {
        store([(1, "8600 0000 0000 0001"), (2, "ok"), (9, "8600 0000 0000 0002")], mine: [2])
        XCTAssertEqual(found(), ["cardChanged 9"])
    }

    func testACardFromADeletedMessageCounts() {
        store([(2, "ok"), (9, "8600 0000 0000 0002")], mine: [2])
        XCTAssertEqual(found([event(1, "8600 0000 0000 0001", noticedAt: time(5), isDeleted: true)]), ["cardChanged 9"])
    }

    func testAnEditAfterAnAnswerUsesTheTimeOfTheEdit() {
        store([(1, "Narxi 4 800 000 so'm"), (3, "Kelishdik")], mine: [3], editedAt: [1: time(5)])
        XCTAssertEqual(found([event(1, "Narxi 4 200 000 so'm", noticedAt: time(8))]), ["editedAfterReply 1"])
        store([(1, "Narxi 4 800 000 so'm")], editedAt: [1: time(2)])
        XCTAssertEqual(found([event(1, "Narxi 4 200 000 so'm", noticedAt: time(8))]), ["priceChanged 1"], "edited before the answer, noticed after it")
        store([(1, "Narxi 4 800 000 so'm")], editedAt: [1: time(9)])
        XCTAssertEqual(found([event(1, "Narxi 4 200 000 so'm", noticedAt: time(2))]), ["priceChanged 1"], "a reaction after the answer moves the date of the edit")
    }

    func testSeveralEditsAndADeletion() {
        store([(3, "Yaxshi")], mine: [3])
        let events = [event(1, "Narxi 4 200 000", noticedAt: time(4), next: "Narxi 4 500 000"), event(1, "Narxi 4 500 000", noticedAt: time(6), isDeleted: true, editedAt: time(4))]
        XCTAssertEqual(found(events), ["promiseDeleted 1"])
        let message = read(events).first { $0.id == 1 }
        XCTAssertEqual(message?.versions.map(\.since), [time(1), time(4)])
        XCTAssertEqual(message?.deletedAt, time(6))
    }

    func testAMessageThatCameBackIsNotDeleted() {
        store([(1, "Narxi 4 200 000")])
        XCTAssertEqual(found([event(1, "Narxi 4 200 000", noticedAt: time(4), isDeleted: true)]), [])
    }

    func testForwardedMessagesAreMarked() {
        store([(1, "Narxi 2 mln, oldindan to'lov, faqat bugun"), (2, "Narxi 2 mln")], forwarded: [1])
        XCTAssertEqual(read().filter(\.isForwarded).map(\.id), [1])
        XCTAssertEqual(found(), [])
    }

    func testServiceAndProtectedMessagesAreNotRead() {
        store([(1, "8600 0000 0000 0001")], media: [TelegramMediaAction(action: .historyCleared)])
        let protected = StoreMessage(id: messageId(friend, 2), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: time(2), flags: [.Incoming, .CopyProtected], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: friend, text: "8600 0000 0000 0001", attributes: [], media: [])
        let timer = StoreMessage(id: messageId(friend, 3), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: time(3), flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: friend, text: "8600 0000 0000 0001", attributes: [AutoremoveTimeoutMessageAttribute(timeout: 10, countdownBeginTime: nil)], media: [])
        _ = fixture.transaction { $0.addMessages([protected, timer], location: .Random) }
        XCTAssertEqual(read().map(\.id), [])
    }

    func testOnlyPeopleAreRead() {
        func user(_ id: Int64, bot: Bool = false, flags: UserInfoFlags = []) -> TelegramUser {
            TelegramUser(id: PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(id)), accessHash: nil, firstName: "A", lastName: nil, username: nil, phone: nil, photo: [], botInfo: bot ? BotUserInfo(flags: [], inlinePlaceholder: nil) : nil, restrictionInfo: nil, flags: flags, emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        }
        let account = StateSyncFixture.accountPeerId
        XCTAssertTrue(AssistantDealReader.isPerson(user(9), account: account))
        XCTAssertFalse(AssistantDealReader.isPerson(user(9, bot: true), account: account))
        XCTAssertFalse(AssistantDealReader.isPerson(user(9, flags: .isSupport), account: account))
        XCTAssertFalse(AssistantDealReader.isPerson(user(777_000), account: account))
        XCTAssertFalse(AssistantDealReader.isPerson(user(account.id._internalGetInt64Value()), account: account))
        XCTAssertFalse(AssistantDealReader.isPerson(nil, account: account))
    }

    func testUnansweredQuestion() {
        let friend = self.friend
        func question(at id: Int32) -> UnansweredQuestion? { fixture.transaction { transaction in AssistantDealReader.unanswered(transaction, friend, now: self.time(id))?.question } ?? nil }
        store([(1, "Narxi qancha?")])
        XCTAssertEqual(question(at: 40), .waitsForYou(message: 1, askedAt: time(1)))
        XCTAssertNil(question(at: 2))
        store([(2, "4 200 000")], mine: [2])
        XCTAssertNil(question(at: 40))
        store([(3, "Olasizmi?")], reacted: [3])
        XCTAssertNil(question(at: 40), "a reaction is an answer")
    }

    func testReadingALongChatIsFast() {
        let texts = ["Narxi 4 200 000 so'm, yetkazish bepul.", "Здравствуйте, доставка есть?", "Да, привезём завтра после обеда.", "Ok", "Можно фото коробки и серийный номер? Хочу проверить гарантию до того, как переведу деньги."]
        store((1 ... 3_000).map { (Int32($0), texts[$0 % texts.count]) }, mine: Set((1 ... 3_000).filter { $0 % 3 == 0 }.map(Int32.init)))
        let friend = self.friend
        let reader = AssistantDealReader(content: \.archivedContent)
        for name in ["first", "again"] {
            let began = CFAbsoluteTimeGetCurrent()
            let stored = fixture.transaction { AssistantDealReader.stored($0, friend) } ?? []
            let read = CFAbsoluteTimeGetCurrent()
            let messages = reader.messages(stored: stored, events: [])
            let warnings = RiskRules.warnings(in: messages, rules: Set(RiskRule.allCases))
            let done = CFAbsoluteTimeGetCurrent()
            print("Risks, \(name): \(stored.count) messages, database \(Int((read - began) * 1_000)) ms, rules \(Int((done - read) * 1_000)) ms, \(warnings.count) warnings")
            XCTAssertEqual(stored.count, 2_000)
        }
    }

    func testAnOpenChatIsCheckedAgainWhenAMessageArrives() throws {
        store([(1, "8600 0000 0000 0001"), (2, "ok")], mine: [2])
        let rules = ValuePromise<Set<RiskRule>>([.cardChanged, .cardBeforeSending])
        let isAllowed = ValuePromise<Bool>(true)
        let events = ValuePromise<Int>(0)
        let quiet = ValuePromise<Set<RiskRule>>([])
        let running = Atomic<Int>(value: 0)
        let friend = self.friend
        let risks = AssistantRisks(sources: .init(rules: rules.get(), quiet: { _, _ in quiet.get() }, show: { warnings, _, _ in .single(warnings.map { ShownWarning(warning: $0) }) }, content: \.archivedContent))
        let account = StateSyncFixture.accountPeerId
        let shown = Atomic<[[Int32]]>(value: [])
        let deleted = event(5, "9860 0000 0000 0005", noticedAt: time(6), isDeleted: true)
        func start() -> Disposable {
            return risks.warnings(fixture.postbox, account: account, chat: friend, events: events.get() |> map { $0 == 0 ? [] : [deleted] } |> beforeStarted { _ = running.modify { $0 + 1 } } |> afterDisposed { _ = running.modify { $0 - 1 } }, isAllowed: isAllowed.get()).start(next: { warnings in
                _ = shown.modify { $0 + [warnings.map(\.warning.message)] }
            })
        }
        func waitFor(_ expected: [Int32], _ line: UInt = #line) {
            let end = Date().addingTimeInterval(5)
            while shown.with({ $0.last }) != expected, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
            XCTAssertEqual(shown.with { $0.last }, expected, line: line)
        }
        let opened = start()
        waitFor([])
        XCTAssertEqual(risks.question("8600 0000 0000 0010", account: account, chat: friend)?.rule, .cardBeforeSending)
        store([(9, "8600 0000 0000 0002")])
        waitFor([9])
        XCTAssertEqual(risks.shownWarning(account: account, message: messageId(friend, 9))?.source, 1)
        events.set(1)
        waitFor([5, 9].sorted(by: >))
        isAllowed.set(false)
        waitFor([])
        XCTAssertNil(risks.question("8600 0000 0000 0010", account: account, chat: friend))
        isAllowed.set(true)
        waitFor([9, 5])
        rules.set([])
        waitFor([])
        XCTAssertNil(risks.question("8600 0000 0000 0010", account: account, chat: friend))
        rules.set([.cardChanged, .cardBeforeSending])
        waitFor([9, 5])
        quiet.set([.cardChanged])
        waitFor([])
        quiet.set([])
        waitFor([9, 5])
        let panel = start()
        waitFor([9, 5])
        XCTAssertEqual(running.with { $0 }, 1, "the chat and the panel share one reading")
        opened.dispose()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        XCTAssertNotNil(risks.shownWarning(account: account, message: messageId(friend, 9)), "the panel is still open")
        panel.dispose()
        let end = Date().addingTimeInterval(2)
        while running.with({ $0 }) > 0, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertEqual(running.with { $0 }, 0, "nothing is read after the chat is closed")
        XCTAssertNil(risks.shownWarning(account: account, message: messageId(friend, 9)))
        XCTAssertNil(risks.question("8600 0000 0000 0010", account: account, chat: friend))
    }

    func testTheSettingsAreStoredByPostbox() throws {
        var settings = ArchiveSettings(databaseKey: Data([1, 2]), keepDays: 90)
        let old = try XCTUnwrap(PreferencesEntry(settings)?.get(ArchiveSettings.self))
        XCTAssertEqual(old.preferences(isOn: true), ArchivePreferences(isOn: true, keepDays: 90))
        var preferences = old.preferences(isOn: true)
        for change in [.useRule(.cardChanged, false), .useRule(.promiseDeleted, true), .showPanel(false), .saveOnly([5], account: 1)] as [ArchivePreferenceChange] { change.apply(to: &preferences) }
        settings.apply(preferences)
        let stored = try XCTUnwrap(PreferencesEntry(settings)?.get(ArchiveSettings.self))
        XCTAssertEqual(stored, settings)
        XCTAssertEqual(stored.preferences(isOn: true), preferences)
        XCTAssertEqual(stored.preferences(isOn: true).rules, [.editedAfterReply, .priceChanged, .promiseDeleted, .cardBeforeSending])
        XCTAssertEqual(stored.preferences(isOn: false).rules, [])
    }

    func testAnAnswerIsNeverOvertakenByItsEnd() throws {
        let worker = Queue(name: "Worker", qos: .utility)
        let manager = try XCTUnwrap(fixture.accountManager)
        let answered = Atomic<Int>(value: 0)
        for _ in 0 ..< 20_000 {
            worker.async {
                let source = Signal<Int, NoError>.single(1) |> mapToSignal { _ in manager.transaction { _ in 1 } }
                _ = (source |> inOrder(on: worker)).start(next: { _ in _ = answered.modify { $0 + 1 } })
            }
        }
        let end = Date().addingTimeInterval(20)
        while answered.with({ $0 }) < 20_000, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertEqual(answered.with { $0 }, 20_000, "deliverOn(worker) loses some of them")
    }

    func testAChatIsCheckedEveryTimeItIsOpened() throws {
        store([(1, "8600 0000 0000 0001"), (2, "ok"), (9, "8600 0000 0000 0002")], mine: [2])
        let manager = try XCTUnwrap(fixture.accountManager)
        let risks = AssistantRisks(sources: .init(rules: manager.transaction { _ in [.cardChanged, .cardBeforeSending] } |> then(.never()), quiet: { _, _ in manager.transaction { _ in [] } }, show: { warnings, _, _ in manager.transaction { _ in warnings.map { ShownWarning(warning: $0) } } }, content: \.archivedContent))
        let account = StateSyncFixture.accountPeerId
        for time in 1 ... 300 {
            let isShown = Atomic<Bool>(value: false)
            let opened = risks.warnings(fixture.postbox, account: account, chat: friend, events: manager.transaction { _ in [] } |> then(.never()), isAllowed: manager.transaction { _ in true } |> then(.never())).start(next: { if !$0.isEmpty { _ = isShown.swap(true) } })
            let end = Date().addingTimeInterval(2)
            while !isShown.with({ $0 }), Date() < end { usleep(200) }
            XCTAssertTrue(isShown.with { $0 }, "opened \(time) times")
            XCTAssertNotNil(risks.question("8600 0000 0000 0010", account: account, chat: friend))
            opened.dispose()
            if !isShown.with({ $0 }) { return }
        }
    }

    func testAChatThatIsLeftAtOnceIsNotReadOn() {
        store([(1, "8600 0000 0000 0001")])
        let running = Atomic<Int>(value: 0)
        let risks = AssistantRisks(sources: .init(rules: .single([.cardChanged]) |> then(.never()), quiet: { _, _ in .single([]) |> then(.never()) }, show: { warnings, _, _ in .single(warnings.map { ShownWarning(warning: $0) }) }, content: \.archivedContent))
        for _ in 0 ..< 500 {
            let events = Signal<[ArchiveEvent], NoError>.single([]) |> then(.never()) |> beforeStarted { _ = running.modify { $0 + 1 } } |> afterDisposed { _ = running.modify { $0 - 1 } }
            risks.warnings(fixture.postbox, account: StateSyncFixture.accountPeerId, chat: friend, events: events, isAllowed: .single(true) |> then(.never())).start().dispose()
        }
        let end = Date().addingTimeInterval(3)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        while running.with({ $0 }) > 0, Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertEqual(running.with { $0 }, 0)
    }
}
