public struct ServerClock {
    public static let secondsBetweenReadings = 5.0 * 60
    private static let mostDifference = 60.0

    private var reading: (time: Double, moment: Double)?
    public private(set) var isConfirmed = false

    public init() {}

    public mutating func read(_ time: Double, at moment: Double) {
        guard !isConfirmed, time.isFinite, time > 0 else { return }
        guard let reading, abs((time - reading.time) - (moment - reading.moment)) < Self.mostDifference else {
            self.reading = (time, moment)
            return
        }
        isConfirmed = moment - reading.moment >= Self.secondsBetweenReadings
    }

    public func time(at moment: Double) -> Int64? {
        guard isConfirmed, let reading else { return nil }
        return Int64(reading.time + moment - reading.moment)
    }
}
