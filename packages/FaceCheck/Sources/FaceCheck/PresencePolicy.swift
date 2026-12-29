public struct PresencePolicy {
    public struct Settings: Equatable {
        public var isOn: Bool
        public var blursOnLeave: Bool
        public var checksPresence: Bool
        public var interval: Double
        public var lockAfter: Double

        public init(isOn: Bool = false, blursOnLeave: Bool = true, checksPresence: Bool = true, interval: Double = 60, lockAfter: Double = 900) {
            self.isOn = isOn
            self.blursOnLeave = blursOnLeave
            self.checksPresence = checksPresence
            self.interval = interval
            self.lockAfter = lockAfter
        }
    }

    public struct Surroundings: Equatable {
        public var now: Double
        public var idle: Double
        public var isActive: Bool
        public var isInCall: Bool
        public var isLidClosed: Bool
        public var hasTouchId: Bool

        public init(now: Double, idle: Double = 0, isActive: Bool = true, isInCall: Bool = false, isLidClosed: Bool = false, hasTouchId: Bool = true) {
            self.now = now
            self.idle = idle
            self.isActive = isActive
            self.isInCall = isInCall
            self.isLidClosed = isLidClosed
            self.hasTouchId = hasTouchId
        }
    }

    public enum State: Equatable {
        case open
        case blurred(since: Double)
        case locked
    }

    public enum Check: Equatable {
        case presence
        case reveal
    }

    public enum Action: Equatable {
        case blur
        case reveal
        case check(Check)
        case stopCheck
        case offerAnotherWay
        case lock
    }

    private static let quietBeforeLook = 20.0
    private static let pauseBeforeSecondLook = 3.0
    private static let missesToBlur = 2
    private static let unclearLooksToBlur = 3
    private static let failuresToOffer = 2

    public private(set) var settings: Settings
    public private(set) var state = State.open
    public private(set) var checking: Check?
    public private(set) var isOffering = false
    private var lastSeen: Double
    private var nextLook: Double?
    private var misses = 0
    private var failures = 0
    private var hasLookedInQuiet = false
    private var trustsDark = true
    private var waitsForInput = false

    public init(settings: Settings, now: Double) {
        self.settings = settings
        lastSeen = now
    }

    public var isBlurred: Bool {
        if case .blurred = state { return true }
        return false
    }

    public mutating func change(_ settings: Settings, _ around: Surroundings) -> [Action] {
        let wasOn = self.settings.isOn
        self.settings = settings
        if settings.isOn {
            if !wasOn { confirm(around.now) }
            return []
        }
        let actions = stop() + (isBlurred ? [.reveal] : [])
        if isBlurred { state = .open }
        return actions
    }

    public mutating func activate(_ around: Surroundings) -> [Action] {
        return isBlurred ? retry(around) : []
    }

    public mutating func resign(_ around: Surroundings) -> [Action] {
        guard settings.isOn else { return [] }
        isOffering = false
        let actions = stop()
        guard state == .open, settings.blursOnLeave, !around.isLidClosed || around.hasTouchId else { return actions }
        return actions + blur(around.now, waitsForInput: false)
    }

    public mutating func tick(_ around: Surroundings) -> [Action] {
        guard settings.isOn else { return [] }
        switch state {
        case .locked:
            return []
        case let .blurred(since):
            guard around.now - since < settings.lockAfter else {
                state = .blurred(since: around.now)
                return stop() + [.lock]
            }
            if isOffering, around.idle >= Self.quietBeforeLook {
                isOffering = false
                waitsForInput = true
            }
            return []
        case .open:
            return look(around)
        }
    }

    public mutating func input(_ around: Surroundings) -> [Action] {
        return waitsForInput ? retry(around) : []
    }

    public mutating func retry(_ around: Surroundings) -> [Action] {
        guard isBlurred, checking == nil, around.isActive else { return [] }
        failures = 0
        waitsForInput = false
        return around.isLidClosed ? offer() : check(.reveal)
    }

    public mutating func stopToAsk() -> [Action] {
        let actions = stop()
        return isBlurred ? actions + offer() : actions
    }

    public mutating func saw(_ sighting: FaceSighting, _ around: Surroundings) -> [Action] {
        guard let kind = checking else { return [] }
        checking = nil
        switch (kind, state) {
        case (.presence, .open): return present(sighting, around)
        case (.reveal, .blurred): return returned(sighting, around)
        default: return []
        }
    }

    public mutating func passed(_ around: Surroundings) -> [Action] {
        guard isBlurred else { return [] }
        let actions = stop()
        return actions + open(around.now)
    }

    public mutating func locked() -> [Action] {
        let actions = stop()
        state = .locked
        isOffering = false
        return actions
    }

    public mutating func unlocked(_ around: Surroundings) -> [Action] {
        guard state == .locked else { return [] }
        state = .open
        confirm(around.now)
        return around.isActive ? [] : resign(around)
    }

    private mutating func look(_ around: Surroundings) -> [Action] {
        if around.idle < Self.quietBeforeLook { hasLookedInQuiet = false }
        guard settings.checksPresence, around.isActive, !around.isInCall, !around.isLidClosed, checking == nil else { return [] }
        if let nextLook {
            return around.now >= nextLook ? check(.presence) : []
        }
        if around.now - lastSeen >= settings.interval {
            return check(.presence)
        }
        guard around.idle >= Self.quietBeforeLook, !hasLookedInQuiet else { return [] }
        hasLookedInQuiet = true
        return check(.presence)
    }

    private mutating func present(_ sighting: FaceSighting, _ around: Surroundings) -> [Action] {
        switch sighting {
        case .user:
            confirm(around.now)
            trustsDark = false
            return []
        case .stranger:
            return blur(around.now, waitsForInput: true)
        case .fake, .nobody, .unclear:
            misses += 1
            guard misses < (sighting == .unclear ? Self.unclearLooksToBlur : Self.missesToBlur) else {
                return blur(around.now, waitsForInput: true)
            }
            nextLook = around.now + Self.pauseBeforeSecondLook
            return []
        case .dark, .blind:
            guard trustsDark, around.idle < settings.interval else { return blur(around.now, waitsForInput: true) }
            confirm(around.now)
            return []
        }
    }

    private mutating func returned(_ sighting: FaceSighting, _ around: Surroundings) -> [Action] {
        if sighting == .user { return open(around.now) }
        failures += 1
        return sighting == .blind || failures >= Self.failuresToOffer ? offer() : check(.reveal)
    }

    private mutating func open(_ now: Double) -> [Action] {
        state = .open
        confirm(now)
        return [.reveal]
    }

    private mutating func blur(_ now: Double, waitsForInput: Bool) -> [Action] {
        state = .blurred(since: now)
        self.waitsForInput = waitsForInput
        isOffering = false
        nextLook = nil
        misses = 0
        failures = 0
        return [.blur]
    }

    private mutating func confirm(_ now: Double) {
        lastSeen = now
        nextLook = nil
        misses = 0
        failures = 0
        isOffering = false
        waitsForInput = false
        trustsDark = true
    }

    private mutating func offer() -> [Action] {
        isOffering = true
        return [.offerAnotherWay]
    }

    private mutating func check(_ kind: Check) -> [Action] {
        checking = kind
        isOffering = false
        return [.check(kind)]
    }

    private mutating func stop() -> [Action] {
        guard checking != nil else { return [] }
        checking = nil
        return [.stopCheck]
    }
}
