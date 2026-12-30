import AppKit
import AVFoundation
import FaceCheck

struct FacePrompt: Equatable {
    var hint = FaceHint.find.rawValue
    var action: String?
    var needsLight = false
    var miss: String?
}

enum FaceCheckAccess {
    static let isTestEnabled = ProcessInfo.processInfo.environment["MESSENGER_FACE_TEST"] == "1"

    static var isSupported: Bool {
        guard #available(macOS 14.0, *) else { return false }
        return true
    }

    static var hasModels: Bool {
        guard #available(macOS 14.0, *) else { return false }
        return FaceModels.areInstalled(in: modelFolder)
    }

    @available(macOS 14.0, *)
    static func vault(_ rootPath: String) -> FaceTemplateVault {
        return FaceTemplateVault(url: URL(fileURLWithPath: rootPath).appendingPathComponent("face-template"))
    }

    @available(macOS 14.0, *)
    static func journal(_ rootPath: String) -> FaceJournal {
        return FaceJournal(folder: URL(fileURLWithPath: rootPath).appendingPathComponent("face-journal"))
    }

    static var modelFolder: URL {
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("org.darkgroup.messenger/FaceModels")
    }

    private static var camera: AVCaptureDevice?

    static var isLidClosed: Bool {
        guard #available(macOS 14.0, *) else { return false }
        camera = camera ?? FaceCamera.builtIn()
        if let camera { return camera.isSuspended }
        return !NSScreen.screens.contains { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return number.map { CGDisplayIsBuiltin($0) != 0 } ?? false
        }
    }
}

@available(macOS 14.0, *)
final class FaceWatch {
    private static let cameraCalmsDown = 2.0

    private let checker: FaceChecker
    private let journal: FaceJournal
    private let light = FaceLight()
    private var onPrompt: ((FacePrompt) -> Void)?
    private var onSighting: ((FaceSighting) -> Void)?
    private var place = FaceEvent.Place.lock
    private var keepDays = 7
    private(set) var run = 0
    private var quietLook: (FaceEvent, Data?)?
    private var isHeld = false
    private var askedAt = 0.0
    private var mayLight = true
    private var isUsingCamera = false
    private static var usedCameraAt = -Double.infinity

    init(rootPath: String) {
        checker = FaceChecker(folder: FaceCheckAccess.modelFolder, vault: FaceCheckAccess.vault(rootPath))
        journal = FaceCheckAccess.journal(rootPath)
        checker.onChange = { [weak self] in self?.changed($0) }
        checker.onReport = { [weak self] in self?.finished($0, $1) }
    }

    func look(_ kind: FaceCheckKind, at place: FaceEvent.Place, _ face: FaceGuard, isHeld: Bool = false, mayLight: Bool = true, prompt: @escaping (FacePrompt) -> Void = { _ in }, completion: @escaping (FaceSighting) -> Void) {
        expect(place, face, isHeld: isHeld, prompt: prompt, completion: completion)
        self.mayLight = mayLight
        checker.start(.check(kind), seal: face.seal, run: run)
    }

    func expect(_ place: FaceEvent.Place, _ face: FaceGuard, isHeld: Bool, prompt: @escaping (FacePrompt) -> Void = { _ in }, completion: @escaping (FaceSighting) -> Void) {
        self.place = place
        self.isHeld = isHeld
        askedAt = ProcessInfo.processInfo.systemUptime
        mayLight = true
        keepDays = Int(face.keepDays)
        onPrompt = prompt
        onSighting = completion
        run += 1
    }

    func keepHeldLook() {
        guard isHeld else { return }
        isHeld = false
        askedAt = ProcessInfo.processInfo.systemUptime
        noteQuietLook()
        quietLook = nil
    }

    var isCameraBusy: Bool {
        return onSighting == nil && !isUsingCamera && ProcessInfo.processInfo.systemUptime - Self.usedCameraAt > Self.cameraCalmsDown && FaceCamera.isRunningSomewhere
    }

    private func forgetHeldLook() {
        guard isHeld else { return }
        isHeld = false
        if quietLook?.0.outcome.isSuspicious == true { noteQuietLook() }
        quietLook = nil
    }

    func stop() {
        forgetHeldLook()
        onPrompt = nil
        onSighting = nil
        light.isOn = false
        checker.stop()
    }

    private func changed(_ state: FaceChecker.State) {
        Self.usedCameraAt = ProcessInfo.processInfo.systemUptime
        isUsingCamera = state.isRunning
        guard onSighting != nil, state.run == run else { return }
        if state.failure != nil {
            note(FaceEvent(place: place, outcome: .blind), picture: nil)
            finish(.blind)
            return
        }
        guard state.isRunning else { return }
        let needsLight = state.needsLight && mayLight
        light.isOn = needsLight
        onPrompt?(FacePrompt(hint: state.hint.rawValue, action: state.action?.rawValue, needsLight: needsLight))
    }

    func finished(_ report: FaceChecker.Report, _ picture: Data?) {
        guard onSighting != nil, report.run == run, let sighting = report.sighting else { return }
        note(FaceEvent(place: place, outcome: .init(sighting), likeness: report.likeness, live: report.live, reason: report.verdict, seconds: isHeld ? 0 : ProcessInfo.processInfo.systemUptime - askedAt), picture: picture)
        finish(sighting)
    }

    private func note(_ event: FaceEvent, picture: Data?) {
        if isHeld || (place == .presence && !event.outcome.isSuspicious) {
            quietLook = (event, picture)
        } else {
            journal.add(event, picture: picture, keepDays: keepDays)
        }
    }

    func noteQuietLook() {
        guard let quietLook else { return }
        journal.add(quietLook.0, picture: quietLook.1, keepDays: keepDays)
    }

    private func finish(_ sighting: FaceSighting) {
        let completion = onSighting
        onPrompt = nil
        onSighting = nil
        light.isOn = false
        completion?(sighting)
        if !isHeld { quietLook = nil }
    }

    deinit {
        forgetHeldLook()
        checker.stop()
        light.isOn = false
    }
}

final class FaceLight {
    private static let name = NSUserInterfaceItemIdentifier("FaceLight")
    private var windows = [NSWindow]()

    static func owns(_ window: NSWindow) -> Bool {
        return window.identifier == name
    }

    var isOn: Bool {
        get { return !windows.isEmpty }
        set {
            guard newValue != isOn else { return }
            windows.forEach { $0.orderOut(nil) }
            windows = newValue ? NSScreen.screens.map(Self.window) : []
        }
    }

    private static func window(_ screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.identifier = name
        window.backgroundColor = .white
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        window.setFrame(screen.frame, display: true)
        if let front = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.orderedWindows.first(where: { $0.isVisible && !owns($0) }) {
            window.level = front.level
            window.order(.below, relativeTo: front.windowNumber)
        } else {
            window.orderFront(nil)
        }
        return window
    }
}
