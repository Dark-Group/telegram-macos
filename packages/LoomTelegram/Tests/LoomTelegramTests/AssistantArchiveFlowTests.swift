import AppKit
import LoomTelegram
import LoomUI
import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class AssistantArchiveFlowTests: XCTestCase {
    private func source(_ id: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent("AssistantUI/Sources/AssistantUI/Loom/\(id).loom"), encoding: .utf8)
    }

    private final class Harness {
        var calls = [String]()
        var requests = [[String]]()
        var sources = [String: (Value) -> Void]()
        var menu: [Value] = []
        let libraries = LoomTelegramLibraries.registry()

        init() {
            for name in ["records", "pauses", "settings"] {
                libraries.implementSource("assistantArchive." + name) { [unowned self] args, _, update in
                    if name == "records" { self.requests.append(args.map(\.text)) }
                    self.sources[name] = update
                    return {}
                }
            }
            for name in ["assistantArchive.loadMore", "assistantArchive.setImportant", "assistantArchive.openChat", "assistantArchive.change", "ui.open"] {
                libraries.implementAction(name) { [unowned self] args, _ in
                    self.calls.append(([String(name.split(separator: ".")[1])] + args.prefix(3).map(\.text)).joined(separator: " "))
                }
            }
            libraries.implementAction("ui.confirm") { [unowned self] args, call in
                self.calls.append("confirm")
                call.send(args[0].text, [])
            }
            libraries.implementAction("ui.menu") { [unowned self] args, _ in self.menu = args[1].asList ?? [] }
        }
    }

    private func open(_ id: String, _ h: Harness, state: [String: Value] = [:]) throws -> LoomRuntime {
        let document = try Document(data: LoomCompiler.compile(try source(id), prelude: LoomPrelude.telegram, libraries: h.libraries, trust: .app).encoded())
        let runtime = LoomRuntime(document: document, initialState: state, lazy: false, libraries: h.libraries, trust: .app)
        runtime.activateSources()
        _ = runtime.flush()
        return runtime
    }

    private func pump(_ runtime: LoomRuntime, _ seconds: Double = 0.05) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        _ = runtime.flush()
    }

    private func elements(_ runtime: LoomRuntime, _ match: (Element) -> Bool = { _ in true }) -> [Element] {
        _ = runtime.flush()
        var found = [Element]()
        func visit(_ element: Element) { if match(element) { found.append(element) }; element.children.forEach(visit) }
        visit(runtime.root)
        return found
    }

    private func openView(_ h: Harness) throws -> (view: LoomView, window: NSWindow) {
        let document = try Document(data: LoomCompiler.compile(try source("assistant.archive"), prelude: LoomPrelude.telegram, libraries: h.libraries, trust: .app).encoded())
        var context = LoomUIContext(theme: .light, localize: { $0 })
        context.libraries = h.libraries
        let frame = CGRect(x: 0, y: 0, width: 500, height: 700)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = LoomView(document: document, context: context, frame: frame, trust: .app)
        window.contentView = view
        return (view, window)
    }

    private func texts(_ runtime: LoomRuntime) -> [String] {
        return elements(runtime) { $0.kind == .text }.map(\.style.text)
    }

    private func has(_ runtime: LoomRuntime, _ id: String) -> Bool {
        return !elements(runtime) { $0.style.id == id }.isEmpty
    }

    private func tap(_ runtime: LoomRuntime, _ id: String) throws {
        let element = try XCTUnwrap(elements(runtime) { $0.style.id == id }.first, id)
        let target = try XCTUnwrap(([element] + element.children).first { $0.style.onTap != nil }, id)
        runtime.perform(action: try XCTUnwrap(target.style.onTap), on: target)
        pump(runtime)
    }

    private func side(_ parts: [(String, Bool)], media: [(String, String)] = []) -> Value {
        return .record([
            "parts": .list(parts.map { .record(["text": .string($0.0), "changed": .bool($0.1)]) }),
            "media": .list(media.map { .record(["kind": .string($0.0), "name": .string($0.1)]) }),
        ])
    }

    private func row(_ id: Int, kind: String, at: Int = 1_000, author: String = "Ann", incoming: Bool = true, before: Value? = nil, after: Value? = nil, important: Bool = false) -> Value {
        return .record([
            "id": .int(id), "chat": .string("77"), "message": .int(id * 10), "title": .string("Ann"), "author": .string(author), "incoming": .bool(incoming),
            "sentAt": .int(500), "at": .int(at), "kind": .string(kind), "before": before ?? side([("old text", false)]), "after": after ?? side([]), "important": .bool(important),
        ])
    }

    private func page(_ rows: [Value], more: Bool = false) -> Value {
        return .record(["ready": .bool(true), "rows": .list(rows), "hasMore": .bool(more), "revision": .int(1)])
    }

    private func settings(on: Bool = true, keepDays: Int = 365, chosen: Int? = nil, hasFile: Bool = true, damaged: Bool = false) -> Value {
        return .record([
            "ready": .bool(true), "isOn": .bool(on), "keepDays": .int(keepDays), "keepChoices": .list([30, 90, 180, 365].map(Value.int)),
            "chosen": chosen.map(Value.int) ?? .null, "hasFile": .bool(hasFile), "hasUnreadableFile": .bool(damaged),
        ])
    }

    func testBothScreensCompileOnlyForTheApp() throws {
        for id in ["assistant.archive", "assistant.settings"] {
            XCTAssertThrowsError(try LoomCompiler.compile(try source(id), prelude: LoomPrelude.telegram, libraries: LoomTelegramLibraries.registry(), trust: .user), id)
        }
    }

    func testARecordSaysWhatHappenedAndNeverWhoDeleted() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        h.sources["records"]?(page([
            row(1, kind: "deleted"),
            row(2, kind: "missing"),
            row(3, kind: "edited", before: side([("Price ", false), ("4", true)]), after: side([("Price ", false), ("5", true)])),
            row(4, kind: "gone", incoming: false),
        ]))
        let shown = texts(runtime)
        XCTAssertEqual(shown.filter { $0 == "Assistant.Archive.Deleted" }.count, 1)
        XCTAssertEqual(shown.filter { $0 == "Assistant.Archive.Missing" }.count, 1)
        XCTAssertEqual(shown.filter { $0 == "Assistant.Archive.Gone" }.count, 1)
        XCTAssertEqual(shown.filter { $0 == "Assistant.Archive.Before" }.count, 2)
        XCTAssertEqual(shown.filter { $0 == "Assistant.Archive.After" }.count, 1)
        XCTAssertTrue(shown.contains("Assistant.Archive.You"))
    }

    func testFilterAndSearchAskForOtherRecords() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        XCTAssertEqual(h.requests.last, ["all", "", ""])
        runtime.set("kind", .int(1))
        pump(runtime)
        XCTAssertEqual(h.requests.last, ["deleted", "", ""])
        runtime.set("applied", .string("price"))
        pump(runtime)
        XCTAssertEqual(h.requests.last, ["deleted", "price", ""])
        h.sources["records"]?(page([]))
        XCTAssertTrue(texts(runtime).contains("Assistant.Archive.NothingFound"))
    }

    func testTheListFollowsEveryFilterWhenRecordsArriveFromAnotherThread() throws {
        let h = Harness()
        let (view, window) = try openView(h)
        defer { window.close() }
        let all = (1 ... 40).map { row($0, kind: $0 % 2 == 0 ? "deleted" : "edited", at: 5_000 - $0) }
        let deleted = all.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        let edited = all.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        for (kind, rows, expected) in [(0, all, [1, 2, 3]), (1, deleted, [2, 4, 6]), (0, all, [1, 2, 3]), (2, edited, [1, 3, 5]), (1, deleted, [2, 4, 6]), (0, all, [1, 2, 3])] {
            view.runtime.set("kind", .int(kind))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let send = try XCTUnwrap(h.sources["records"])
            let page = page(rows)
            DispatchQueue.global().async { send(page) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            XCTAssertEqual(records(view).prefix(3), expected[...], "filter \(kind)")
        }
    }

    private func records(_ view: LoomView) -> [Int] {
        let rows = elements(view.runtime) { $0.style.id.hasPrefix("record-") }
        return rows.map { (view.renderedFrame($0).minY, Int($0.style.id.dropFirst(7)) ?? 0) }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    func testOneChatCanBeWidenedToAllChats() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h, state: ["chat": .string("77")])
        XCTAssertEqual(h.requests.last, ["all", "", "77"])
        try tap(runtime, "allChats")
        XCTAssertEqual(h.requests.last, ["all", "", ""])
        XCTAssertFalse(has(runtime, "allChats"))
    }

    func testTheEmptyWindowExplainsItself() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        h.sources["records"]?(page([]))
        h.sources["settings"]?(settings())
        XCTAssertTrue(texts(runtime).contains("Assistant.Archive.Empty"))
        XCTAssertFalse(has(runtime, "openSettings"))
        XCTAssertFalse(texts(runtime).contains("Assistant.Archive.Unreadable"))
        h.sources["settings"]?(settings(on: false, damaged: true))
        XCTAssertTrue(texts(runtime).contains("Assistant.Archive.Off"))
        XCTAssertTrue(texts(runtime).contains("Assistant.Archive.Unreadable"))
        try tap(runtime, "openSettings")
        XCTAssertEqual(h.calls.map { $0.split(separator: " ").prefix(2).joined(separator: " ") }, ["open assistant.settings"])
    }

    func testMarkAndGoToChat() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        h.sources["records"]?(page([row(1, kind: "deleted"), row(2, kind: "deleted", important: true)]))
        try tap(runtime, "important-1")
        try tap(runtime, "important-2")
        try tap(runtime, "chat-1")
        XCTAssertEqual(h.calls, ["setImportant 1 true", "setImportant 2 false", "openChat 77 10 500"])
    }

    func testTheTimeWithoutSavingIsShownBetweenTheRecordsItSeparates() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        h.sources["pauses"]?(.list([[2_500, 2_600], [1_200, 1_500], [100, 200]].map { .record(["began": .int($0[0]), "ended": .int($0[1])]) }))
        h.sources["records"]?(page([row(1, kind: "deleted", at: 2_000), row(2, kind: "deleted", at: 1_000)]))
        let order = elements(runtime) { $0.style.id.hasPrefix("record-") || $0.style.text == "Assistant.Archive.Pause" }.map { $0.style.id.isEmpty ? "pause" : $0.style.id }
        XCTAssertEqual(order, ["pause", "record-1", "pause", "record-2"])
        runtime.set("query", .string("a"))
        XCTAssertFalse(texts(runtime).contains("Assistant.Archive.Pause"))
    }

    func testTenThousandRecordsBuildOnlyWhatIsNearTheScreen() throws {
        let h = Harness()
        let (view, window) = try openView(h)
        defer { window.close() }
        let rows = (1 ... 10_000).map { row($0, kind: $0 % 2 == 0 ? "deleted" : "gone", at: 20_000 - $0) }
        h.sources["records"]?(page(rows, more: true))
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertGreaterThan(records(view).count, 3)
        XCTAssertLessThan(records(view).count, 200)
    }

    func testSettings() throws {
        let h = Harness()
        let runtime = try open("assistant.settings", h)
        h.sources["settings"]?(settings(on: false, hasFile: false))
        XCTAssertFalse(has(runtime, "chats"))
        XCTAssertFalse(has(runtime, "delete"))
        try tap(runtime, "save")
        h.sources["settings"]?(settings(keepDays: 90, chosen: 2))
        try tap(runtime, "save")
        try tap(runtime, "keep")
        XCTAssertEqual(h.menu.count, 4)
        runtime.handle("keepPicked", [.int(365)])
        runtime.handle("keepPicked", [.int(30)])
        pump(runtime)
        try tap(runtime, "delete")
        XCTAssertEqual(h.calls, ["change on", "change off", "change keepDays 365", "confirm", "change keepDays 30", "confirm", "change deleteEverything"])
    }
}
