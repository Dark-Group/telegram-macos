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
            "hasTemplate": .bool(false), "running": .bool(false), "hint": .string("find"), "action": .null, "pose": .null,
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
}
