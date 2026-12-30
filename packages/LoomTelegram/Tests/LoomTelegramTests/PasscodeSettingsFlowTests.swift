import XCTest
@testable import LoomCompiler
@testable import LoomCore
import LoomTelegram

final class PasscodeSettingsFlowTests: XCTestCase {
    private func source() throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent("PasscodeUI/Sources/PasscodeUI/Loom/settings.passcode_settings.loom"), encoding: .utf8)
    }

    private func elements(_ runtime: LoomRuntime, _ match: (Element) -> Bool) -> [Element] {
        _ = runtime.flush()
        var out: [Element] = []
        func visit(_ e: Element) { if match(e) { out.append(e) }; e.children.forEach(visit) }
        visit(runtime.root)
        return out
    }

    private func ids(_ runtime: LoomRuntime) -> [String] {
        elements(runtime, { !$0.style.id.isEmpty }).map { $0.style.id }
    }

    private func tap(_ runtime: LoomRuntime, _ id: String) throws {
        let row = try XCTUnwrap(elements(runtime, { $0.style.id == id }).first, id)
        runtime.perform(action: try XCTUnwrap(row.style.onTap), on: row)
    }

    private static func face(supported: Bool = true, models: Bool = true, on: Bool = false, turn: Bool = false, away: Int = 2, presence: Bool = true) -> Value {
        .record([
            "supported": .bool(supported), "models": .bool(models), "on": .bool(on), "turn": .bool(turn), "away": .int(away), "presence": .bool(presence),
            "interval": .int(60), "lockAfter": .int(900), "keepDays": .int(7),
            "intervals": .list([30, 60, 120, 300].map(Value.int)), "lockTimes": .list([300, 900, 3600].map(Value.int)), "keepChoices": .list([1, 3, 7, 14, 30].map(Value.int)),
        ])
    }

    private static func state(has: Bool, timeout: Int? = nil, biometric: Bool = true, touchId: Bool = false, macPassword: Bool = false, faceTest: Bool = false, face: Value = PasscodeSettingsFlowTests.face(supported: false), wallet: Bool = false, protection: Bool = false) -> Value {
        .record([
            "ready": .bool(true),
            "hasPasscode": .bool(has),
            "timeout": timeout.map(Value.int) ?? .null,
            "biometric": .bool(biometric),
            "useTouchId": .bool(touchId),
            "macPassword": .bool(macPassword),
            "faceTest": .bool(faceTest),
            "face": face,
            "walletAvailable": .bool(wallet),
            "walletProtection": .record(["enabled": .bool(protection), "biometricsEnabled": .bool(false)]),
            "walletBiometricsAvailable": .bool(true),
        ])
    }

    private final class Harness {
        var calls: [String] = []
        var push: ((Value) -> Void)?
        var pushChecks: ((Value) -> Void)?
        var menu: ((Value) -> Void)?
        var menuTitles: [String] = []
        let libraries = LoomTelegramLibraries.registry()

        init() {
            libraries.implementSource("passcodeSettings.state") { [unowned self] _, _, update in
                self.push = update
                return { self.push = nil }
            }
            libraries.implementSource("faceHistory.state") { [unowned self] _, _, update in
                self.pushChecks = update
                return { self.pushChecks = nil }
            }
            for name in ["open", "setTimeout", "turnOffTouchId", "openFaceTest", "openFaceHistory", "changeFace"] {
                libraries.implementAction("passcodeSettings." + name) { [unowned self] args, _ in
                    self.calls.append(([name] + args.map { $0.text }).joined(separator: " "))
                }
            }
            libraries.implementAction("ui.menu") { [unowned self] args, call in
                self.menuTitles = (args[1].asList ?? []).map { item -> String in
                    if case let .record(r) = item { return r["title"]?.text ?? "" }
                    return ""
                }
                self.menu = { value in call.send(args[0].text, [value]) }
            }
        }
    }

    private func runtime(_ h: Harness) throws -> LoomRuntime {
        let doc = try Document(data: LoomCompiler.compile(try source(), prelude: LoomPrelude.telegram, libraries: h.libraries, trust: .app).encoded())
        let runtime = LoomRuntime(document: doc, initialState: [:], libraries: h.libraries, trust: .app)
        runtime.activateSources()
        _ = runtime.flush()
        return runtime
    }

    private func pump(_ runtime: LoomRuntime) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        _ = runtime.flush()
    }

    func testCompilesOnlyForApps() throws {
        XCTAssertThrowsError(try LoomCompiler.compile(try source(), prelude: LoomPrelude.telegram, libraries: LoomTelegramLibraries.registry(), trust: .user))
    }

    func testNoPasscodeOffersTurnOn() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(has: false))
        XCTAssertEqual(ids(runtime), ["turnOn"])
        try tap(runtime, "turnOn")
        pump(runtime)
        XCTAssertEqual(h.calls, ["open install"])
    }

    func testPasscodeRowsAndAutoLockMenu() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(has: true, timeout: 3600))
        XCTAssertEqual(ids(runtime), ["turnOff", "change", "autoLock", "touchId"])
        XCTAssertTrue(elements(runtime, { $0.kind == .text }).map { $0.style.text }.contains("Passcode.AutoLock.IfAway"))
        try tap(runtime, "turnOff")
        try tap(runtime, "change")
        try tap(runtime, "touchId")
        try tap(runtime, "autoLock")
        pump(runtime)
        XCTAssertEqual(h.calls, ["open disable", "open change", "open touchId"])
        XCTAssertEqual(h.menuTitles.count, 5)
        try XCTUnwrap(h.menu)(.int(300))
        pump(runtime)
        XCTAssertEqual(h.calls.last, "setTimeout 300")
        h.push?(Self.state(has: true, biometric: false))
        XCTAssertEqual(ids(runtime), ["turnOff", "change", "autoLock"])
        XCTAssertTrue(elements(runtime, { $0.kind == .text }).map { $0.style.text }.contains("Passcode.AutoLock.Disabled"))
    }

    func testTheMacPasswordIsASeparateChoiceThatNeedsThePasscode() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(has: true, touchId: true))
        XCTAssertEqual(ids(runtime), ["turnOff", "change", "autoLock", "touchId", "macPassword"])
        XCTAssertTrue(elements(runtime, { $0.kind == .text }).map { $0.style.text }.contains("Passcode.AllowMacPassword.Off"))
        try tap(runtime, "macPassword")
        try tap(runtime, "touchId")
        pump(runtime)
        XCTAssertEqual(h.calls, ["open macPassword", "turnOffTouchId"])
        h.calls = []
        h.push?(Self.state(has: true, touchId: true, macPassword: true))
        XCTAssertTrue(elements(runtime, { $0.kind == .text }).map { $0.style.text }.contains("Passcode.AllowMacPassword.On"))
        try tap(runtime, "macPassword")
        pump(runtime)
        XCTAssertEqual(h.calls, ["open touchId"])
    }

    func testTheFaceCheckHasItsOwnSwitchNextToTouchId() throws {
        let h = Harness()
        var infos = [String]()
        h.libraries.implementAction("ui.info") { args, _ in infos.append(args[0].text) }
        let runtime = try runtime(h)
        h.push?(Self.state(has: true, face: Self.face(supported: false)))
        XCTAssertFalse(ids(runtime).contains("face"))
        h.push?(Self.state(has: false, face: Self.face()))
        XCTAssertEqual(ids(runtime), ["turnOn"])
        for touchId in [false, true] {
            h.push?(Self.state(has: true, touchId: touchId, face: Self.face()))
            XCTAssertTrue(ids(runtime).contains("face"))
            try tap(runtime, "face")
            pump(runtime)
        }
        XCTAssertEqual(h.calls, ["open face", "open face"])
        h.push?(Self.state(has: true, touchId: true, macPassword: true, face: Self.face()))
        try tap(runtime, "face")
        pump(runtime)
        h.push?(Self.state(has: true, face: Self.face(models: false)))
        try tap(runtime, "face")
        pump(runtime)
        XCTAssertEqual(h.calls.count, 2)
        XCTAssertEqual(infos, ["Passcode.Face.MacPassword", "Passcode.Face.Failure.noModels"])
    }

    func testAnotherLookIsSuggestedOnlyWhenTheUserIsHardlyKnownForSeveralChecks() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(has: true, touchId: true, face: Self.face(on: true)))
        func shows(_ checks: [(String, Double)]) -> Bool {
            h.pushChecks?(.record(["checks": .list(checks.map { .record(["outcome": .string($0.0), "likeness": .double($0.1)]) })]))
            return ids(runtime).contains("lowLikeness")
        }
        let good = ("user", 0.75)
        let low = ("user", 0.55)
        XCTAssertFalse(shows([]))
        XCTAssertFalse(shows([low, low, low, low]))
        XCTAssertTrue(shows([low, low, good, low, ("unclear", 0.45), low]))
        XCTAssertFalse(shows([("stranger", 0.1), ("stranger", 0.2), ("unclear", 0.1), ("fake", 0.5), ("nobody", 0), low, low]))
        XCTAssertFalse(shows(Array(repeating: good, count: 10) + Array(repeating: low, count: 10)))
    }

    func testTheRowsOfTheFaceCheck() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(has: true, touchId: true, face: Self.face(on: true)))
        XCTAssertEqual(ids(runtime), ["turnOff", "change", "autoLock", "touchId", "face", "turn", "away", "presence", "interval", "lockAfter", "myFace", "history", "keepDays"])
        XCTAssertTrue(elements(runtime, { $0.kind == .text }).map { $0.style.text }.contains("Passcode.Face.On\n\nPasscode.Face.Turn.Info"))
        for id in ["face", "turn", "presence", "myFace", "history", "touchId"] {
            try tap(runtime, id)
            pump(runtime)
        }
        XCTAssertEqual(h.calls, ["changeFace off", "changeFace turn 1", "changeFace presence 0", "open face", "openFaceHistory", "turnOffTouchId"])
        for (id, count, value) in [("away", 3, 1), ("interval", 4, 120), ("lockAfter", 3, 300), ("keepDays", 5, 14)] {
            try tap(runtime, id)
            pump(runtime)
            XCTAssertEqual(h.menuTitles.count, count)
            try XCTUnwrap(h.menu)(.int(value))
            pump(runtime)
            XCTAssertEqual(h.calls.last, "changeFace \(id) \(value)")
        }
        h.push?(Self.state(has: true, touchId: true, face: Self.face(on: true, turn: true)))
        try tap(runtime, "turn")
        pump(runtime)
        XCTAssertEqual(h.calls.last, "changeFace turn 0")
        for (away, name) in [(2, "look"), (1, "blur"), (0, "off")] {
            h.push?(Self.state(has: true, face: Self.face(on: true, away: away, presence: false)))
            let texts = elements(runtime, { $0.kind == .text }).map { $0.style.text }
            XCTAssertTrue(texts.contains("Passcode.Face.Away." + name))
            XCTAssertTrue(texts.contains("Passcode.Face.Away.Info." + name + "\n\nPasscode.Face.WhileOpen.Info"))
            XCTAssertEqual(ids(runtime).contains("interval"), away == 2)
        }
        h.push?(Self.state(has: true, face: Self.face(on: true, away: 1, presence: false)))
        XCTAssertFalse(ids(runtime).contains("interval"))
        XCTAssertTrue(elements(runtime, { $0.kind == .text }).map { $0.style.text }.contains("Passcode.Face.On.NoTouchId\n\nPasscode.Face.Turn.Info"))
        h.push?(Self.state(has: true, faceTest: true, face: Self.face()))
        try tap(runtime, "faceTest")
        pump(runtime)
        XCTAssertEqual(h.calls.last, "openFaceTest")
    }

    func testWalletSection() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(has: true, wallet: true, protection: true))
        XCTAssertEqual(ids(runtime), ["turnOff", "change", "autoLock", "touchId", "walletProtection", "walletBiometrics"])
        try tap(runtime, "walletProtection")
        try tap(runtime, "walletBiometrics")
        pump(runtime)
        XCTAssertEqual(h.calls, ["open walletProtection false", "open walletBiometrics true"])
    }

    func testWalletProtectionTapReadsTheCurrentSettingBeforeRedraw() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(has: true, wallet: true, protection: true))
        let row = try XCTUnwrap(elements(runtime, { $0.style.id == "walletProtection" }).first)
        let action = try XCTUnwrap(row.style.onTap)

        runtime.set("data", Self.state(has: true, wallet: true))
        runtime.perform(action: action, on: row)
        XCTAssertEqual(h.calls, ["open walletProtection true"])

        runtime.set("data", .record(["ready": .bool(true), "hasPasscode": .bool(true), "walletAvailable": .bool(true)]))
        runtime.perform(action: action, on: row)
        XCTAssertEqual(h.calls, ["open walletProtection true"])
    }
}
