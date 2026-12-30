public enum FaceSighting: String, Codable {
    case user
    case stranger
    case fake
    case nobody
    case unclear
    case dark
    case blind

    public init(_ verdict: FaceVerdict, likeness: Double, sawFace: Bool) {
        switch verdict {
        case .accepted: self = .user
        case .stranger: self = likeness < FaceLimits().surelyAnother ? .stranger : .unclear
        case .lookedFake: self = .fake
        case .noAction, .wrongAction: self = .unclear
        case .nobody: self = sawFace ? .unclear : .nobody
        case .tooDark: self = .dark
        }
    }
}
