@testable import AssistantKit
import Foundation
import Postbox
import SwiftSignalKit
@testable import TelegramCore
import XCTest

final class AssistantArchiveMappingTests: StateSyncTestCase {
    private var nextId: Int32 = 1
    private lazy var friend = seedUserChat(500)
    private let known = ArchiveChatRules(CachedUserData().withUpdatedPersonalPhoto(.known(nil)))

    private func stored(_ media: [Media] = [], text: String = "text", attributes: [MessageAttribute] = [], flags: StoreMessageFlags = [.Incoming], chat: PeerId? = nil, author: PeerId? = nil, forward: StoreMessageForwardInfo? = nil, namespace: MessageId.Namespace = Namespaces.Message.Cloud) throws -> Message {
        let chat = chat ?? friend
        let id = MessageId(peerId: chat, namespace: namespace, id: nextId)
        nextId += 1
        let message = StoreMessage(id: id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: baseDate + id.id, flags: flags, tags: [], globalTags: [], localTags: [], forwardInfo: forward, authorId: author ?? chat, text: text, attributes: attributes, media: media)
        return try XCTUnwrap(fixture.transaction { transaction -> Message? in
            _ = transaction.addMessages([message], location: .Random)
            return transaction.getMessage(id)
        } ?? nil)
    }

    private func item(_ message: Message, _ change: AssistantMessageHook.Change = .deleted) throws -> ArchiveBatch.Item {
        return try XCTUnwrap(ArchiveBatch(account: StateSyncFixture.accountPeerId, change: change, messages: [message]).candidates().first)
    }

    private func skip(_ message: Message, _ change: AssistantMessageHook.Change = .deleted, rules: ArchiveChatRules? = nil, hidden: Set<PeerId> = []) throws -> ArchiveSkip? {
        return try item(message, change).checked(rules ?? known, hiddenChats: hidden).skip
    }

