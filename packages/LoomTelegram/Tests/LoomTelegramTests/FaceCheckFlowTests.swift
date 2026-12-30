import XCTest
@testable import LoomCompiler
@testable import LoomCore
import LoomTelegram

final class FaceCheckFlowTests: XCTestCase {
    private final class Harness {
        let libraries = LoomTelegramLibraries.registry()
        var calls = [String]()
        var push: ((Value) -> Void)?
        var confirm: (() -> Void)?
        var pick: ((Value) -> Void)?

        init() {
            libraries.implementSource("faceCheck.state") { [unowned self] _, _, update in
                self.push = update
                return { self.push = nil }
            }
            for name in ["start", "stop", "remove"] {
                libraries.implementAction("faceCheck." + name) { [unowned self] args, _ in
                    self.calls.append(([name] + args.map { $0.text }).joined(separator: " "))
                }
            }
            libraries.implementAction("ui.menu") { [unowned self] args, call in
                self.pick = { call.send(args[0].text, [$0]) }
            }
            libraries.implementAction("ui.confirm") { [unowned self] args, call in
                self.confirm = { call.send(args[0].text, []) }
            }
        }
    }

    private func runtime(_ screen: String, _ harness: Harness) throws -> LoomRuntime {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appendingPathComponent("PasscodeUI/Sources/PasscodeUI/Loom/\(screen).loom"), encoding: .utf8)
        let document = try Document(data: LoomCompiler.compile(source, prelude: LoomPrelude.telegram, libraries: harness.libraries, trust: .app).encoded())
        let runtime = LoomRuntime(document: document, initialState: [:], libraries: harness.libraries, trust: .app)
        runtime.activateSources()
        _ = runtime.flush()
        return runtime
    }

    private func elements(_ runtime: LoomRuntime) -> [Element] {
        _ = runtime.flush()
        var result = [Element]()
        func visit(_ element: Element) {
            result.append(element)
            element.children.forEach(visit)
        }
        visit(runtime.root)
        return result
    }

    private func text(_ runtime: LoomRuntime, _ id: String) -> String? {
        return elements(runtime).first { $0.style.id == id }?.style.text
    }

    private func tap(_ runtime: LoomRuntime, _ id: String) throws {
        let element = try XCTUnwrap(elements(runtime).first { $0.style.id == id }, id)
        runtime.perform(action: try XCTUnwrap(element.style.onTap), on: element)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        _ = runtime.flush()
    }

    private func state(_ changes: [String: Value] = [:]) -> Value {
        return .record([
            "hasTemplate": .bool(false), "running": .bool(false), "hint": .string("find"), "action": .null, "pose": .null, "right": .bool(false),
            "progress": .double(0), "likeness": .double(0), "live": .double(0), "verdict": .null, "saved": .bool(false),
            "failure": .null, "seconds": .double(0), "remaining": .int(0), "results": .list([]),
        ].merging(changes) { $1 })
    }

    func testSetUpLearnsAddsAndDeletesAFace() throws {
        let harness = Harness()
        let runtime = try runtime("settings.face", harness)
        harness.push?(state())
        XCTAssertNil(elements(runtime).first { $0.style.id == "delete" })
        try tap(runtime, "start")
        harness.push?(state(["running": .bool(true), "hint": .string("hold"), "pose": .string("up"), "progress": .double(0.6)]))
        XCTAssertEqual(text(runtime, "status"), "Passcode.Face.Pose.up")
        harness.push?(state(["running": .bool(true), "hint": .string("onlyOne"), "pose": .string("up")]))
        XCTAssertEqual(text(runtime, "status"), "Passcode.Face.Hint.onlyOne")
        try tap(runtime, "stop")
        harness.push?(state(["hasTemplate": .bool(true)]))
        try tap(runtime, "more")
        try tap(runtime, "delete")
        XCTAssertEqual(harness.calls, ["start enroll", "stop", "start enrollMore"])
        try XCTUnwrap(harness.confirm)()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(harness.calls.last, "remove")
        harness.push?(state(["failure": .string("noModels")]))
        XCTAssertEqual(text(runtime, "status"), "Passcode.Face.Failure.noModels")
    }

    func testTheTestScreenStartsSeriesAndShowsTheAction() throws {
        let harness = Harness()
        let runtime = try runtime("settings.face_test", harness)
        harness.push?(state())
        try tap(runtime, "full")
        try tap(runtime, "quick")
        XCTAssertEqual(harness.calls, ["start full 10 me-evening", "start quick 10 me-evening"])
        harness.push?(state(["running": .bool(true), "action": .string("left"), "remaining": .int(3)]))
        XCTAssertEqual(text(runtime, "arrow"), "←")
        XCTAssertEqual(text(runtime, "prompt"), "Passcode.Face.Action.left")
        XCTAssertNil(elements(runtime).first { $0.style.id == "full" })
        try tap(runtime, "stop")
        XCTAssertEqual(harness.calls.last, "stop")
        let result = Value.record(["verdict": .string("accepted"), "seconds": .double(3.2), "likeness": .double(0.7), "live": .double(0.9)])
        harness.push?(state(["verdict": .string("accepted"), "results": .list([result])]))
        XCTAssertEqual(text(runtime, "prompt"), "accepted")
        XCTAssertEqual(text(runtime, "summary"), "accepted 1 of 1, left 0")
    }

    private func screen(_ id: String, _ source: String, _ actions: [String]) throws -> (Harness, LoomRuntime) {
        let harness = Harness()
        harness.libraries.implementSource(source) { [unowned harness] _, _, update in
            harness.push = update
            return {}
        }
        for name in actions {
            harness.libraries.implementAction(name) { [unowned harness] args, _ in
                harness.calls.append(([name] + args.map { $0.text }).joined(separator: " "))
            }
        }
        return (harness, try runtime(id, harness))
    }

    func testTheShieldOffersOtherWaysOnlyAfterTheFaceFailed() throws {
        let (harness, runtime) = try screen("passcode.shield", "privacyShield.state", ["privacyShield.tryAgain", "privacyShield.touchId", "privacyShield.passcode"])
        func show(_ step: String, hint: String? = nil, light: Bool = false, miss: String? = nil, touchId: Bool = true) {
            harness.push?(.record(["step": .string(step), "hint": hint.map(Value.string) ?? .null, "light": .bool(light), "miss": miss.map(Value.string) ?? .null, "touchId": .bool(touchId)]))
        }
        func has(_ id: String) -> Bool {
            return elements(runtime).contains { $0.style.id == id }
        }
        show("waiting")
        XCTAssertEqual(text(runtime, "message"), "Passcode.Shield.Waiting")
        XCTAssertFalse(has("tryAgain") || has("touchId") || has("passcode") || has("light"))
        show("checking", hint: "closer", light: true)
        XCTAssertEqual(text(runtime, "message"), "Passcode.Face.Hint.closer")
        XCTAssertTrue(has("light"))
        show("offering", miss: "stranger")
        XCTAssertEqual(text(runtime, "message"), "Passcode.Face.Miss.stranger")
        for id in ["tryAgain", "touchId", "passcode"] { try tap(runtime, id) }
        XCTAssertEqual(harness.calls, ["privacyShield.tryAgain", "privacyShield.touchId", "privacyShield.passcode"])
        show("offering", miss: "blind", touchId: false)
        XCTAssertFalse(has("touchId"))
    }

    func testTheHistoryShowsPicturesAndCanBeFiltered() throws {
        let (harness, runtime) = try screen("settings.face_history", "faceHistory.state", ["passcodeSettings.changeFace"])
        func event(_ id: String, _ outcome: String, picture: Bool = true) -> Value {
            return .record(["id": .string(id), "date": .double(1_700_000_000), "place": .string("lock"), "outcome": .string(outcome), "suspicious": .bool(outcome == "stranger" || outcome == "fake"), "picture": .bool(picture)])
        }
        func pictures() -> [String] {
            return elements(runtime).map { $0.style.image }.filter { $0.hasPrefix("faceHistory:") }
        }
        harness.push?(.record(["ready": .bool(true), "count": .int(0), "events": .list([])]))
        XCTAssertEqual(text(runtime, "empty"), "Passcode.Face.History.Empty")
        harness.push?(.record(["ready": .bool(true), "count": .int(3), "events": .list([event("c", "user"), event("b", "stranger"), event("a", "withoutFace", picture: false)])]))
        XCTAssertEqual(pictures(), ["faceHistory:c", "faceHistory:b"])
        try tap(runtime, "event-b")
        XCTAssertEqual(pictures(), ["faceHistory:c", "faceHistory:b", "faceHistory:b"])
        try tap(runtime, "filter")
        try XCTUnwrap(harness.pick)(.string("suspicious"))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertFalse(elements(runtime).contains { $0.style.id == "event-c" })
        XCTAssertTrue(elements(runtime).contains { $0.style.id == "event-b" })
        try tap(runtime, "clear")
        XCTAssertEqual(harness.calls, [])
        try XCTUnwrap(harness.confirm)()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(harness.calls, ["passcodeSettings.changeFace clearHistory"])
    }

    func testTheHistoryCountsEveryResult() throws {
        let (harness, runtime) = try screen("settings.face_history", "faceHistory.state", ["passcodeSettings.changeFace"])
        func check(_ date: Double, _ place: String, _ outcome: String, _ likeness: Double = 0.7, live: Double = 0.2, reason: String? = nil, seconds: Double? = nil) -> Value {
            return .record(["date": .double(date), "place": .string(place), "outcome": .string(outcome), "likeness": .double(likeness), "live": .double(live), "reason": reason.map(Value.string) ?? .null, "seconds": seconds.map(Value.double) ?? .null])
        }
        func show(_ checks: [Value]) {
            harness.push?(.record(["ready": .bool(true), "count": .int(checks.count), "events": .list([]), "checks": .list(checks)]))
        }
        func value(_ id: String) -> String? {
            guard let row = elements(runtime).first(where: { $0.style.id == id }) else { return nil }
            var texts = [String]()
            func visit(_ element: Element) {
                if !element.style.text.isEmpty { texts.append(element.style.text) }
                element.children.forEach(visit)
            }
            visit(row)
            return texts.last
        }
        let old = [
            check(10, "lock", "user", 0.8), check(9, "launch", "user", 0.55), check(8, "lock", "unclear", 0.7), check(7, "lock", "unclear", 0.4), check(6, "lock", "unclear", 0),
            check(5, "lock", "nobody", 0), check(4, "blur", "fake"), check(4, "blur", "fake", live: 0.9), check(4, "blur", "unclear", 0.7), check(3, "blur", "stranger", 0.1), check(2, "presence", "dark", 0),
        ]
        show(old)
        XCTAssertEqual(["user", "movement", "unsure", "short", "nobody"].map { value("count-lock-" + $0) }, ["2", "1", "1", "1", "1"])
        XCTAssertNil(value("count-lock-fake"))
        XCTAssertEqual(["fake", "screen", "short", "stranger"].map { value("count-blur-" + $0) }, ["1", "1", "1", "1"])
        XCTAssertEqual(value("count-presence-dark"), "1")
        try tap(runtime, "counts")
        try XCTUnwrap(harness.pick)(.string("now"))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNil(value("count-lock-user"))
        show([check(13, "lock", "unclear", 0.7, reason: "nobody", seconds: 10), check(12, "lock", "unclear", 0.4, reason: "stranger"), check(11, "lock", "user", 0.8, reason: "accepted", seconds: 1.2)] + old)
        XCTAssertEqual(["user", "short", "unsure"].map { value("count-lock-" + $0) }, ["1", "1", "1"])
        XCTAssertNil(value("count-lock-movement"))
        try XCTUnwrap(harness.pick)(.string("all"))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        show([
            check(420, "presence", "user"), check(400, "presence", "stranger", 0.1), check(331, "blur", "user"), check(300, "presence", "nobody", 0),
            check(230, "blur", "user"), check(215, "blur", "unclear"), check(201, "presence", "dark", 0), check(200, "presence", "nobody", 0), check(100, "blur", "user"),
        ])
        XCTAssertEqual(value("count-presence-mistake"), "2")
        show([check(25, "blur", "user"), check(21, "presence", "user"), check(20, "presence", "stranger", 0.1), check(1, "presence", "stranger", 0.1)])
        XCTAssertEqual(value("count-presence-mistake"), "1")
        show([check(400, "presence", "stranger", 0.1), check(100, "blur", "user")])
        XCTAssertNil(value("count-presence-mistake"))
        let places = ["lock", "launch", "blur"]
        let outcomes = ["user", "unclear", "fake", "nobody", "stranger"]
        show((0 ..< 2000).map { check(3000 - Double($0), places[$0 % 3], outcomes[$0 % 5], 0.7, seconds: 1) })
        XCTAssertEqual(value("count-blur-user"), "133")
        XCTAssertEqual(value("count-lock-user"), "267")
    }
}
