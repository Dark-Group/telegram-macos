@testable import AssistantKit
import Foundation
import Postbox
import SwiftSignalKit
import TelegramApi
@testable import TelegramCore
import XCTest

final class AssistantPhotoTests: StateSyncTestCase {
    private static let worker = Queue(name: "AssistantPhotoTests")
    private let batches = Atomic<[ArchiveBatch]>(value: [])
    private let transactionMs = Atomic<Double>(value: 0)
    private lazy var friend = seedUserChat(500)
    private var folder = URL(fileURLWithPath: "")
    private var mediaBox: MediaBox { fixture.postbox.mediaBox }
    private let known = CachedUserData().withUpdatedPersonalPhoto(.known(nil))

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("AssistantPhotoTests-" + UUID().uuidString)
        useEncryption()
        observe()
    }

    override func tearDown() {
        AssistantMessageHook.observer = nil
        MediaBox.encryptsNewMediaByDefault = false
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func useEncryption() {
        MediaBox.encryptsNewMediaByDefault = true
        mediaBox.configureEncryption(key: MediaBoxEncryptionKey(id: 7, key: Data(repeating: 7, count: 32))!)
    }

    private func observe() {
        fixture.seedAccount(state: state(pts: 100))
        AssistantMessageHook.observer = { [batches, transactionMs, folder] transaction, mediaBox, change, messages in
            let began = CFAbsoluteTimeGetCurrent()
            ArchiveBatch.offer(transaction, mediaBox, change, messages, folder: folder, to: Self.worker) { batch in _ = batches.modify { $0 + [batch] } }
            _ = transactionMs.modify { $0 + (CFAbsoluteTimeGetCurrent() - began) * 1_000 }
        }
    }

    private func resource(_ id: Int64, _ size: String = "y") -> TelegramMediaResource {
        return CloudPhotoSizeMediaResource(datacenterId: 1, photoId: id, accessHash: 1, sizeSpec: size, size: nil, fileReference: nil)
    }

    private func size(_ width: Int32, _ resource: TelegramMediaResource, progressive: [Int32] = []) -> TelegramMediaImageRepresentation {
        return TelegramMediaImageRepresentation(dimensions: PixelDimensions(width: width, height: width / 2), resource: resource, progressiveSizes: progressive, immediateThumbnailData: nil)
    }

    private func photo(_ id: Int64, progressive: [Int32] = []) -> TelegramMediaImage {
        return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.CloudImage, id: id), representations: [size(320, resource(id, "m")), size(1_280, resource(id), progressive: progressive)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
    }

    private func file(_ id: Int64, mime: String = "image/jpeg", size: Int64 = 100, preview: TelegramMediaImageRepresentation? = nil, attributes: [TelegramMediaFileAttribute] = [.FileName(fileName: "contract.jpg")]) -> TelegramMediaFile {
        return TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.CloudFile, id: id), partialReference: nil, resource: LocalFileMediaResource(fileId: id), previewRepresentations: preview.map { [$0] } ?? [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: mime, size: size, attributes: attributes, alternativeRepresentations: [])
    }

    private func cache(_ resource: TelegramMediaResource, _ text: String) {
        mediaBox.storeResourceData(resource.id, data: Data(text.utf8), synchronous: true)
    }

    private func isCached(_ resource: TelegramMediaResource) -> Bool {
        return FileManager.default.fileExists(atPath: mediaBox.storePathsForId(resource.id).complete)
    }

    private func store(_ id: Int32, _ media: [Media], attributes: [MessageAttribute] = [], flags: StoreMessageFlags = [.Incoming], chat: PeerId? = nil, namespace: MessageId.Namespace = Namespaces.Message.Cloud) {
        let chat = chat ?? friend
        let message = StoreMessage(id: MessageId(peerId: chat, namespace: namespace, id: id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: baseDate + id, flags: flags, tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: friend, text: "", attributes: attributes, media: media)
        _ = fixture.transaction { $0.addMessages([message], location: .Random) }
    }

    private func know(_ data: CachedPeerData?, _ chat: PeerId? = nil) {
        let chat = chat ?? friend
        _ = fixture.transaction { $0.updatePeerCachedData(peerIds: [chat], update: { _, _ in data }) }
    }

    private func delete(_ ids: [Int32], chat: PeerId? = nil, namespace: MessageId.Namespace = Namespaces.Message.Cloud) {
        let chat = chat ?? friend
        let mediaBox = self.mediaBox
        _ = fixture.transaction { transaction -> Void in
            deleteStoredMessagesAsReceivedDeletion(transaction: transaction, mediaBox: mediaBox, ids: ids.map { MessageId(peerId: chat, namespace: namespace, id: $0) })
        }
        wait()
    }

    private func wait() {
        mediaBox.dataQueue.sync {}
        mediaBox.dataQueue.sync {}
        Self.worker.sync {}
    }

    private func links() -> [String] {
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    private func read(_ batch: ArchiveBatch) -> [String?] {
        return batch.photos(in: mediaBox).values.flatMap { $0 }.map { $0.load().map { String(decoding: $0, as: UTF8.self) } }
    }

    func testAPhotoIsReadableAfterTelegramRemovedItsFile() throws {
        let photo = photo(1)
        store(1, [photo])
        cache(resource(1), "FULLPICTURE")
        cache(resource(1, "m"), "preview")
        launchIdle()
        server.push(StateSyncApi.updates([.updateDeleteMessages(.init(messages: [1], pts: 101, ptsCount: 1))], users: [StateSyncApi.user(id: 500, firstName: "U500")], date: baseDate + 20, seq: 0))
        drainOperationQueue()
        wait()
        XCTAssertNil(fixture.message(messageId(friend, 1)))
        XCTAssertFalse(isCached(resource(1)), "Telegram removes its own file")
        let batch = try XCTUnwrap(batches.with { $0.first })
        let source = try XCTUnwrap(batch.photos(in: mediaBox).values.first?.first)
        XCTAssertEqual(source.load(), Data("FULLPICTURE".utf8))
        XCTAssertEqual([source.width, source.height, source.isSmall ? 1 : 0], [1_280, 640, 0])
        XCTAssertEqual(links().count, 1)
        XCTAssertNil(try Data(contentsOf: folder.appendingPathComponent(links()[0])).range(of: Data("PICTURE".utf8)), "the copy is encrypted")
        batch.removeLinks()
        XCTAssertEqual(links(), [])
        XCTAssertEqual(read(batch), [nil])
    }

    func testAMessageNamedTwiceIsSavedOnce() throws {
        store(1, [])
        store(2, [photo(2)])
        cache(resource(2), "two")
        delete([1, 1])
        delete([2, 2])
        XCTAssertEqual(batches.with { $0 }.map { Set(read($0)) }, [[], ["two"]])
    }

    func testAPhotoOfTheChatIsShownNextToTheReplacedOne() throws {
        store(1, [photo(2)])
        let message = try XCTUnwrap(fixture.message(messageId(friend, 1)))
        func event(next: String?) -> ArchiveEvent {
            let archived = ArchivedMessage(id: .init(account: StateSyncFixture.accountPeerId.toInt64(), chat: friend.toInt64(), message: 1), isIncoming: true, sentAt: 1, text: "", media: [.init(kind: .photo, id: "0 1")])
            return ArchiveEvent(position: .init(noticedAt: 1, version: 1), message: archived, next: next.map { .init(text: "b", media: [.init(kind: .photo, id: $0)]) }, deletion: nil, isImportant: false)
        }
        func after(_ event: ArchiveEvent) throws -> ArchivedPhoto? {
            let mediaBox = self.mediaBox
            guard case let .edited(content)? = fixture.transaction({ ArchiveCheck($0, [event], mediaBox: mediaBox).entries([event], hiddenChats: []) })?.first?.outcome else { return nil }
            return content.media.first?.photo
        }
        XCTAssertEqual(try after(event(next: nil)).map { ArchiveChatPhoto($0.file)?.message }, message.id)
        XCTAssertEqual(try after(event(next: nil))?.isSmall, true, "not downloaded")
        cache(resource(2), "full")
        XCTAssertEqual(try after(event(next: "0 2"))?.isSmall, false, "only the caption changed after it")
        XCTAssertNil(try after(event(next: "0 3")))
    }

    func testFoundMissingAndSupergroups() throws {
        store(1, [photo(1)])
        cache(resource(1), "one")
        delete([1])
        XCTAssertFalse(isCached(resource(1)))
        let group = StateSyncFixture.channelPeerId(302)
        fixture.seedPeers([StateSyncFixture.makeChannel(id: group, accessHash: 1, title: "G", isBroadcast: false)])
        store(2, [photo(2)], chat: group)
        cache(resource(2), "two")
        delete([2], chat: group)
        XCTAssertEqual(batches.with { $0 }.flatMap(read), ["one", "two"])
    }

    func testOnlyAReplacedPhotoIsTakenFromAnEdit() throws {
        store(1, [photo(1)])
        cache(resource(1), "first")
        func edit(_ media: [Media], _ text: String) {
            let updated = StoreMessage(id: messageId(friend, 1), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: baseDate + 1, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: friend, text: text, attributes: [], media: media)
            _ = fixture.transaction { transaction in
                transaction.updateMessage(self.messageId(self.friend, 1)) { old in
                    AssistantMessageHook.willEdit(old, to: updated, transaction: transaction)
                    return .update(updated)
                }
            }
        }
        edit([photo(1)], "caption")
        edit([photo(2)], "caption")
        edit([], "caption")
        wait()
        cache(resource(2), "second")
        XCTAssertEqual(batches.with { $0 }.map(read), [[], ["first"], ["second"]])
        XCTAssertEqual(links(), [])
    }

    func testWhatIsNeverSecured() throws {
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(9))
        let channel = StateSyncFixture.channelPeerId(301), protected = StateSyncFixture.channelPeerId(303)
        fixture.seedPeers([StateSyncFixture.makeChannel(id: channel, accessHash: 1, title: "C"), StateSyncFixture.makeChannel(id: protected, accessHash: 1, title: "P", isBroadcast: false).withUpdatedFlags([.copyProtectionEnabled])])
        know(known)
        var id: Int32 = 0
        func refused(_ name: String, _ attributes: [MessageAttribute] = [], flags: StoreMessageFlags = [.Incoming], chat: PeerId? = nil, namespace: MessageId.Namespace = Namespaces.Message.Cloud) {
            id += 1
            store(id, [photo(Int64(id))], attributes: attributes, flags: flags, chat: chat, namespace: namespace)
            cache(resource(Int64(id)), "never")
            delete([id], chat: chat, namespace: namespace)
            XCTAssertEqual(batches.with { $0.last?.secured?.count }, 0, name)
            XCTAssertEqual(links(), [], name)
        }
        refused("view once", [AutoclearTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil)])
        refused("timer", [AutoclearTimeoutMessageAttribute(timeout: 10, countdownBeginTime: nil)])
        refused("auto-delete message", [AutoremoveTimeoutMessageAttribute(timeout: 86_400, countdownBeginTime: nil)])
        refused("protected message", flags: [.Incoming, .CopyProtected])
        refused("protected group", chat: protected)
        refused("channel", chat: channel)
        refused("saved messages", chat: StateSyncFixture.accountPeerId)
        refused("secret chat", chat: secret)
        refused("scheduled", namespace: Namespaces.Message.ScheduledCloud)
        know(known.withUpdatedFlags([.copyProtectionEnabled]))
        refused("protected chat")
        know(known.withUpdatedAutoremoveTimeout(.known(.init(peerValue: 86_400))))
        refused("auto-delete chat")
        know(known)
        id += 1
        store(id, [photo(Int64(id))])
        cache(resource(Int64(id)), "ordinary")
        delete([id])
        XCTAssertEqual(links().count, 1)
    }

    func testOnlyPicturesAreTaken() throws {
        func video(_ flags: TelegramMediaVideoFlags = []) -> TelegramMediaFileAttribute { .Video(duration: 1, size: PixelDimensions(width: 10, height: 10), flags: flags, preloadSize: nil, coverTime: nil, videoCodec: nil) }
        let refused: [TelegramMediaFile] = [
            file(1, mime: "video/mp4", attributes: [video()]),
            file(2, mime: "video/mp4", attributes: [video([.instantRoundVideo])]),
            file(3, mime: "audio/ogg", attributes: [.Audio(isVoice: true, duration: 1, title: nil, performer: nil, waveform: nil)]),
            file(4, mime: "video/mp4", attributes: [.Animated, video()]),
            file(5, mime: "image/webp", attributes: [.Sticker(displayText: "a", packReference: nil, maskData: nil)]),
            file(6, mime: "application/pdf"),
            file(7, mime: "image/svg+xml"),
        ]
        for media in refused {
            let id = Int32(media.fileId.id)
            store(id, [media])
            cache(media.resource, "never")
            delete([id])
            XCTAssertEqual(batches.with { $0.last?.messages.first?.id.id }, id)
            XCTAssertEqual(batches.with { $0.last.map(read) }, [], "\(id)")
            XCTAssertEqual(links(), [], "\(id)")
        }
        store(10, [file(10, attributes: [.FileName(fileName: "contract.jpg"), .ImageSize(size: PixelDimensions(width: 4_000, height: 3_000))])])
        cache(file(10).resource, "contract")
        delete([10])
        let batch = try XCTUnwrap(batches.with { $0.last })
        XCTAssertEqual(read(batch), ["contract"])
        XCTAssertEqual(batch.photos(in: mediaBox).values.first?.first?.width, 4_000)
        XCTAssertEqual(batch.candidates().first?.candidate.message.media.first?.kind, .file)

        let large = file(11, size: ArchiveFoundPhoto.mostBytes + 1, preview: size(320, resource(11, "m")))
        store(11, [large])
        cache(large.resource, "too large")
        cache(resource(11, "m"), "its preview")
        delete([11])
        XCTAssertEqual(batches.with { $0.last.map(read) }, ["its preview"])
        XCTAssertEqual(batches.with { $0.last?.secured?.first?.photo.isSmall }, true)
    }

    func testTheBestSizeOnThisMacIsTaken() throws {
        store(1, [photo(1)])
        cache(resource(1, "m"), "small")
        delete([1])
        XCTAssertEqual(batches.with { $0.last.map(read) }, ["small"])
        XCTAssertEqual(batches.with { $0.last?.secured?.first?.photo.isSmall }, true)

        let text = "0123456789abcdefghij"
        let partly = photo(2, progressive: [5, 10, 20])
        store(2, [partly])
        mediaBox.storeResourceData(resource(2).id, range: 0 ..< 10, data: Data(text.utf8.prefix(10)))
        wait()
        delete([2])
        XCTAssertFalse(FileManager.default.fileExists(atPath: mediaBox.storePathsForId(resource(2).id).partial))
        XCTAssertEqual(batches.with { $0.last.map(read) }, ["0123456789"])
        XCTAssertEqual(batches.with { $0.last?.secured?.first?.photo.isSmall }, true)

        store(3, [photo(3)])
        delete([3])
        XCTAssertEqual(batches.with { $0.last.map(read) }, [], "nothing was downloaded")
    }

    func testAnAlbumAndTheArchiveTogether() throws {
        know(known)
        for id in 1 ... 3 {
            store(Int32(id), [photo(Int64(id))])
            cache(resource(Int64(id)), "picture \(id)")
        }
        delete([1, 2, 3])
        let batch = try XCTUnwrap(batches.with { $0.last })
        let archive = folder.appendingPathComponent("archive")
        let store = try ArchiveStore(directory: archive, key: ArchiveStore.makeKey(), keepDays: nil)
        let messages = batch.candidates().map(\.candidate.message)
        try store.save(messages, photos: batch.photos(in: mediaBox), as: .deleted)
        batch.removeLinks()
        let events = try store.events(account: StateSyncFixture.accountPeerId.toInt64(), chat: nil, after: nil, limit: 10)
        XCTAssertEqual(Set(events.compactMap { $0.message.media.first?.photo.flatMap { store.photo($0.file) } }), Set((1 ... 3).map { Data("picture \($0)".utf8) }))
    }

    func testAThousandPhotosAtOnce() {
        var times: [String: [Int]] = [:]
        for name in ["off", "on", "off", "on"] {
            rebuildFixture()
            useEncryption()
            friend = seedUserChat(500)
            if name == "on" { observe() } else { AssistantMessageHook.observer = nil }
            _ = transactionMs.swap(0)
            _ = batches.swap([])
            let bytes = String(repeating: "x", count: 100_000)
            let messages = (1 ... 1_000).map { id -> StoreMessage in
                cache(resource(Int64(id)), bytes)
                return StoreMessage(id: messageId(friend, Int32(id)), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: baseDate + Int32(id), flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: friend, text: "", attributes: [], media: [photo(Int64(id))])
            }
            _ = fixture.transaction { $0.addMessages(messages, location: .UpperHistoryBlock) }
            let mediaBox = self.mediaBox
            let ids = messages.compactMap { message -> MessageId? in if case let .Id(id) = message.id { return id } else { return nil } }
            let ms = fixture.transaction { transaction -> Double in
                let began = CFAbsoluteTimeGetCurrent()
                deleteStoredMessagesAsReceivedDeletion(transaction: transaction, mediaBox: mediaBox, ids: ids)
                return (CFAbsoluteTimeGetCurrent() - began) * 1_000
            }
            let began = CFAbsoluteTimeGetCurrent()
            wait()
            times[name, default: []].append(Int(ms ?? -1))
            times[name + " cache queue", default: []].append(Int((CFAbsoluteTimeGetCurrent() - began) * 1_000))
            if name == "on" {
                times["hook in µs", default: []].append(Int(transactionMs.with { $0 } * 1_000))
                XCTAssertEqual(batches.with { $0.first?.secured?.count }, 1_000)
                batches.with { $0.forEach { $0.removeLinks() } }
            }
            XCTAssertFalse(isCached(resource(1)))
        }
        print("PHOTOHOOK", times)
        XCTAssertLessThan(times["hook in µs"]?.max() ?? .max, 20_000)
    }
}
