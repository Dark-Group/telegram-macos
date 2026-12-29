struct FaceContinuity {
    private static let mayVanish = 0.35
    private static let farthestStep = 0.45
    private static let largestGrowth = 1.45

    private var last: FaceSample?

    mutating func holds(_ sample: FaceSample) -> Bool {
        guard sample.faces < 2 else { return false }
        guard sample.faces == 1 else { return last.map { sample.time - $0.time <= Self.mayVanish } ?? true }
        defer { last = sample }
        guard let last else { return true }
        let growth = sample.height / last.height
        let dx = sample.x - last.x
        let dy = sample.y - last.y
        let step = Self.farthestStep * last.height
        return dx * dx + dy * dy <= step * step && growth < Self.largestGrowth && growth > 1 / Self.largestGrowth
    }
}
