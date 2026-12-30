import Foundation

public struct FaceEvent: Codable, Equatable {
    public enum Place: String, Codable {
        case launch
        case lock
        case blur
        case presence
    }

    public enum Outcome: String, Codable {
        case user
        case stranger
        case fake
        case nobody
        case unclear
        case dark
        case blind
        case withoutFace

        public init(_ sighting: FaceSighting) {
            self = Outcome(rawValue: sighting.rawValue) ?? .blind
        }

        public var isSuspicious: Bool {
            return self == .stranger || self == .fake
        }
    }

    public var id: String
    public var date: Date
    public var place: Place
    public var outcome: Outcome
    public var likeness: Double
    public var live: Double
    public var reason: String?
    public var seconds: Double?
    public var hasPicture: Bool

    public init(date: Date = Date(), place: Place, outcome: Outcome, likeness: Double = 0, live: Double = 0, reason: String? = nil, seconds: Double? = nil, hasPicture: Bool = false) {
        id = Self.stamp(date) + "-" + UUID().uuidString.prefix(8)
        self.date = date
        self.place = place
        self.outcome = outcome
        self.likeness = likeness
        self.live = live
        self.reason = reason
        self.seconds = seconds
        self.hasPicture = hasPicture
    }

    static func stamp(_ date: Date) -> String {
        return String(format: "%013.0f", date.timeIntervalSince1970 * 1000)
    }
}
