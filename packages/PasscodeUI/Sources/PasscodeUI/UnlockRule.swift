struct UnlockRule: Equatable {
    enum Step: Equatable {
        case open
        case face
        case finger
        case passcode
    }

    var usesTouchId: Bool
    var usesFace: Bool
    var isLidClosed = false
    var isFaceBlocked = false

    func next(finger: Bool, passcode: Bool, face: Bool = false) -> Step {
        guard finger || passcode else { return .passcode }
        if !usesFace || isLidClosed || face { return .open }
        if !isFaceBlocked { return .face }
        if !usesTouchId || (finger && passcode) { return .open }
        return finger ? .passcode : .finger
    }
}
