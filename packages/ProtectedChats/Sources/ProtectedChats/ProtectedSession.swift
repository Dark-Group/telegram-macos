import Foundation

public struct ProtectedSession: Equatable {
    private var usedAt: TimeInterval?
    public var limit: TimeInterval
    public private(set) var showsLockedChats = false

    public init(limit: TimeInterval) {
        self.limit = limit
    }

    public var isOpen: Bool {
        return usedAt != nil
    }

    public mutating func open(at now: TimeInterval) {
        usedAt = now
    }

    public mutating func close() {
        usedAt = nil
        showsLockedChats = false
    }

    public mutating func showLockedChat() {
        showsLockedChats = isOpen
    }

    public func isNeeded(insideSpace: Bool, onSettingsPage: Bool) -> Bool {
        return isOpen && (showsLockedChats || insideSpace || onSettingsPage)
    }

    public func isOver(at now: TimeInterval) -> Bool {
        guard let usedAt else { return false }
        return now < usedAt || now - usedAt >= limit
    }

    public mutating func use(at now: TimeInterval) -> Bool {
        guard isOpen, !isOver(at: now) else { return false }
        usedAt = now
        return true
    }
}
