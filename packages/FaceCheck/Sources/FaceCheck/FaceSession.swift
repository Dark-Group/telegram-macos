public enum FaceCheckKind: String, Codable {
    case full
    case quick
    case presence
}

public enum FaceVerdict: String, Codable {
    case accepted
    case stranger
    case lookedFake
    case noAction
    case wrongAction
    case nobody
    case tooDark
}

public enum FaceHint: String {
    case find
    case onlyOne
    case dark
    case closer
    case straight
    case hold
}

public struct FaceSession {
    public let kind: FaceCheckKind
    public let limits: FaceLimits
    private let action: LiveAction?
    public private(set) var verdict: FaceVerdict?
    public private(set) var hint = FaceHint.find
    public private(set) var hasMoved = false

    private var continuity = FaceContinuity()
    private var ready = [FaceSample]()
    private var screens = [Double]()
    private var hasLookedLive = false
    private var watcher: ActionWatcher?
    private var others = [ActionWatcher]()
    private var started: Double?
    private var another = 0

    public init(_ kind: FaceCheckKind, limits: FaceLimits, action: LiveAction) {
        self.kind = kind
        self.limits = limits.suited(to: kind)
        self.action = kind == .full ? action : nil
    }

    public var live: Double {
        return FaceMath.low(ready.map(\.live))
    }

    public var prompt: LiveAction? {
        return isLive && isMatched && !hasMoved && verdict == nil ? action : nil
    }

    public var isLive: Bool {
        return hasLookedLive && screens.count >= limits.screenLooks && screen < limits.screen
    }

    public var screen: Double {
        return FaceMath.median(screens)
    }

    public var likeness: Double {
        return FaceMath.median(ready.suffix(limits.framesKept).map(\.likeness))
    }

    public mutating func see(_ sample: FaceSample) {
        guard verdict == nil else { return }
        let start = started ?? sample.time
        started = start
        hint = hint(for: sample)
        if hint == .dark, ready.isEmpty {
            if sample.time - start > time { verdict = .tooDark }
            return
        }
        if !continuity.holds(sample) { startOver() }
        if hint == .hold { ready.append(sample) }
        if sample.faces == 1, let screen = sample.screen { screens.append(screen) }
        if ready.count >= limits.framesToAccept, live >= limits.live { hasLookedLive = true }
        verdict = refusal(sample) ?? decision() ?? (sample.time - start > time ? missing : nil)
    }

    private mutating func startOver() {
        continuity = FaceContinuity()
        ready = []
        screens = []
        hasLookedLive = false
        hasMoved = false
        watcher = nil
        others = []
        another = 0
    }

    private var time: Double {
        return kind == .full ? limits.fullTime : limits.quickTime
    }

    private var straight: Double {
        return kind == .full ? limits.straight : limits.straightForQuick
    }

    private var isMatched: Bool {
        return ready.count >= limits.framesToMatch && likeness >= limits.match
    }

    private mutating func refusal(_ sample: FaceSample) -> FaceVerdict? {
        guard sample.faces == 1, isMatched else { return nil }
        guard sample.likeness >= limits.matchWhileMoving else {
            another += 1
            return another >= limits.framesOfAnother ? .stranger : nil
        }
        another = 0
        guard let action = prompt else { return nil }
        if watcher == nil {
            let lift = FaceMath.median(ready.map(\.lift))
            watcher = ActionWatcher(action, straightLift: lift, limits: limits)
            others = LiveAction.allCases.filter { $0 != action }.map { ActionWatcher($0, straightLift: lift, limits: limits.forMistakes) }
        }
        let isWrong = others.indices.reduce(false) { others[$1].see(sample) || $0 }
        hasMoved = watcher?.see(sample) == true
        return isWrong && !hasMoved ? .wrongAction : nil
    }

    private func decision() -> FaceVerdict? {
        guard isMatched, let first = ready.first, let last = ready.last else { return nil }
        guard isLive else { return ready.count >= limits.framesToRefuse ? .lookedFake : nil }
        return kind == .full ? (hasMoved ? .accepted : nil) : (last.time - first.time >= limits.quickSpan ? .accepted : nil)
    }

    private var missing: FaceVerdict {
        if ready.count < limits.framesToMatch { return .nobody }
        if !isMatched { return .stranger }
        if ready.count >= limits.framesToAccept, !isLive { return .lookedFake }
        return kind == .full && !hasMoved ? .noAction : .nobody
    }

    private func hint(for sample: FaceSample) -> FaceHint {
        if sample.brightness < limits.darkest { return .dark }
        if sample.faces == 0 { return .find }
        if sample.faces > 1 { return .onlyOne }
        if sample.height < limits.smallestFace { return .closer }
        return abs(sample.turn) > straight ? .straight : .hold
    }
}
