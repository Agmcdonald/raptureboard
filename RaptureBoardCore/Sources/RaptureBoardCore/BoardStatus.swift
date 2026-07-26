import Foundation

/// What the TV is currently doing, published so the phone can show it.
///
/// Deliberately a **separate record** from `BoardRecord`. The TV writes this
/// often (every rotation); the board record carries the revision that drives
/// newest-wins. Mixing them would have the TV bumping revisions and competing
/// with the phone's messages for authorship of the board.
public struct BoardStatus: Equatable, Sendable {

    public static let recordType = "BoardStatus"
    public static let recordName = "tv-status"

    /// What the board is showing right now.
    public var displayedText: String
    /// True when a user message holds the board.
    public var isPinned: Bool
    /// When the pin lapses, if it does.
    public var pinExpiresAt: Date?
    /// When the ambient board last changed.
    public var lastRotationAt: Date?
    /// When the next ambient rotation is due, if ambient is running.
    public var nextRotationAt: Date?
    public var ambientEnabled: Bool
    /// When the TV last wrote this. Lets the phone say how fresh it is —
    /// or that the TV hasn't been seen in a while.
    public var updatedAt: Date

    public init(
        displayedText: String,
        isPinned: Bool,
        pinExpiresAt: Date? = nil,
        lastRotationAt: Date? = nil,
        nextRotationAt: Date? = nil,
        ambientEnabled: Bool,
        updatedAt: Date
    ) {
        self.displayedText = displayedText
        self.isPinned = isPinned
        self.pinExpiresAt = pinExpiresAt
        self.lastRotationAt = lastRotationAt
        self.nextRotationAt = nextRotationAt
        self.ambientEnabled = ambientEnabled
        self.updatedAt = updatedAt
    }

    /// Older than this and we stop implying the TV is watching.
    public static let stalenessThreshold: TimeInterval = 5 * 60

    public func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(updatedAt) > Self.stalenessThreshold
    }

    /// Human summary of what happens next, or nil when nothing is scheduled.
    public func nextChangeDescription(now: Date = Date()) -> String? {
        if isPinned {
            guard let pinExpiresAt else { return "Your message stays until you clear it" }
            return "Your message until \(Self.relative(pinExpiresAt, from: now))"
        }
        guard ambientEnabled, let nextRotationAt else { return nil }
        return "Next quote \(Self.relative(nextRotationAt, from: now))"
    }

    static func relative(_ date: Date, from now: Date) -> String {
        let seconds = Int(date.timeIntervalSince(now).rounded())
        if seconds <= 0 { return "any moment" }
        if seconds < 60 { return "in \(seconds)s" }
        if seconds < 3600 { return "in \(seconds / 60)m" }
        return "in \(seconds / 3600)h \((seconds % 3600) / 60)m"
    }
}
