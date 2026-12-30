public struct FaceLimits: Codable, Equatable {
    public var match = 0.5
    public var matchWhileMoving = 0.4
    public var matchForPresence = 0.4
    public var live = 0.5
    public var screen = 0.1
    public var screenLooks = 3
    public var smallestFace = 0.16
    public var darkest = 35.0
    public var straight = 0.12
    public var straightForQuick = 0.7
    public var calmTurn = 0.1
    public var turned = 0.25
    public var calmLift = 0.06
    public var lifted = 0.12
    public var turnedByMistake = 0.35
    public var liftedByMistake = 0.2
    public var framesToHold = 2
    public var framesOfAnother = 3
    public var framesToMatch = 3
    public var framesKept = 5
    public var framesToAccept = 10
    public var framesToRefuse = 20
    public var quickSpan = 0.5
    public var fullTime = 5.0
    public var quickTime = 3.0
    public var unlockSpan = 0.8
    public var unlockTime = 10.0
    public var surelyAnother = 0.3
    public var framesToBeSure = 40

    public init() {
    }

    func suited(to kind: FaceCheckKind) -> FaceLimits {
        guard kind == .presence else { return self }
        var limits = self
        limits.match = matchForPresence
        limits.matchWhileMoving = matchForPresence
        return limits
    }

    var forMistakes: FaceLimits {
        var limits = self
        limits.turned = turnedByMistake
        limits.lifted = liftedByMistake
        return limits
    }
}
