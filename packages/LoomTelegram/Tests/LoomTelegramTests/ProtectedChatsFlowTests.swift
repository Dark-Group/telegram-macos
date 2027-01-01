import AppKit
import LoomTelegram
import LoomUI
import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class ProtectedChatsFlowTests: XCTestCase {
    private static var packages: URL {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return root
    }

    private var calls = [String]()
    private var menu = [Value]()
    private var update: ((Value) -> Void)?
    private var send: ((String, [Value]) -> Void)?

    private func open(_ path: String, _ sources: [String: Value], state: [String: Value] = [:], actions: [String]) throws -> LoomRuntime {
        let libraries = LoomTelegramLibraries.registry()
        for (name, value) in sources {
            libraries.implementSource(name) { [unowned self] _, call, update in
                self.update = update
                self.send = call.send
                update(value)
                return {}
            }
        }
        for name in actions + ["ui.done", "ui.shake", "ui.focus"] {
            libraries.implementAction(name) { [unowned self] args, _ in
                self.calls.append(([String(name.split(separator: ".")[1])] + args.map(\.text)).joined(separator: " "))
            }
        }
        libraries.implementAction("ui.menu") { [unowned self] args, _ in self.menu = args[1].asList ?? [] }
        let source = try String(contentsOf: Self.packages.appendingPathComponent(path), encoding: .utf8)
        let document = try Document(data: LoomCompiler.compile(source, prelude: LoomPrelude.telegram, libraries: libraries, trust: .app).encoded())
        let runtime = LoomRuntime(document: document, initialState: state, lazy: false, libraries: libraries, trust: .app)
        runtime.activateSources()
        _ = runtime.flush()
        return runtime
    }

    private func elements(_ runtime: LoomRuntime) -> [Element] {
        var found = [Element]()
        func visit(_ element: Element) { found.append(element); element.children.forEach(visit) }
        visit(runtime.root)
        return found
    }

    private func has(_ runtime: LoomRuntime, _ id: String) -> Bool {
        return elements(runtime).contains { $0.style.id == id }
    }

    private func texts(_ runtime: LoomRuntime) -> String {
        return elements(runtime).map(\.style.text).joined(separator: "|")
    }

    private func tap(_ runtime: LoomRuntime, _ id: String) throws {
        let element = try XCTUnwrap(elements(runtime).first { $0.style.id == id }, id)
        runtime.perform(action: try XCTUnwrap(element.style.onTap), on: element)
        _ = runtime.flush()
    }

    private func push(_ runtime: LoomRuntime, _ value: Value) {
        update?(value)
        _ = runtime.flush()
    }

    private func emit(_ runtime: LoomRuntime, _ event: String) throws {
        try XCTUnwrap(send)(event, [])
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        _ = runtime.flush()
    }

    private func lock(touchId: Bool = true, verifying: Bool = false, notice: String? = nil, wait: Int = 0, face: Value = .null, recovery: String? = nil, canRetry: Bool = false) -> Value {
        return .record(["coldStart": .bool(false), "logout": .bool(true), "touchId": .bool(touchId), "verifying": .bool(verifying), "recovery": recovery.map(Value.string) ?? .null, "canRetry": .bool(canRetry), "actions": .list([]), "notice": notice.map(Value.string) ?? .null, "wait": .int(wait), "face": face])
    }

    private func check(_ state: Value) throws -> LoomRuntime {
        return try open("PasscodeUI/Sources/PasscodeUI/Loom/passcode.check.loom", ["coldStartLock.state": state], state: ["heading": .string("Open protected chats")], actions: ["submit", "retry", "touchId", "stopFace", "retryFace", "logOut"].map { "coldStartLock." + $0 })
    }

    func testCheckOffersThePasscodeAndTheFingerButNeverErases() throws {
        let runtime = try check(lock())
        XCTAssertTrue(texts(runtime).contains("Open protected chats"))
        XCTAssertTrue(has(runtime, "passcode"))
        XCTAssertFalse(has(runtime, "logout"))
        try tap(runtime, "submit")
        try tap(runtime, "touchId")
        XCTAssertEqual(calls, ["submit", "touchId"])
        push(runtime, lock(touchId: false))
        XCTAssertFalse(has(runtime, "touchId"))
        let source = try String(contentsOf: Self.packages.appendingPathComponent("PasscodeUI/Sources/PasscodeUI/Loom/passcode.check.loom"), encoding: .utf8)
        XCTAssertFalse(source.contains("logOut"))
        XCTAssertTrue(source.contains("\nScrollView {"), "without it the modal has no height")
    }

    func testCheckEndsOnlyWhenTheLockSaysSoOrTheUserCancels() throws {
        let runtime = try check(lock())
        try emit(runtime, "lockRejected")
        XCTAssertEqual(calls, ["shake passcode"])
        try emit(runtime, "lockUnlocked")
        XCTAssertEqual(calls.last, "done true")
        try tap(runtime, "cancel")
        XCTAssertEqual(calls.last, "done false")
    }

    func testCheckShowsTheFaceStepAndTheSecondKey() throws {
        let runtime = try check(lock(face: .record(["hint": .string("find"), "action": .null, "light": .bool(false), "miss": .null])))
        XCTAssertTrue(has(runtime, "faceText"))
        XCTAssertFalse(has(runtime, "passcode"))
        XCTAssertTrue(has(runtime, "cancel"))
        for notice in ["faceNeedsPasscode", "faceNeedsFinger", "faceNeedsBoth"] {
            push(runtime, lock(notice: notice))
            XCTAssertTrue(has(runtime, "notice"), notice)
            XCTAssertTrue(has(runtime, "retryFace"), notice)
        }
        push(runtime, lock(wait: 61))
        XCTAssertTrue(has(runtime, "notice"))
        XCTAssertFalse(has(runtime, "retryFace"))
    }

    func testCheckWithADamagedKeyOffersNothingToType() throws {
        let runtime = try check(lock(recovery: "damaged", canRetry: true))
        XCTAssertFalse(has(runtime, "passcode"))
        try tap(runtime, "retry")
        XCTAssertEqual(calls, ["retry"])
    }

    private func settings(isOn: Bool = true, count: Int = 2, hasPasscode: Bool = true, chats: [(String, String)]? = nil, locked: [(String, String)] = [], archive: Bool = false, archived: Int = 0) -> Value {
        let rows = { (chats: [(String, String)]) in Value.list(chats.map { .record(["id": .string($0.0), "name": .string($0.1)]) }) }
        return .record(["ready": .bool(true), "isOn": .bool(isOn), "minutes": .int(5), "times": .list([.int(1), .int(5), .int(15)]), "count": .int(count), "hasPasscode": .bool(hasPasscode), "chats": chats.map(rows) ?? .null, "locked": chats == nil ? .null : rows(locked), "archive": .bool(archive), "archived": .int(archived)])
    }

    private func page(_ state: Value) throws -> LoomRuntime {
        return try open("AssistantUI/Sources/AssistantUI/Loom/assistant.protected.loom", ["protectedChats.state": state], actions: ["protectedChats.change"])
    }

    func testSettingsShowNoNamesBeforeTheCheck() throws {
        let runtime = try page(settings())
        XCTAssertFalse(elements(runtime).contains { $0.style.id.hasPrefix("chat-") })
        try tap(runtime, "show")
        XCTAssertEqual(calls, ["change show"])
        push(runtime, settings(chats: [("10", "Alice"), ("11", "Bob")]))
        XCTAssertTrue(texts(runtime).contains("Alice"))
        try tap(runtime, "takeOut-11")
        try tap(runtime, "lock")
        XCTAssertEqual(calls, ["change show", "change takeOut 11", "change lock"])
        push(runtime, settings())
        XCTAssertFalse(texts(runtime).contains("Alice"))
        XCTAssertFalse(texts(runtime).contains("Bob"))
    }

    func testSettingsListBothLevelsAfterTheCheck() throws {
        let runtime = try page(settings())
        XCTAssertTrue(texts(runtime).contains("Assistant.Locked.Limits"))
        XCTAssertFalse(texts(runtime).contains("Assistant.Locked.Chats"))
        push(runtime, settings(chats: [("10", "Alice")], locked: [("11", "Bob")]))
        XCTAssertTrue(texts(runtime).contains("Assistant.Locked.Chats"))
        XCTAssertTrue(texts(runtime).contains("Assistant.Protected.Chats"))
        try tap(runtime, "takeOut-11")
        XCTAssertEqual(calls, ["change takeOut 11"])
        push(runtime, settings(chats: [], locked: [("11", "Bob")]))
        XCTAssertFalse(texts(runtime).contains("Assistant.Protected.Chats"))
        XCTAssertTrue(has(runtime, "lock"))
    }

    func testTheArchiveHasASwitchOfItsOwn() throws {
        let runtime = try page(settings(count: 0))
        XCTAssertFalse(texts(runtime).contains("Assistant.ArchivedChats.Count"))
        try tap(runtime, "archive")
        push(runtime, settings(count: 0, archive: true, archived: 7))
        XCTAssertTrue(texts(runtime).contains("Assistant.ArchivedChats.Count"))
        XCTAssertFalse(has(runtime, "show"))
        try tap(runtime, "archive")
        XCTAssertEqual(calls, ["change archiveOn", "change archiveOff"])
        push(runtime, settings(isOn: false, count: 0))
        XCTAssertFalse(has(runtime, "archive"))
    }

    func testPageOfTheLockedArchive() throws {
        let runtime = try open("AssistantUI/Sources/AssistantUI/Loom/assistant.locked.loom", ["protectedChats.chat": .record(["name": .string("Archived Chats"), "archive": .bool(true)])], actions: ["protectedChats.open"])
        XCTAssertTrue(texts(runtime).contains("Assistant.ArchivedChats.Locked"))
        XCTAssertFalse(texts(runtime).contains("Assistant.Locked.Title"))
        try tap(runtime, "open")
        XCTAssertEqual(calls, ["open"])
    }

    func testPageOfALockedChatShowsTheNameAndOpensWithAClickOrReturn() throws {
        let runtime = try open("AssistantUI/Sources/AssistantUI/Loom/assistant.locked.loom", ["protectedChats.chat": .record(["name": .string("Alice")])], actions: ["protectedChats.open"])
        XCTAssertTrue(texts(runtime).contains("Alice"))
        XCTAssertTrue(texts(runtime).contains("Assistant.Locked.Title"))
        XCTAssertEqual(calls, [])
        try tap(runtime, "open")
        XCTAssertEqual(calls, ["open"])
        XCTAssertEqual(runtime.document.meta["returnKey"], .string("open"))
    }

    func testSwitchTimeAndWarning() throws {
        let runtime = try page(settings(isOn: false, count: 0))
        XCTAssertFalse(has(runtime, "minutes"))
        XCTAssertFalse(has(runtime, "show"))
        try tap(runtime, "switch")
        push(runtime, settings(count: 0))
        XCTAssertFalse(has(runtime, "show"))
        XCTAssertFalse(has(runtime, "warning"))
        try tap(runtime, "switch")
        try tap(runtime, "minutes")
        XCTAssertEqual(menu.count, 3)
        XCTAssertEqual(calls, ["change on", "change off"])
        push(runtime, settings(hasPasscode: false))
        XCTAssertTrue(has(runtime, "warning"))
    }

    private func quiet(isOn: Bool = true, reads: [(String, String)] = [], silent: [(String, String)] = [], archiveTab: Bool = false) -> Value {
        let rows = { (chats: [(String, String)]) in Value.list(chats.map { .record(["id": .string($0.0), "name": .string($0.1)]) }) }
        return .record(["ready": .bool(true), "isOn": .bool(isOn), "reads": rows(reads), "silent": rows(silent), "archiveTab": .bool(archiveTab)])
    }

    func testTheArchiveTabHasASwitchThatNeedsNoQuietChats() throws {
        let runtime = try open("AssistantUI/Sources/AssistantUI/Loom/assistant.quiet.loom", ["quietChats.state": quiet(isOn: false)], actions: ["quietChats.change"])
        try tap(runtime, "archiveTab")
        push(runtime, quiet(isOn: false, archiveTab: true))
        try tap(runtime, "archiveTab")
        XCTAssertEqual(calls, ["change tabArchive", "change listArchive"])
    }

    func testQuietChatsAreListedByLevelAndCanBePickedAndRemoved() throws {
        let runtime = try open("AssistantUI/Sources/AssistantUI/Loom/assistant.quiet.loom", ["quietChats.state": quiet(isOn: false)], actions: ["quietChats.change"])
        XCTAssertFalse(has(runtime, "choose-reads"))
        try tap(runtime, "switch")
        push(runtime, quiet())
        XCTAssertTrue(texts(runtime).contains("Assistant.Quiet.Reads.Info"))
        XCTAssertTrue(texts(runtime).contains("Assistant.Quiet.Silent.Info"))
        try tap(runtime, "choose-reads")
        try tap(runtime, "choose-silent")
        push(runtime, quiet(reads: [("10", "Work")], silent: [("11", "Alice")]))
        XCTAssertTrue(texts(runtime).contains("Work"))
        try tap(runtime, "remove-10")
        try tap(runtime, "remove-11")
        try tap(runtime, "switch")
        XCTAssertEqual(calls, ["change on", "change choose reads", "change choose silent", "change remove 10", "change remove 11", "change off"])
    }

    func testCardOfTheSpaceLeavesAndAddsChats() throws {
        let runtime = try open("WidgetUI/Sources/WidgetUI/Loom/widget.protectedspace.loom", [:], actions: ["widgetHiddenSpace.leave", "widgetHiddenSpace.hideChats", "widgetHiddenSpace.explain"])
        try tap(runtime, "add")
        try tap(runtime, "leave")
        XCTAssertEqual(calls, ["hideChats", "leave"])
        XCTAssertFalse(texts(runtime).contains("HiddenChats.Widget.Phrase"))
        XCTAssertFalse(texts(runtime).contains("HiddenChats.Widget.Calls"))
    }
}
