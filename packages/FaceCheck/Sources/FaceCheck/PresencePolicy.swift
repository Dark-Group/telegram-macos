public struct PresencePolicy {
    public enum Away: Int32, CaseIterable {
        case off
        case blur
        case look

        public func isWeaker(than other: Away) -> Bool {
            return strength < other.strength
        }

        private var strength: Int {
            switch self {
            case .off: return 0
            case .look: return 1
            case .blur: return 2
            }
        }
    }

    public struct Settings: Equatable {
        public var isOn: Bool
        public var away: Away
        public var checksPresence: Bool
        public var interval: Double
        public var lockAfter: Double

        public init(isOn: Bool = false, away: Away = .look, checksPresence: Bool = true, interval: Double = 60, lockAfter: Double = 900) {
            self.isOn = isOn
            self.away = away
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
        public var isSeen: Bool
        public var isCameraBusy: Bool

        public init(now: Double, idle: Double = 0, isActive: Bool = true, isInCall: Bool = false, isLidClosed: Bool = false, hasTouchId: Bool = true, isSeen: Bool = true, isCameraBusy: Bool = false) {
            self.now = now
            self.idle = idle
            self.isActive = isActive
            self.isInCall = isInCall
            self.isLidClosed = isLidClosed
            self.hasTouchId = hasTouchId
            self.isSeen = isSeen
            self.isCameraBusy = isCameraBusy
        }

        var canLook: Bool {
            return !isInCall && !isCameraBusy && !isLidClosed
        }

        var canBeOpened: Bool {
            return !isLidClosed || hasTouchId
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
    private static let seenJustNow = 15.0
    private static let pauseAfterTurnedFace = 20.0
    private static let longestTurnedFace = 180.0
    private static let pauseAfterStranger = 20.0
    private static let lockAfterStranger = 60.0

    public private(set) var settings: Settings
    public private(set) var state = State.open
    public private(set) var checking: Check?
    public private(set) var isOffering = false
    private var lastSeen: Double
    private var lastSure: Double
    private var nextLook: Double?
    private var misses = 0
    private var failures = 0
    private var hasLookedInQuiet = false
    private var trustsDark = true
    private var waitsForInput = false
    private var wasQuiet = false
    private var turnedSince: Double?
    private var isCoveredUnseen = false
    private var wasUnseen = false
    private var hasStranger = false

    public init(settings: Settings, now: Double) {
        self.settings = settings
        lastSeen = now
        lastSure = now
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
        isCoveredUnseen = false
        if isBlurred { return (checking == .presence ? stop() : []) + retry(around) }
        guard settings.isOn, settings.away == .look else { return [] }
        if wasUnseen, around.now - lastSeen >= settings.interval { return cover(around) + retry(around) }
        wasUnseen = false
        if isBackAtWork(around) { lookSoon(around.now) }
        return []
    }

    public mutating func resign(_ around: Surroundings) -> [Action] {
        guard settings.isOn else { return [] }
        isOffering = false
        guard state == .open, settings.away != .off else { return stop() }
        return settings.away == .look ? lookFromAfar(around, hasJustLeft: true) : cover(around)
    }

    public mutating func tick(_ around: Surroundings) -> [Action] {
        guard settings.isOn else { return [] }
        switch state {
        case .locked:
            return []
        case let .blurred(since):
            guard around.now - since < (hasStranger ? min(Self.lockAfterStranger, settings.lockAfter) : settings.lockAfter) else {
                state = .blurred(since: around.now)
                return stop() + [.lock]
            }
            if isOffering, around.idle >= Self.quietBeforeLook {
                isOffering = false
                waitsForInput = true
            }
            return around.isActive ? [] : waitForUser(around)
        case .open:
            return isApart(around) ? lookFromAfar(around, hasJustLeft: false) : look(around)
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
        case (.presence, .open): return isApart(around) ? presentFromAfar(sighting, around) : present(sighting, around)
        case (.presence, .blurred): return watched(sighting, around)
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
        _ = isBackAtWork(around)
        guard settings.checksPresence || (settings.away == .look && nextLook != nil), around.isActive, !around.isInCall, !around.isLidClosed, checking == nil else { return [] }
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
            let sure = lastSure
            confirm(around.now)
            lastSure = sure
            return []
        }
    }

    private func isApart(_ around: Surroundings) -> Bool {
        return settings.away == .look && !around.isActive
    }

    private mutating func isBackAtWork(_ around: Surroundings) -> Bool {
        let isQuiet = around.idle >= Self.quietBeforeLook
        defer { wasQuiet = isQuiet }
        if !isQuiet { hasLookedInQuiet = false }
        return wasQuiet && !isQuiet
    }

    private mutating func cover(_ around: Surroundings) -> [Action] {
        return stop() + (around.canBeOpened ? blur(around.now, waitsForInput: false) : [])
    }

    private mutating func lookFromAfar(_ around: Surroundings, hasJustLeft: Bool) -> [Action] {
        if isBackAtWork(around) || hasJustLeft { lookSoon(around.now) }
        guard around.canLook else { return cover(around) }
        let unseen = around.now - lastSeen
        if !around.isSeen || wasUnseen, unseen >= settings.interval {
            let actions = cover(around)
            isCoveredUnseen = true
            return actions
        }
        wasUnseen = !around.isSeen
        guard around.isSeen else {
            if checking != nil { nextLook = around.now }
            return stop()
        }
        guard checking == nil, !hasJustLeft else { return [] }
        if let nextLook {
            return around.now >= nextLook ? check(.presence) : []
        }
        if unseen >= settings.interval { return check(.presence) }
        guard around.idle >= Self.quietBeforeLook, !hasLookedInQuiet else { return [] }
        hasLookedInQuiet = true
        return check(.presence)
    }

    private mutating func lookSoon(_ now: Double) {
        if now - lastSure >= Self.seenJustNow { nextLook = now }
    }

    private mutating func presentFromAfar(_ sighting: FaceSighting, _ around: Surroundings) -> [Action] {
        switch sighting {
        case .user:
            confirm(around.now)
            trustsDark = false
            return []
        case .stranger:
            let actions = blur(around.now, waitsForInput: false)
            expectUser(around.now)
            return actions
        case .dark, .blind:
            return blur(around.now, waitsForInput: false)
        case .unclear where around.idle < Self.quietBeforeLook:
            let since = turnedSince ?? around.now
            turnedSince = since
            guard around.now - since < Self.longestTurnedFace else { return blur(around.now, waitsForInput: false) }
            nextLook = around.now + Self.pauseAfterTurnedFace
            return []
        case .fake, .nobody, .unclear:
            misses += 1
            guard misses < (sighting == .unclear ? Self.unclearLooksToBlur : Self.missesToBlur) else {
                return blur(around.now, waitsForInput: false)
            }
            nextLook = around.now + Self.pauseBeforeSecondLook
            return []
        }
    }

    private mutating func expectUser(_ now: Double) {
        hasStranger = true
        nextLook = now + Self.pauseAfterStranger
    }

    private mutating func waitForUser(_ around: Surroundings) -> [Action] {
        guard settings.away == .look, isCoveredUnseen || hasStranger else { return [] }
        guard around.isSeen else { return stop() }
        guard around.canLook else {
            isCoveredUnseen = false
            return stop()
        }
        guard checking == nil else { return [] }
        if isCoveredUnseen { return check(.reveal) }
        return nextLook.map { around.now >= $0 } == true ? check(.presence) : []
    }

    private mutating func watched(_ sighting: FaceSighting, _ around: Surroundings) -> [Action] {
        guard sighting == .user else {
            nextLook = around.now + Self.pauseAfterStranger
            return []
        }
        hasStranger = false
        nextLook = nil
        state = .blurred(since: around.now)
        return []
    }

    private mutating func returned(_ sighting: FaceSighting, _ around: Surroundings) -> [Action] {
        if sighting == .user { return open(around.now) }
        if sighting == .stranger, !around.isActive {
            isCoveredUnseen = false
            state = .blurred(since: around.now)
            expectUser(around.now)
            return [.stopCheck]
        }
        failures += 1
        guard sighting == .blind || failures >= Self.failuresToOffer else { return check(.reveal) }
        guard !around.isActive else { return offer() }
        isCoveredUnseen = false
        return [.stopCheck]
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
        forgetMisses()
        return [.blur]
    }

    private mutating func confirm(_ now: Double) {
        lastSeen = now
        lastSure = now
        forgetMisses()
        isOffering = false
        waitsForInput = false
        trustsDark = true
    }

    private mutating func forgetMisses() {
        nextLook = nil
        misses = 0
        failures = 0
        turnedSince = nil
        wasUnseen = false
        isCoveredUnseen = false
        hasStranger = false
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
