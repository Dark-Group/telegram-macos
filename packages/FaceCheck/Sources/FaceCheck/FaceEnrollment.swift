public struct FaceEnrollment {
    public enum Pose: String, CaseIterable {
        case straight
        case left
        case right
        case up
        case down
    }

    static let framesPerPose = 4
    private static let samePerson = 0.4
    private static let apart = 0.12
    private static let blurred = 6.0

    public let limits: FaceLimits
    public private(set) var vectors = [[Float]]()
    public private(set) var hint = FaceHint.find
    public private(set) var isRight = false
    private var taken = 0
    private var lift: Double?
    private var last = -Double.infinity

    public init(limits: FaceLimits) {
        self.limits = limits
    }

    public var pose: Pose? {
        let index = taken / Self.framesPerPose
        return index < Pose.allCases.count ? Pose.allCases[index] : nil
    }

    public var progress: Double {
        return Double(taken) / Double(Self.framesPerPose * Pose.allCases.count)
    }

    public mutating func see(_ sample: FaceSample, vector: [Float]?) {
        guard let pose else { return }
        hint = hint(for: sample)
        isRight = hint == .hold && fits(sample, pose)
        guard hint == .hold, let vector, sample.time - last >= Self.apart, fits(sample, pose) else { return }
        if let first = vectors.first, FaceMath.likeness(first, vector) < Self.samePerson {
            return
        }
        if pose == .straight { lift = lift ?? sample.lift }
        vectors.append(vector)
        taken += 1
        last = sample.time
    }

    private func fits(_ sample: FaceSample, _ pose: Pose) -> Bool {
        let raised = sample.lift - (lift ?? sample.lift)
        switch pose {
        case .straight: return abs(sample.turn) < limits.calmTurn
        case .left: return sample.turn < -limits.calmTurn && sample.turn > -2 * limits.turned
        case .right: return sample.turn > limits.calmTurn && sample.turn < 2 * limits.turned
        case .up: return raised > limits.calmLift
        case .down: return raised < -limits.calmLift
        }
    }

    private func hint(for sample: FaceSample) -> FaceHint {
        if sample.faces == 0 { return sample.brightness < limits.darkest ? .dark : .find }
        if sample.faces > 1 { return .onlyOne }
        if sample.height < limits.smallestFace { return .closer }
        if sample.brightness < limits.darkest { return .dark }
        return sample.sharpness < Self.blurred || sample.live < limits.live ? .find : .hold
    }
}
