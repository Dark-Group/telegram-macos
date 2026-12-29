import AppKit
import FaceCheck
import InputDataUI
import LoomCore
import LoomTelegram
import LoomUI
import TelegramTheme

final class PrivacyShieldState {
    enum Step: Equatable {
        case waiting
        case checking(FacePrompt)
        case offering
    }

    var tryAgain: () -> Void = {}
    var useTouchId: () -> Void = {}
    var usePasscode: () -> Void = {}
    var hasTouchId = false {
        didSet { publish() }
    }
    var lastMiss: FaceSighting?
    private var step = Step.waiting
    private var updates = [UUID: (Value) -> Void]()

    func show(_ step: Step) {
        if step == .waiting { lastMiss = nil }
        self.step = step
        publish()
    }

    func libraries() -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.privacyShield])
        libraries.implementSource("privacyShield.state") { [weak self] _, _, update in
            guard let self else { return {} }
            let id = UUID()
            self.updates[id] = update
            update(self.record)
            return { [weak self] in self?.updates[id] = nil }
        }
        libraries.implementAction("privacyShield.tryAgain") { [weak self] _, _ in self?.tryAgain() }
        libraries.implementAction("privacyShield.touchId") { [weak self] _, _ in self?.useTouchId() }
        libraries.implementAction("privacyShield.passcode") { [weak self] _, _ in self?.usePasscode() }
        return libraries
    }

    var record: Value {
        var values: [String: Value] = ["touchId": .bool(hasTouchId), "miss": lastMiss.map { .string($0.rawValue) } ?? .null, "hint": .null, "light": .bool(false)]
        switch step {
        case .waiting:
            values["step"] = .string("waiting")
        case let .checking(prompt):
            values["step"] = .string("checking")
            values["hint"] = .string(prompt.hint)
            values["light"] = .bool(prompt.needsLight)
        case .offering:
            values["step"] = .string("offering")
        }
        return .record(LoomRecord(values))
    }

    private func publish() {
        let record = record
        updates.values.forEach { $0(record) }
    }
}

final class PrivacyCover: NSWindow, NSDraggingDestination {
    private static let smallestForText = NSSize(width: 280, height: 220)
    private(set) weak var covered: NSWindow?
    private var screenView: LoomEmbeddedScreen?

    init(over window: NSWindow, state: PrivacyShieldState) {
        covered = window
        super.init(contentRect: window.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        appearance = window.effectiveAppearance
        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: window.frame.size))
        blur.blendingMode = .behindWindow
        blur.material = .fullScreenUI
        blur.state = .active
        blur.autoresizingMask = [.width, .height]
        contentView = blur
        addText(to: blur, state)
        registerForDraggedTypes([.fileURL, .URL, .string, .html, .rtf, .png, .tiff, NSPasteboard.PasteboardType("public.data"), NSPasteboard.PasteboardType("public.item")] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        attach(to: window)
    }

    private func attach(to window: NSWindow) {
        window.addChildWindow(self, ordered: .above)
        level = window.level.rawValue < NSWindow.Level.popUpMenu.rawValue ? window.level : .screenSaver
    }

    private func addText(to view: NSView, _ state: PrivacyShieldState) {
        guard frame.width >= Self.smallestForText.width, frame.height >= Self.smallestForText.height, let environment = InputDataUIHooks.shared.loomEnvironment(theme) else { return }
        screenView = LoomEmbeddedScreen(.bundled(id: "passcode.shield", bundle: .module), environment: environment, account: nil, frame: view.bounds, state: [:], libraries: state.libraries())
        guard let text = screenView?.view else { return }
        text.autoresizingMask = [.width, .height]
        view.addSubview(text)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func close() {
    }

    func fit() {
        guard let covered else { return }
        if frame != covered.frame { setFrame(covered.frame, display: true) }
        if parent == nil { attach(to: covered) }
    }

    func takeOff() {
        covered?.removeChildWindow(self)
        orderOut(nil)
        contentView = nil
        screenView = nil
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return []
    }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return []
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        return false
    }
}
