import AssistantKit
import XCTest

final class ArchiveFilterTests: XCTestCase {
    private func candidate(_ chat: ArchiveCandidate.Chat = .person, incoming: Bool = true, replacement: ArchiveCandidate.Content? = nil) -> ArchiveCandidate {
        return ArchiveCandidate(message: ArchivedMessage(id: .init(account: 1, chat: 2, message: 3), isIncoming: incoming, sentAt: 0, text: "old"), chat: chat, content: .init(text: "old", mediaIds: ["photo 1"]), replacement: replacement)
    }

    private func skip(_ change: (inout ArchiveCandidate) -> Void) -> ArchiveSkip? {
        var value = candidate()
        change(&value)
        return value.skip
    }

    func testOnlyPeopleAndGroupsAreSaved() {
        XCTAssertNil(candidate(.person).skip)
        XCTAssertNil(candidate(.group).skip)
        XCTAssertNil(candidate(.supergroup).skip)
        XCTAssertEqual(candidate(.channel).skip, .channel)
        XCTAssertEqual(candidate(.secret).skip, .secretChat)
        XCTAssertEqual(candidate(.savedMessages).skip, .savedMessages)
        XCTAssertEqual(candidate(.unknown).skip, .unknownChat)
    }

    func testProtectedMessagesAreNeverSaved() {
        XCTAssertEqual(skip { $0.isExpiring = true }, .expiring)
        XCTAssertEqual(skip { $0.isInAutoDeleteChat = true }, .autoDeleteChat)
        XCTAssertEqual(skip { $0.isCopyProtected = true }, .copyProtected)
        XCTAssertEqual(skip { $0.isInHiddenChat = true }, .hiddenChat)
        XCTAssertEqual(skip { $0.areChatSettingsUnknown = true }, .unknownSettings)
        XCTAssertEqual(skip { $0.isService = true }, .service)
        XCTAssertEqual(skip { $0.isRegular = false }, .notRegular)
    }

    func testDeletionsOfBothSidesAreSaved() {
        XCTAssertNil(candidate(incoming: true).skip)
        XCTAssertNil(candidate(incoming: false).skip)
    }

    func testOnlyRealEditsOfIncomingMessagesAreSaved() {
        XCTAssertNil(candidate(replacement: .init(text: "new", mediaIds: ["photo 1"])).skip)
        XCTAssertNil(candidate(replacement: .init(text: "old", mediaIds: ["photo 2"])).skip)
        XCTAssertNil(candidate(replacement: .init(text: "old", mediaIds: [])).skip)
        XCTAssertEqual(candidate(replacement: .init(text: "old", mediaIds: ["photo 1"])).skip, .sameContent)
        XCTAssertEqual(candidate(incoming: false, replacement: .init(text: "new", mediaIds: [])).skip, .ownEdit)
    }

    func testAnEditDoesNotOpenAProtectedChat() {
        var value = candidate(.secret, replacement: .init(text: "new", mediaIds: []))
        XCTAssertEqual(value.skip, .secretChat)
        value.chat = .person
        value.isCopyProtected = true
        XCTAssertEqual(value.skip, .copyProtected)
    }
}
