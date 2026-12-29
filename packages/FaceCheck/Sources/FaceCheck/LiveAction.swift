public enum LiveAction: String, Codable, CaseIterable {
    case left
    case right
    case up
}

struct ActionWatcher {
    let action: LiveAction
    let straightLift: Double
    let limits: FaceLimits
    private var wasCalm = false
    private var held = 0

    init(_ action: LiveAction, straightLift: Double, limits: FaceLimits) {
        self.action = action
        self.straightLift = straightLift
        self.limits = limits
    }

    mutating func see(_ sample: FaceSample) -> Bool {
        let (value, calm, done): (Double, Double, Double)
        switch action {
        case .right: (value, calm, done) = (sample.turn, limits.calmTurn, limits.turned)
        case .left: (value, calm, done) = (-sample.turn, limits.calmTurn, limits.turned)
        case .up: (value, calm, done) = (sample.lift - straightLift, limits.calmLift, limits.lifted)
        }
        if abs(value) < calm { wasCalm = true }
        held = wasCalm && value >= done ? held + 1 : 0
        return held >= limits.framesToHold
    }
}