    private func file(_ attributes: [TelegramMediaFileAttribute], id: Int64 = 1) -> TelegramMediaFile {
        return TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.CloudFile, id: id), partialReference: nil, resource: LocalFileMediaResource(fileId: id), previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "application/octet-stream", size: 1, attributes: attributes, alternativeRepresentations: [])
    }

    private func image(_ id: Int64) -> TelegramMediaImage {
        return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.CloudImage, id: id), representations: [], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
    }

    private func video(_ flags: TelegramMediaVideoFlags = []) -> TelegramMediaFileAttribute {
        return .Video(duration: 1, size: PixelDimensions(width: 10, height: 10), flags: flags, preloadSize: nil, coverTime: nil, videoCodec: nil)
    }

    private func webpage() -> TelegramMediaWebpage {
        return TelegramMediaWebpage(webpageId: MediaId(namespace: Namespaces.Media.CloudWebpage, id: 1), content: .Pending(0, nil))
    }

    private func poll(voters: Int32) -> TelegramMediaPoll {
        return TelegramMediaPoll(pollId: MediaId(namespace: Namespaces.Media.CloudPoll, id: 1), publicity: .anonymous, kind: .poll(multipleAnswers: false), text: "?", textEntities: [], options: [], correctAnswers: nil, results: TelegramMediaPollResults(voters: nil, totalVoters: voters, recentVoters: [], solution: nil, hasUnseenVotes: nil, canViewStats: false), isClosed: false, deadlineTimeout: nil, deadlineDate: nil, pollHash: 0, openAnswers: false, revotingDisabled: false, shuffleAnswers: false, hideResultsUntilClose: false, isCreator: false, attachedMedia: nil, restrictToSubscribers: false, countries: [])
    }

    private func updated(_ message: Message, text: String? = nil, media: [Media]? = nil, attributes: [MessageAttribute] = []) -> AssistantMessageHook.Change {
        return .edited(StoreMessage(id: message.id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: message.timestamp, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: message.author?.id, text: text ?? message.text, attributes: attributes, media: media ?? message.media))
    }

    func testEveryKindOfMedia() throws {
        let cases: [(Media, ArchivedMedia?)] = [
            (image(1), .init(kind: .photo)),
            (file([video(), .FileName(fileName: "clip.mp4")], id: 2), .init(kind: .video, name: "clip.mp4")),
            (file([video([.instantRoundVideo])], id: 3), .init(kind: .roundVideo)),
            (file([.Audio(isVoice: true, duration: 1, title: nil, performer: nil, waveform: nil)], id: 4), .init(kind: .voice)),
            (file([.Audio(isVoice: false, duration: 1, title: "a", performer: "b", waveform: nil)], id: 5), .init(kind: .music)),
            (file([.Animated, video()], id: 6), .init(kind: .gif)),
            (file([.Sticker(displayText: "a", packReference: nil, maskData: nil)], id: 7), .init(kind: .sticker)),
            (file([.FileName(fileName: "deal.pdf")], id: 8), .init(kind: .file, name: "deal.pdf")),
            (TelegramMediaContact(firstName: "A", lastName: "B", phoneNumber: "1", peerId: nil, vCardData: nil), .init(kind: .contact)),
            (TelegramMediaMap(latitude: 1, longitude: 2, heading: nil, accuracyRadius: nil, venue: nil), .init(kind: .location)),
            (poll(voters: 0), .init(kind: .poll)),
            (TelegramMediaTodo(flags: [], text: "list", textEntities: [], items: []), .init(kind: .checklist)),
            (TelegramMediaDice(emoji: "a"), .init(kind: .other)),
            (webpage(), nil),
        ]
        for (media, expected) in cases {
            let candidate = try item(try stored([media])).candidate
            XCTAssertEqual(candidate.message.media.map { ArchivedMedia(kind: $0.kind, name: $0.name) }, expected.map { [$0] } ?? [], "\(type(of: media))")
            XCTAssertEqual(candidate.message.media.first?.id != nil, media is TelegramMediaImage || media is TelegramMediaFile, "\(type(of: media))")
            XCTAssertEqual(candidate.content.mediaIds.count, expected == nil ? 0 : 1, "\(type(of: media))")
        }
    }

    func testAnOrdinaryMessageIsSavedWithItsData() throws {
        let message = try stored(text: "4 200 000", attributes: [EditedMessageAttribute(date: 77, isHidden: false)])
        let result = try item(message).candidate
        XCTAssertNil(try skip(message))
        XCTAssertEqual(result.message, ArchivedMessage(id: .init(account: StateSyncFixture.accountPeerId.toInt64(), chat: friend.toInt64(), message: message.id.id), author: friend.toInt64(), authorName: "U500", chatTitle: "U500", isIncoming: true, sentAt: message.timestamp, editedAt: 77, text: "4 200 000"))
        XCTAssertNil(try skip(try stored(flags: [])), "a deletion of the user's own message made elsewhere")
    }

    func testWhatIsNeverSaved() throws {
        XCTAssertEqual(try skip(try stored(attributes: [AutoremoveTimeoutMessageAttribute(timeout: 86_400, countdownBeginTime: nil)])), .expiring)
        XCTAssertEqual(try skip(try stored([image(1)], attributes: [AutoclearTimeoutMessageAttribute(timeout: 10, countdownBeginTime: nil)])), .expiring)
        XCTAssertEqual(try skip(try stored([TelegramMediaExpiredContent(data: .image)])), .expiring)
        XCTAssertEqual(try skip(try stored(flags: [.Incoming, .CopyProtected])), .copyProtected)
        XCTAssertEqual(try skip(try stored([TelegramMediaAction(action: .historyCleared)])), .service)
        XCTAssertEqual(try skip(try stored(namespace: Namespaces.Message.ScheduledCloud)), .notRegular)
        XCTAssertEqual(try skip(try stored(chat: StateSyncFixture.accountPeerId)), .savedMessages)
        XCTAssertEqual(try skip(try stored(), hidden: [friend]), .hiddenChat)
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(9))
        XCTAssertEqual(try skip(try stored(chat: secret, author: friend)), .secretChat)
    }

    func testGroupsAndChannels() throws {
        let channel = StateSyncFixture.channelPeerId(301), group = StateSyncFixture.channelPeerId(302), protected = StateSyncFixture.channelPeerId(303)
        let groupPeer = StateSyncFixture.makeChannel(id: protected, accessHash: 1, title: "P", isBroadcast: false)
        fixture.seedPeers([StateSyncFixture.makeChannel(id: channel, accessHash: 1, title: "C"), StateSyncFixture.makeChannel(id: group, accessHash: 1, title: "G", isBroadcast: false), groupPeer.withUpdatedFlags([.copyProtectionEnabled])])
        let open = ArchiveChatRules(CachedChannelData().withUpdatedAutoremoveTimeout(.known(nil)).withUpdatedLinkedDiscussionPeerId(.known(channel)))

        XCTAssertEqual(try skip(try stored(chat: channel), rules: open), .channel)
        XCTAssertNil(try skip(try stored(chat: group, author: friend), rules: open))
        XCTAssertNil(try skip(try stored(chat: group, author: channel), rules: open), "a person who writes as a channel")
        XCTAssertEqual(try skip(try stored(chat: group, author: friend), rules: open, hidden: [channel]), .hiddenChat)
        XCTAssertEqual(try skip(try stored(chat: protected, author: friend), rules: open), .copyProtected)
        let copy = StoreMessageForwardInfo(authorId: channel, sourceId: channel, sourceMessageId: nil, date: 1, authorSignature: nil, psaType: nil, flags: [])
        XCTAssertEqual(try skip(try stored(chat: group, author: channel, forward: copy), rules: open), .channel)
    }

    func testTheSettingsOfAChat() throws {
        let message = try stored()
        XCTAssertEqual(try skip(message, rules: ArchiveChatRules(nil)), .unknownSettings)
        XCTAssertEqual(try skip(message, rules: ArchiveChatRules(CachedUserData().withUpdatedAutoremoveTimeout(.known(nil)))), .unknownSettings, "what the chat list knows says nothing about copy protection")
        let loaded = CachedUserData().withUpdatedPersonalPhoto(.known(nil))
        XCTAssertNil(try skip(message, rules: ArchiveChatRules(loaded)))
        XCTAssertEqual(try skip(message, rules: ArchiveChatRules(loaded.withUpdatedFlags([.copyProtectionEnabled]))), .copyProtected)
        XCTAssertEqual(try skip(message, rules: ArchiveChatRules(loaded.withUpdatedFlags([.myCopyProtectionEnabled]))), .copyProtected)
        XCTAssertEqual(try skip(message, rules: ArchiveChatRules(loaded.withUpdatedAutoremoveTimeout(.known(.init(peerValue: 86_400))))), .autoDeleteChat)
    }

    func testEdits() throws {
        let message = try stored([image(1)], text: "old")
        XCTAssertNil(try skip(message, updated(message, text: "new")))
        XCTAssertNil(try skip(message, updated(message, media: [image(2)])))
        XCTAssertNil(try skip(message, updated(message, media: [])))
        let reactions = ReactionsMessageAttribute(canViewList: true, isTags: false, reactions: [MessageReaction(value: .builtin("a"), count: 1, chosenOrder: nil)], recentPeers: [], topPeers: [])
        XCTAssertEqual(try skip(message, updated(message, attributes: [reactions, EditedMessageAttribute(date: 5, isHidden: true)])), .sameContent)
        XCTAssertEqual(try skip(message, updated(message, media: [image(1), webpage()])), .sameContent)

        let own = try stored(text: "old", flags: [])
        XCTAssertEqual(try skip(own, updated(own, text: "new")), .ownEdit)
        let counted = try stored([poll(voters: 0)])
        XCTAssertEqual(try skip(counted, updated(counted, media: [poll(voters: 9)])), .sameContent)
        func live(_ latitude: Double) -> TelegramMediaMap { TelegramMediaMap(latitude: latitude, longitude: 2, heading: nil, accuracyRadius: nil, venue: nil, liveBroadcastingTimeout: 900) }
        let moving = try stored([live(1)])
        XCTAssertEqual(try skip(moving, updated(moving, media: [live(5)])), .sameContent)
    }

    func testFormattedMessages() throws {
        func rich(_ price: String, complete: Bool = true) -> RichTextMessageAttribute {
            let blocks: [InstantPageBlock] = [.heading(text: .plain("Prices"), level: 1), .list(items: [.text(.plain(price), nil, nil)], ordered: false)]
            return RichTextMessageAttribute(instantPage: InstantPage(blocks: blocks, media: [:], isComplete: complete, rtl: false, url: "", views: nil), fullInstantPage: nil)
        }
        let message = try stored(text: "", attributes: [rich("4 200 000")])
        XCTAssertEqual(try item(message).candidate.message.text, "Prices\n4 200 000")
        XCTAssertNil(try skip(message, updated(message, attributes: [rich("4 900 000")])))
        XCTAssertEqual(try skip(message, updated(message, attributes: [rich("4 200 000")])), .sameContent)
        let cut = try stored(text: "", attributes: [rich("a", complete: false)])
        XCTAssertNil(try skip(cut, updated(cut, attributes: [rich("a", complete: false), EditedMessageAttribute(date: 5, isHidden: false)])))
    }

    private func event(_ message: Message, text: String? = nil, deletion: Bool? = nil, next: String? = nil, version: Int64 = 1) throws -> ArchiveEvent {
        var archived = try item(message).candidate.message
        if let text { archived.text = text }
        return ArchiveEvent(position: .init(noticedAt: 1, version: version), message: archived, next: next.map { .init(text: $0, media: []) }, deletion: deletion.map { .init(noticedAt: 1, wasFoundMissing: $0) }, isImportant: false)
    }

    private func shown(_ events: [ArchiveEvent], hidden: Set<PeerId> = []) throws -> [ArchiveEvent.Outcome] {
        return try XCTUnwrap(fixture.transaction { ArchiveCheck($0, events).entries(events, hiddenChats: hidden).map(\.outcome) })
    }

    private func forget(_ message: Message) {
        _ = fixture.transaction { $0.deleteMessages([message.id], forEachMedia: nil) }
    }

    private func change(_ data: CachedUserData) {
        _ = fixture.transaction { transaction in transaction.updatePeerCachedData(peerIds: [self.friend], update: { _, _ in data }) }
    }

    func testWhatIsShownComesFromTheChatAsItIsNow() throws {
        let message = try stored(text: "new")
        let edited = try event(message, text: "old")
        let missing = try event(message, deletion: true)
        XCTAssertEqual(try shown([edited]), [.edited(.init(text: "new", media: []))])
        XCTAssertEqual(try shown([missing]), [], "it came back")
        XCTAssertEqual(try shown([try event(message, text: "old", next: "middle")]), [.edited(.init(text: "middle", media: []))])
        forget(message)
        XCTAssertEqual(try shown([missing, try event(message, deletion: false), edited]), [.missing, .deleted, .gone])
    }

    func testRecordsOfAChatThatIsHiddenOrProtectedByNowAreNotShown() throws {
        let message = try stored()
        let events = [try event(message, deletion: false), try event(message, text: "old", next: "new")]
        forget(message)
        XCTAssertEqual(try shown(events).count, 2)
        XCTAssertEqual(try shown(events, hidden: [friend]), [])
        XCTAssertEqual(try shown(events, hidden: [PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(1))]).count, 2)
        let loaded = CachedUserData().withUpdatedPersonalPhoto(.known(nil))
        change(loaded.withUpdatedFlags([.copyProtectionEnabled]))
        XCTAssertEqual(try shown(events), [])
        change(loaded)
        XCTAssertEqual(try shown(events).count, 2)
    }

    func testRecordsOfAGroupFollowItsSettingsAndItsChannel() throws {
        let channel = StateSyncFixture.channelPeerId(311), group = StateSyncFixture.channelPeerId(312)
        let peer = StateSyncFixture.makeChannel(id: group, accessHash: 1, title: "G", isBroadcast: false)
        fixture.seedPeers([StateSyncFixture.makeChannel(id: channel, accessHash: 1, title: "C"), peer])
        _ = fixture.transaction { $0.updatePeerCachedData(peerIds: [group], update: { _, _ in CachedChannelData().withUpdatedLinkedDiscussionPeerId(.known(channel)) }) }
        let message = try stored(chat: group, author: friend)
        let events = [try event(message, deletion: false)]
        forget(message)
        XCTAssertEqual(try shown(events), [.deleted])
        XCTAssertEqual(try shown(events, hidden: [channel]), [])
        fixture.seedPeers([peer.withUpdatedFlags([.copyProtectionEnabled])])
        XCTAssertEqual(try shown(events), [])
        XCTAssertEqual(try shown([try event(try stored(text: "new", flags: [.Incoming, .CopyProtected]), text: "old")]), [])
    }

    func testPagesGoOnUntilThereIsEnoughToShow() throws {
        let message = try stored()
        let all = try (1 ... 1_000).reversed().map { (number: Int) -> ArchiveEvent in
            let word = number % 100 == 0 ? "price" : "text"
            return try event(message, text: "\(word) \(number)", deletion: number % 200 == 0 ? false : nil, version: Int64(number))
        }
        var checked = 0
        func load(_ request: ArchiveRequest) -> ArchivePage {
            var result = ArchivePage()
            _ = archivePage(request, step: 50, read: { last, limit in
                let newest = last?.version ?? .max
                return .single(Array(all.filter { $0.position.version < newest }.prefix(limit)))
            }, check: { events in
                checked += events.count
                return .single(events.map { ArchiveEntry(event: $0, outcome: $0.deletion == nil ? .gone : .deleted) })
            }).start(next: { result = $0 })
            return result
        }
        var request = ArchiveRequest(count: 120)
        var versions = [Int64]()
        repeat {
            let page = load(request)
            versions += page.entries.map(\.event.position.version)
            request.after = page.next
        } while request.after != nil
        XCTAssertEqual(versions, (1 ... 1_000).reversed())

        checked = 0
        XCTAssertEqual(load(ArchiveRequest(query: "price")).entries.count, 10)
        XCTAssertEqual(checked, 10, "only what matches is looked up in Telegram's database")
        XCTAssertEqual(load(ArchiveRequest(kind: .deleted)).entries.count, 5)
        XCTAssertEqual(load(ArchiveRequest(kind: .edited, query: "price")).entries.count, 5)
    }

    func testTheSettingsAreRememberedAndOldOnesStillOpen() throws {
        struct First: Codable {
            var k: Data
            var d: Int32
        }
        let old = try XCTUnwrap(PreferencesEntry(First(k: Data([1, 2]), d: 365))?.get(ArchiveSettings.self))
        XCTAssertEqual(old, ArchiveSettings(databaseKey: Data([1, 2]), keepDays: 365))
        var settings = old
        settings.apply(ArchivePreferences(isOn: true, keepDays: 90, choices: [.init(account: 5, chats: [1, -7])]))
        XCTAssertEqual(PreferencesEntry(settings)?.get(ArchiveSettings.self), settings)
    }

    func testOnlyChosenChatsAreSaved() throws {
        let message = try stored()
        func skip(_ choices: [ArchivePreferences.Choice]) throws -> ArchiveSkip? { try item(message).checked(known, hiddenChats: [], choices: choices).skip }
        let account = StateSyncFixture.accountPeerId.toInt64()
        XCTAssertNil(try skip([.init(account: account, chats: [friend.toInt64()])]))
        XCTAssertEqual(try skip([.init(account: account, chats: [])]), .notChosen)
        XCTAssertNil(try skip([.init(account: account + 1, chats: [])]))

        let old = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(77)), group = StateSyncFixture.channelPeerId(321)
        fixture.seedPeers([StateSyncFixture.makeChannel(id: group, accessHash: 1, title: "G", isBroadcast: false)])
        let upgraded = ArchiveChatRules(CachedChannelData().withUpdatedAutoremoveTimeout(.known(nil)).withUpdatedLinkedDiscussionPeerId(.known(nil)).withUpdatedMigrationReference(ChannelMigrationReference(maxMessageId: MessageId(peerId: old, namespace: Namespaces.Message.Cloud, id: 1))))
        let written = try item(try stored(chat: group, author: friend))
        XCTAssertNil(written.checked(upgraded, hiddenChats: [], choices: [.init(account: account, chats: [old.toInt64()])]).skip)
        XCTAssertEqual(written.checked(upgraded, hiddenChats: [], choices: [.init(account: account, chats: [])]).skip, .notChosen)
    }
}
