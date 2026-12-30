import AppKit
import LoomTelegram
import LoomUI
import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class AssistantArchiveFlowTests: XCTestCase {
    private var folder: URL {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("AssistantUI/Sources/AssistantUI/Loom")
    }

    private func compile(_ id: String, _ libraries: LoomLibraries, trust: LoomTrust = .app) throws -> Document {
        let source = try String(contentsOf: folder.appendingPathComponent("\(id).loom"), encoding: .utf8)
        return try Document(data: LoomCompiler.compile(source, prelude: LoomPrelude.telegram, libraries: libraries, trust: trust, modules: LoomScreenBuild.moduleFiles(root: folder)).encoded())
    }

    private final class Harness {
        var calls = [String]()
        var requests = [[String]]()
        var sources = [String: (Value) -> Void]()
        var menu: [Value] = []
        var knowsWhatIsSaved = true
        let libraries = LoomTelegramLibraries.registry()

        init() {
            for name in ["records", "pauses", "settings", "versions", "warnings", "unanswered", "reminders", "reminderTimes", "calendar", "isSaved"] {
                libraries.implementSource("assistantArchive." + name) { [unowned self] args, _, update in
                    if name == "records" || name == "calendar" { self.requests.append(args.map(\.text)) }
                    self.sources[name] = update
                    if name == "isSaved", self.knowsWhatIsSaved { update(.bool(true)) }
                    return {}
                }
            }
            for name in ["assistantArchive.loadMore", "assistantArchive.setImportant", "assistantArchive.openChat", "assistantArchive.change", "ui.open", "assistantArchive.answer", "assistantArchive.silence", "assistantArchive.showWarning", "assistantArchive.confirmDeal", "assistantArchive.remind", "assistantArchive.finishReminder", "assistantArchive.postponeReminder", "assistantArchive.closePanel", "assistantArchive.openReminder", "assistantArchive.openScheduled", "assistantArchive.schedule", "assistantArchive.pickPerson"] {
                libraries.implementAction(name) { [unowned self] args, _ in
                    self.calls.append(([String(name.split(separator: ".")[1])] + args.prefix(5).map(\.text)).joined(separator: " "))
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
        let document = try compile(id, h.libraries)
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
        let document = try compile("assistant.archive", h.libraries)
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

    private func side(_ parts: [(String, Bool)], media: [Value] = []) -> Value {
        return .record(["parts": .list(parts.map { .record(["text": .string($0.0), "changed": .bool($0.1)]) }), "media": .list(media)])
    }

    private func photo(_ id: String, image: String = "", small: Bool = false, kind: String = "photo", name: String = "") -> Value {
        let size = image == "" ? 0 : 1_000
        return .record(["kind": .string(kind), "name": .string(name), "id": .string(id), "image": .string(image), "width": .int(size), "height": .int(size / 2), "small": .bool(small)])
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

    private func settings(on: Bool = true, keepDays: Int = 365, chosen: Int? = nil, excluded: Int = 0, hasFile: Bool = true, damaged: Bool = false, shown: Int = 0) -> Value {
        return .record([
            "ready": .bool(true), "isOn": .bool(on), "keepDays": .int(keepDays), "keepChoices": .list([30, 90, 180, 365].map(Value.int)),
            "chosen": chosen.map(Value.int) ?? .null, "excluded": .int(excluded), "hasFile": .bool(hasFile), "hasUnreadableFile": .bool(damaged),
            "rules": .list([("cardChanged", true), ("promiseDeleted", false)].map { .record(["name": .string($0.0), "on": .bool($0.1)]) }), "hasPanel": .bool(true),
            "shown": .int(shown), "helped": .int(1), "falseAlarms": .int(0),
        ])
    }

    func testBothScreensCompileOnlyForTheApp() throws {
        for id in ["assistant.archive", "assistant.settings", "assistant.versions", "assistant.panel", "assistant.remind", "assistant.calendar", "assistant.plan"] {
            XCTAssertThrowsError(try compile(id, LoomTelegramLibraries.registry(), trust: .user), id)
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

    private func pictures(_ runtime: LoomRuntime) -> [Element] {
        return elements(runtime) { $0.style.id.hasPrefix("photo-") }
    }

    func testASavedPhotoIsShownAndOpens() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        h.sources["records"]?(page([
            row(1, kind: "deleted", before: side([], media: [photo("a", image: "media:1")])),
            row(2, kind: "missing", before: side([], media: [photo("b", image: "media:2", small: true)])),
            row(3, kind: "deleted", before: side([], media: [photo("c", image: "media:3", kind: "file", name: "contract.jpg")])),
        ]))
        XCTAssertEqual(pictures(runtime).map(\.style.image), ["media:1", "media:2", "media:3"])
        XCTAssertEqual(pictures(runtime).first.map { [$0.style.width, $0.style.height] }, [280, 140])
        XCTAssertEqual(texts(runtime).filter { $0 == "Assistant.Archive.PhotoSmall" }.count, 1)
        XCTAssertTrue(texts(runtime).contains("contract.jpg"))
        XCTAssertFalse(texts(runtime).contains("Assistant.Archive.PhotoNotSaved"))
        try tap(runtime, "photo-media:1")
        XCTAssertEqual(h.calls.count, 1)
        XCTAssertTrue(h.calls[0].hasPrefix("open assistant.photo"))
    }

    func testAPhotoWithoutAPictureSaysSo() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        h.sources["records"]?(page([row(1, kind: "deleted", before: side([], media: [photo("")]))]))
        XCTAssertTrue(texts(runtime).contains("Assistant.Archive.PhotoNotSaved"))
        XCTAssertEqual(pictures(runtime).count, 0)
    }

    func testBothPhotosOfAReplacementAreShownAndAnUntouchedOneIsOnlyNamed() throws {
        let h = Harness()
        let runtime = try open("assistant.archive", h)
        h.sources["records"]?(page([row(1, kind: "edited", before: side([], media: [photo("a", image: "media:old")]), after: side([], media: [photo("b", image: "media:new")]))]))
        XCTAssertEqual(pictures(runtime).map(\.style.image), ["media:old", "media:new"])
        h.sources["records"]?(page([row(1, kind: "edited", before: side([], media: [photo("a")]), after: side([], media: [photo("b", image: "media:new")]))]))
        XCTAssertEqual(pictures(runtime).map(\.style.image), ["media:new"])
        XCTAssertTrue(texts(runtime).contains("Assistant.Archive.PhotoNotSaved"))
        for before in ["a", ""] {
            h.sources["records"]?(page([row(1, kind: "edited", before: side([("x", true)], media: [photo(before)]), after: side([("y", true)], media: [photo("a", image: "media:same")]))]))
            XCTAssertEqual(pictures(runtime).count, 0, "the caption changed, not the photo")
            XCTAssertFalse(texts(runtime).contains("Assistant.Archive.PhotoNotSaved"))
            XCTAssertEqual(texts(runtime).filter { $0 == "Chat.List.Photo" }.count, 2)
        }
    }

    func testTheVersionsOfOneMessage() throws {
        let h = Harness()
        let runtime = try open("assistant.versions", h, state: ["chat": .string("77"), "message": .int(5)])
        XCTAssertFalse(has(runtime, "empty"))
        h.sources["versions"]?(.record(["ready": .bool(true), "rows": .list([
            row(1, kind: "edited", before: side([("Price ", false), ("4", true)]), after: side([("Price ", false), ("5", true)])),
            row(2, kind: "edited", before: side([], media: [photo("a", image: "media:old")]), after: side([], media: [photo("b", image: "media:new")])),
        ])]))
        XCTAssertTrue(has(runtime, "version-1") && has(runtime, "version-2"))
        XCTAssertEqual(texts(runtime).filter { $0 == "Assistant.Archive.Before" }.count, 2)
        XCTAssertEqual(pictures(runtime).map(\.style.image), ["media:old", "media:new"])
        h.sources["versions"]?(.record(["ready": .bool(true), "rows": .list([])]))
        XCTAssertTrue(has(runtime, "empty"))
    }

    func testThePhotoFitsTheWindowAndClosesOnAClick() throws {
        let h = Harness()
        var closed = 0
        h.libraries.implementAction("ui.done") { _, _ in closed += 1 }
        let runtime = try open("assistant.photo", h, state: ["photo": photo("a", image: "media:1", small: true), "viewportWidth": .int(580), "viewportHeight": .int(1_080)])
        let picture = try XCTUnwrap(elements(runtime) { $0.style.id == "picture" }.first)
        XCTAssertEqual([picture.style.width, picture.style.height], [500, 250])
        XCTAssertTrue(texts(runtime).contains("Assistant.Archive.PhotoSmall"))
        try tap(runtime, "close")
        XCTAssertEqual(closed, 1)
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

    func testAChatThatIsNotSavedSaysSo() throws {
        let h = Harness()
        let archive = try open("assistant.archive", h, state: ["chat": .string("77")])
        h.sources["records"]?(page([]))
        h.sources["settings"]?(settings())
        XCTAssertTrue(texts(archive).contains("Assistant.Archive.Empty"))
        h.sources["isSaved"]?(.bool(false))
        XCTAssertTrue(texts(archive).contains("Assistant.Archive.NotSaved"))
        XCTAssertFalse(texts(archive).contains("Assistant.Archive.Empty"))
        h.sources["settings"]?(settings(on: false))
        XCTAssertTrue(texts(archive).contains("Assistant.Archive.Off"))

        let panel = try open("assistant.panel", h, state: ["chat": .string("77"), "isPerson": .bool(true)])
        h.sources["isSaved"]?(.bool(false))
        XCTAssertFalse(texts(panel).contains("Assistant.Panel.NotSaved"), "nothing is said before the chat was read")
        h.sources["warnings"]?(rows([]))
        XCTAssertTrue(texts(panel).contains("Assistant.Panel.NotSaved"))
        XCTAssertFalse(texts(panel).contains("Assistant.Panel.NoWarnings"))
        h.sources["isSaved"]?(.bool(true))
        XCTAssertTrue(texts(panel).contains("Assistant.Panel.NoWarnings"))
    }

    func testNothingIsSaidBeforeItIsKnownWhetherTheChatIsSaved() throws {
        let h = Harness()
        h.knowsWhatIsSaved = false
        let archive = try open("assistant.archive", h, state: ["chat": .string("77")])
        h.sources["settings"]?(settings())
        h.sources["records"]?(page([]))
        XCTAssertFalse(has(archive, "empty"))
        h.sources["records"]?(page([row(1, kind: "deleted")]))
        XCTAssertTrue(has(archive, "record-1"), "records never wait")
        let panel = try open("assistant.panel", h, state: ["chat": .string("77"), "isPerson": .bool(true)])
        h.sources["warnings"]?(rows([]))
        XCTAssertFalse(texts(panel).contains { $0.hasPrefix("Assistant.Panel.No") && $0 != "Assistant.Panel.NoReminders" && $0 != "Assistant.Panel.NoUnanswered" })
    }

    func testTheRowWithExcludedChatsIsOnlyThereWhileAllAreSaved() throws {
        let h = Harness()
        let runtime = try open("assistant.settings", h)
        h.sources["settings"]?(settings())
        XCTAssertTrue(texts(runtime).contains("Assistant.Settings.ExceptNobody"))
        h.sources["settings"]?(settings(excluded: 3))
        XCTAssertTrue(texts(runtime).contains("3"))
        try tap(runtime, "except")
        XCTAssertEqual(h.calls, ["change chooseExcluded"])
        h.sources["settings"]?(settings(chosen: 2, excluded: 3))
        XCTAssertFalse(has(runtime, "except"))
        h.sources["settings"]?(settings(on: false, excluded: 3))
        XCTAssertFalse(has(runtime, "except"))
    }

    private func question(_ chats: [(String, Int, Int, Int)]) throws -> (LoomRuntime, () -> [String]) {
        let h = Harness()
        var results = [String]()
        h.libraries.implementAction("ui.done") { args, _ in results.append(args.first?.text ?? "nothing") }
        let rows = chats.map { Value.record(["title": .string($0.0), "records": .int($0.1), "photos": .int($0.2), "important": .int($0.3)]) }
        return (try open("assistant.exclude", h, state: ["chats": .list(rows)]), { results })
    }

    func testTheQuestionBeforeExcludingNamesTheMostImportantChats() throws {
        let (one, _) = try question([("Ann", 120, 14, 3)])
        XCTAssertTrue(texts(one).contains("Assistant.Exclude.TitleOne") && texts(one).contains("Ann"))
        XCTAssertFalse(texts(one).contains { $0.contains("Assistant.Exclude.More") })

        let (five, _) = try question((1 ... 5).map { ("Chat \($0)", $0, 0, 0) })
        XCTAssertEqual(texts(five).filter { $0.hasPrefix("Chat ") }, ["Chat 5", "Chat 4", "Chat 3", "Chat 2", "Chat 1"])
        XCTAssertFalse(texts(five).contains { $0.contains("Assistant.Exclude.More") })

        let (eight, _) = try question([("Few", 2, 0, 0), ("Empty", 0, 0, 0), ("Many", 500, 9, 0), ("Marked", 5, 0, 4), ("Less marked", 90, 1, 1), ("A", 30, 0, 0), ("B", 20, 0, 0), ("C", 1, 0, 0)])
        XCTAssertEqual(texts(eight).filter { ["Few", "Empty", "Many", "Marked", "Less marked", "A", "B", "C"].contains($0) }, ["Marked", "Less marked", "Many", "A", "B"])
        XCTAssertTrue(texts(eight).contains { $0.contains("Assistant.Exclude.TitleMany") })
        XCTAssertTrue(texts(eight).contains { $0.contains("Assistant.Exclude.More") })
    }

    func testOnlyTheRedButtonExcludesAndOnlyTheBoxDeletesAtOnce() throws {
        for id in ["return", "escape"] {
            let (runtime, results) = try question([("Ann", 1, 0, 0)])
            runtime.handle("key", [.string(id)])
            pump(runtime)
            XCTAssertEqual(results(), ["nothing"], id)
        }
        let (back, cancelled) = try question([("Ann", 1, 0, 0)])
        try tap(back, "atOnce")
        try tap(back, "back")
        XCTAssertEqual(cancelled(), ["nothing"])

        let (later, week) = try question([("Ann", 1, 0, 0)])
        XCTAssertTrue(texts(later).contains { $0.contains("Assistant.Exclude.Later") && $0.contains("Assistant.Exclude.StaysOne") })
        try tap(later, "atOnce")
        XCTAssertTrue(texts(later).contains { $0.contains("Assistant.Exclude.AtOnce") })
        XCTAssertTrue(texts(later).contains("Assistant.Exclude.ConfirmAtOnce"))
        try tap(later, "atOnce")
        try tap(later, "exclude")
        XCTAssertEqual(week(), ["later"])

        let (now, atOnce) = try question([("Ann", 1, 0, 0), ("Bob", 1, 0, 0)])
        XCTAssertTrue(texts(now).contains { $0.contains("Assistant.Exclude.StaysMany") })
        try tap(now, "atOnce")
        try tap(now, "exclude")
        XCTAssertEqual(atOnce(), ["atOnce"])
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

    func testRulesInTheSettings() throws {
        let h = Harness()
        let runtime = try open("assistant.settings", h)
        h.sources["settings"]?(settings(on: false))
        XCTAssertFalse(has(runtime, "rule-cardChanged") || has(runtime, "panel"))
        h.sources["settings"]?(settings())
        XCTAssertFalse(texts(runtime).contains { $0.contains("Assistant.Rules.Counts") })
        try tap(runtime, "rule-cardChanged")
        try tap(runtime, "rule-promiseDeleted")
        try tap(runtime, "panel")
        XCTAssertEqual(h.calls.count, 3)
        XCTAssertTrue(h.calls[0].hasPrefix("change rule") && h.calls[0].contains("cardChanged") && h.calls[0].contains("false"), h.calls[0])
        XCTAssertTrue(h.calls[1].contains("promiseDeleted") && h.calls[1].contains("true"), h.calls[1])
        XCTAssertEqual(h.calls[2], "change panel false")
        h.sources["settings"]?(settings(shown: 4))
        XCTAssertTrue(texts(runtime).contains { $0.contains("Assistant.Rules.Counts") })
    }

    private func warning(_ message: Int, helped: Bool = false) -> Value {
        return .record(["message": .int(message), "rule": .string("cardChanged"), "text": .string("another card"), "at": .int(1_000), "helped": .bool(helped)])
    }

    private func rows(_ rows: [Value], quiet: [String] = []) -> Value {
        return .record(["ready": .bool(true), "rows": .list(rows), "quiet": .list(quiet.map(Value.string))])
    }

    func testWarningsInThePanel() throws {
        let h = Harness()
        let runtime = try open("assistant.panel", h, state: ["chat": .string("77"), "isPerson": .bool(true)])
        XCTAssertFalse(texts(runtime).contains("Assistant.Panel.NoWarnings"), "nothing is said before the chat was read")
        h.sources["warnings"]?(rows([warning(5), warning(6, helped: true)], quiet: ["priceChanged"]))
        for id in ["show-5", "helped-5", "false-5", "dismiss-6", "loud-priceChanged", "deal", "close"] { try tap(runtime, id) }
        XCTAssertEqual(h.calls, ["showWarning 77 5", "answer 77 5 cardChanged helped", "answer 77 5 cardChanged falseAlarm", "answer 77 6 cardChanged dismissed", "silence 77 priceChanged false", "confirmDeal 77", "closePanel"])
        XCTAssertFalse(has(runtime, "helped-6"))
        h.sources["warnings"]?(rows([]))
        XCTAssertTrue(texts(runtime).contains("Assistant.Panel.NoWarnings"))
    }

    func testThePanelOfAGroupHasNoWarnings() throws {
        let h = Harness()
        let runtime = try open("assistant.panel", h, state: ["chat": .string("77")])
        XCTAssertFalse(has(runtime, "deal") || texts(runtime).contains("Assistant.Panel.Warnings"))
        XCTAssertTrue(texts(runtime).contains("Assistant.Panel.Unanswered") && texts(runtime).contains("Assistant.Panel.RemindersHere"))
    }

    func testQuestionsAndRemindersInThePanel() throws {
        let h = Harness()
        let runtime = try open("assistant.panel", h, state: ["chat": .string("77")])
        h.sources["unanswered"]?(rows([]))
        h.sources["reminders"]?(rows([]))
        XCTAssertTrue(texts(runtime).contains("Assistant.Panel.NoUnanswered") && texts(runtime).contains("Assistant.Panel.NoReminders"))
        func question(_ chat: String, _ waitsForYou: Bool) -> Value { .record(["chat": .string(chat), "message": .int(3), "title": .string("Ann"), "text": .string("when?"), "at": .int(900), "waitsForYou": .bool(waitsForYou)]) }
        h.sources["unanswered"]?(rows([question("8", true), question("9", false)]))
        func reminder(_ id: Int, note: String, due: Bool) -> Value { .record(["id": .int(id), "chat": .string("8"), "message": .int(4), "title": .string("Ann"), "note": .string(note), "text": .string("message"), "at": .int(2_000), "isDue": .bool(due), "untilAnswer": .bool(false)]) }
        h.sources["reminders"]?(rows([reminder(1, note: "ask", due: true), reminder(2, note: "", due: false)]))
        XCTAssertTrue(texts(runtime).contains("ask") && texts(runtime).contains("message"))
        XCTAssertTrue(has(runtime, "later-1") && !has(runtime, "later-2"))
        for id in ["question-8", "done-1", "later-1", "open-2", "remind-8", "calendar"] { try tap(runtime, id) }
        XCTAssertEqual(h.calls.prefix(4), ["openChat 8 3 900", "finishReminder 1", "postponeReminder 1", "openReminder 2"])
        XCTAssertTrue(h.calls[4].hasPrefix("open assistant.remind") && h.calls[5].hasPrefix("open assistant.calendar"))
    }

    func testRemindersOfThisChatComeFirst() throws {
        let h = Harness()
        let runtime = try open("assistant.panel", h, state: ["chat": .string("77")])
        func reminder(_ id: Int, _ chat: String) -> Value { .record(["id": .int(id), "chat": .string(chat), "message": .int(4), "title": .string("Ann"), "note": .string("n\(id)"), "text": .string(""), "at": .int(2_000), "isDue": .bool(false), "untilAnswer": .bool(true)]) }
        h.sources["reminders"]?(rows([reminder(1, "8"), reminder(2, "77")]))
        let shown = texts(runtime)
        let order = ["Assistant.Panel.RemindersHere", "n2", "Assistant.Panel.Reminders", "n1"].compactMap { shown.firstIndex(of: $0) }
        XCTAssertEqual(order.count, 4)
        XCTAssertEqual(order, order.sorted())
        h.sources["reminders"]?(rows([reminder(2, "77")]))
        XCTAssertFalse(texts(runtime).contains("Assistant.Panel.Reminders"), "nothing is said about other chats without reminders")
    }

    private func month(_ planned: [Value] = [], canAdd: Bool = true) -> Value {
        let days = (0 ..< 35).map { day in Value.record(["date": .int(1_000 + day), "number": .int(day + 1), "label": .string("day"), "isInMonth": .bool(true), "isToday": .bool(day == 3), "kinds": .list(day == 4 ? [.string("reminder"), .string("message")] : [])]) }
        return .record(["ready": .bool(true), "title": .string("January"), "weekdays": .list(["M", "T", "W", "T", "F", "S", "S"].map(Value.string)), "days": .list(days), "selected": .int(1_004), "selectedTitle": .string("Friday"), "canAdd": .bool(canAdd), "addAt": .int(1_500), "rows": .list(planned)])
    }

    private func planned(_ id: Int, _ kind: String, late: Bool = false, refused: Bool = false) -> Value {
        return .record(["id": .int(id), "kind": .string(kind), "chat": .string("8"), "title": .string("Ann"), "text": .string("text \(id)"), "clock": .string("10:00"), "isLate": .bool(late), "untilAnswer": .bool(false), "isRefused": .bool(refused)])
    }

    func testTheCalendar() throws {
        let h = Harness()
        let runtime = try open("assistant.calendar", h)
        XCTAssertEqual(h.requests.last, ["0", "0"])
        h.sources["calendar"]?(month())
        XCTAssertTrue(has(runtime, "nothing") && has(runtime, "day-1034"))
        try tap(runtime, "next")
        XCTAssertEqual(h.requests.last, ["1", "0"])
        h.sources["calendar"]?(month())
        try tap(runtime, "day-1004")
        XCTAssertEqual(h.requests.last, ["1", "1004"])
        h.sources["calendar"]?(month([planned(1, "reminder", late: true), planned(1, "message")]))
        for id in ["done-1", "open-1", "change-1", "add"] { try tap(runtime, id) }
        XCTAssertEqual(h.calls.prefix(3), ["finishReminder 1", "openReminder 1", "openScheduled 8"])
        XCTAssertTrue(h.calls[3].hasPrefix("open assistant.plan"))
        h.sources["calendar"]?(month([planned(1, "message", refused: true)]))
        XCTAssertTrue(texts(runtime).contains { $0.contains("Assistant.Calendar.Refused") })
        XCTAssertFalse(texts(runtime).contains { $0.contains("Assistant.Calendar.WillBeSent") })
        h.sources["calendar"]?(month(canAdd: false))
        XCTAssertFalse(has(runtime, "add"), "nothing can be planned for a day that has passed")
    }

    func testNothingIsScheduledWithoutTheButton() throws {
        let h = Harness()
        var closed = 0
        h.libraries.implementAction("ui.done") { _, _ in closed += 1 }
        for name in ["ui.shake", "ui.info"] { h.libraries.implementAction(name) { args, _ in h.calls.append(name) } }
        let runtime = try open("assistant.plan", h, state: ["at": .int(5_000)])
        try tap(runtime, "save")
        XCTAssertEqual(h.calls, ["ui.shake"], "a person is needed")
        try tap(runtime, "person")
        runtime.handle("personPicked", [.string("8"), .string("Ann"), .bool(true)])
        pump(runtime)
        XCTAssertTrue(has(runtime, "untilAnswer"))
        try tap(runtime, "save")
        XCTAssertEqual(h.calls.last, "ui.shake", "a text is needed")
        runtime.set("text", .string(" call "))
        try tap(runtime, "untilAnswer")
        try tap(runtime, "save")
        XCTAssertEqual(h.calls.last, "remind 8 0 call 5000 true")
        XCTAssertEqual(closed, 1)
        runtime.set("kind", .int(1))
        pump(runtime)
        XCTAssertFalse(has(runtime, "untilAnswer"))
        XCTAssertFalse(h.calls.contains { $0.hasPrefix("schedule") })
        try tap(runtime, "save")
        try tap(runtime, "save")
        XCTAssertEqual(h.calls.filter { $0.hasPrefix("schedule") }, ["schedule scheduled 8 call 5000"], "a second click does not send twice")
        runtime.handle("scheduled", [.string("notAllowed")])
        pump(runtime)
        XCTAssertEqual(h.calls.last, "ui.info")
        XCTAssertEqual(closed, 1)
        try tap(runtime, "save")
        runtime.handle("scheduled", [.string("done")])
        pump(runtime)
        XCTAssertEqual(closed, 2)
    }

    func testAReminderIsSavedWithItsNote() throws {
        let h = Harness()
        var closed = 0
        h.libraries.implementAction("ui.done") { _, _ in closed += 1 }
        h.libraries.implementAction("ui.pickDate") { args, call in call.send(args[0].text, [.int(7_000)]) }
        let runtime = try open("assistant.remind", h, state: ["chat": .string("77"), "message": .int(5), "isPerson": .bool(true)])
        h.sources["reminderTimes"]?(.list([.record(["day": .string("message"), "clock": .string("31 December, 15:00"), "at": .int(3_600)]), .record(["day": .string("tomorrow"), "clock": .string("10:00"), "at": .int(9_000)])]))
        XCTAssertTrue(texts(runtime).contains { $0.contains("Assistant.Reminder.FromMessage") })
        runtime.set("note", .string("ask"))
        try tap(runtime, "time-tomorrow")
        try tap(runtime, "untilAnswer")
        try tap(runtime, "time-message")
        try tap(runtime, "pick")
        pump(runtime)
        XCTAssertEqual(h.calls, ["remind 77 5 ask 9000 false", "remind 77 5 ask 3600 true", "remind 77 5 ask 7000 true"])
        XCTAssertEqual(closed, 3)
        XCTAssertFalse(has(try open("assistant.remind", h, state: ["chat": .string("77"), "message": .int(5)]), "untilAnswer"), "nobody answers for a group")
    }

    func testOnlyAClickSendsAnyway() throws {
        let h = Harness()
        var answers = [String]()
        h.libraries.implementAction("ui.done") { args, _ in answers.append(args.first?.text ?? "back") }
        let runtime = try open("assistant.sending", h, state: ["title": .string("Check"), "text": .string("card")])
        runtime.handle("key", [.string("return")])
        runtime.handle("key", [.string("escape")])
        try tap(runtime, "back")
        pump(runtime)
        XCTAssertEqual(answers, ["back", "back", "back"])
        try tap(runtime, "send")
        XCTAssertEqual(answers.last, "send")
    }
}
