import AppKit
import FaceCheck
import Foundation
import InputDataUI
import LoomCore
import LoomTelegram
import LoomUI
import TelegramContext

enum FaceCheckAccess {
    static let isTestEnabled = ProcessInfo.processInfo.environment["MESSENGER_FACE_TEST"] == "1"

    static var isSupported: Bool {
        guard #available(macOS 14.0, *) else { return false }
        return true
    }

    @available(macOS 14.0, *)
    static func vault(_ rootPath: String) -> FaceTemplateVault {
        return FaceTemplateVault(url: URL(fileURLWithPath: rootPath).appendingPathComponent("face-template"))
    }

    static var modelFolder: URL {
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("org.darkgroup.messenger/FaceModels")
    }
}

@available(macOS 14.0, *)
final class FaceCheckScreen {
    private static let pause = 1.5

    let libraries = LoomLibraries([LoomTelegramLibraries.faceCheck])
    private let checker: FaceChecker
    private let log: URL
    private var state = FaceChecker.State()
    private var results = [Value]()
    private var remaining = 0
    private var label = ""
    private var task = FaceChecker.Task.check(.full)
    private var update: ((Value) -> Void)?

    init(rootPath: String) {
        checker = FaceChecker(folder: FaceCheckAccess.modelFolder, vault: FaceCheckAccess.vault(rootPath))
        log = URL(fileURLWithPath: rootPath).appendingPathComponent("face-check-log.jsonl")
        checker.onChange = { [weak self] state in
            self?.state = state
            if state.failure != nil { self?.remaining = 0 }
            self?.publish()
        }
        checker.onReport = { [weak self] in self?.finished($0) }
        libraries.implementSource("faceCheck.state") { [weak self] _, _, update in
            self?.update = update
            self?.publish()
            return {
                self?.update = nil
                self?.stop()
            }
        }
        libraries.implementAction("faceCheck.start") { [weak self] args, _ in
            self?.start(args.first?.text ?? "", count: args.count > 1 ? args[1].asInt ?? 1 : 1, label: args.count > 2 ? args[2].text : "")
        }
        libraries.implementAction("faceCheck.stop") { [weak self] _, _ in
            self?.stop()
        }
        libraries.implementAction("faceCheck.remove") { [weak self] _, _ in
            try? self?.checker.vault.remove()
            self?.publish()
        }
    }

    func media(_ element: Element, _ changed: @escaping (Value) -> Void) -> LoomNativeControl? {
        guard element.style.image == "faceCheck:preview" else { return nil }
        return FaceCheckPreview(checker.preview)
    }

    private func start(_ kind: String, count: Int, label: String) {
        guard !state.isRunning, remaining == 0 else { return }
        switch kind {
        case "full": task = .check(.full)
        case "quick": task = .check(.quick)
        case "enroll": task = .enroll(more: false)
        case "enrollMore": task = .enroll(more: true)
        default: return
        }
        self.label = label
        results = []
        remaining = max(1, count)
        FaceChecker.requestCamera { [weak self] _ in self?.next() }
    }

    private func next() {
        guard remaining > 0 else { return }
        checker.start(task)
    }

    private func stop() {
        remaining = 0
        checker.stop()
    }

    private func finished(_ report: FaceChecker.Report) {
        save(report)
        results.append(.record([
            "verdict": .string(report.verdict),
            "seconds": .double(report.seconds),
            "likeness": .double(report.likeness),
            "live": .double(report.live),
        ]))
        remaining = max(0, remaining - 1)
        publish()
        guard remaining > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause) { [weak self] in self?.next() }
    }

    private struct Line: Encodable {
        let label: String
        let report: FaceChecker.Report
    }

    private func save(_ report: FaceChecker.Report) {
        guard FaceCheckAccess.isTestEnabled, let data = try? JSONEncoder().encode(Line(label: label, report: report)) else { return }
        if !FileManager.default.fileExists(atPath: log.path) {
            FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = try? FileHandle(forWritingTo: log) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data + Data([10]))
    }

    private func publish() {
        update?(.record([
            "hasTemplate": .bool(checker.vault.exists),
            "running": .bool(state.isRunning),
            "hint": .string(state.hint.rawValue),
            "action": state.action.map { .string($0.rawValue) } ?? .null,
            "pose": state.pose.map { .string($0.rawValue) } ?? .null,
            "progress": .double(state.progress),
            "likeness": .double(state.likeness),
            "live": .double(state.live),
            "verdict": state.verdict.map { .string($0.rawValue) } ?? .null,
            "saved": .bool(state.isSaved),
            "failure": state.failure.map { .string($0.rawValue) } ?? .null,
            "seconds": .double(state.seconds),
            "remaining": .int(remaining),
            "results": .list(results),
        ]))
    }
}

@available(macOS 14.0, *)
private final class FaceCheckPreview: LoomNativeControl {
    let view = NSView()

    init(_ preview: CALayer) {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.layer?.cornerRadius = 20
        view.layer?.masksToBounds = true
        preview.frame = view.bounds
        preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(preview)
    }

    func update(_ element: Element, theme: LoomTheme, animated: Bool) {
    }
}
