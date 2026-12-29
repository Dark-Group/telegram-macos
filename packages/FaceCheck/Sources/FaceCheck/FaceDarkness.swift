struct FaceDarkness {
    private static let cameraWakesUp = 0.45

    static func hint(_ hint: FaceHint, at time: Double) -> FaceHint {
        return hint == .dark && time < cameraWakesUp ? .find : hint
    }

    private static let framesToBeSure = 3

    let darkest: Double
    private var dark = 0

    init(darkest: Double) {
        self.darkest = darkest
    }

    mutating func needsLight(_ sample: FaceSample) -> Bool {
        guard sample.time >= Self.cameraWakesUp else { return false }
        dark = sample.brightness < darkest ? dark + 1 : 0
        return dark >= Self.framesToBeSure
    }
}
