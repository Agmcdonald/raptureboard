import Foundation

/// How long a user's message holds the board before ambient rotation resumes.
/// Mirrors the CloudKit `pinBehavior` field so the iPhone can set it.
public enum PinBehavior: Equatable, Sendable, Codable {
    /// The message stays until the user clears it. The default: a message
    /// someone deliberately sent should not evaporate on a timer.
    case forever
    /// Ambient rotation resumes after this long.
    case minutes(Int)
    /// The message survives exactly one rotation interval.
    case untilNextRotation

    /// How long the pin lasts, or nil for `forever`. `untilNextRotation`
    /// depends on the rotation interval, so it resolves in `AmbientPolicy`.
    public var duration: TimeInterval? {
        switch self {
        case .forever: return nil
        case .minutes(let m): return Double(m) * 60
        case .untilNextRotation: return nil
        }
    }

    /// Wire form for CloudKit and settings. `hours-N` is still accepted on
    /// read so records written before minute-level pins keep working.
    public var rawValue: String {
        switch self {
        case .forever: return "forever"
        case .minutes(let m): return "minutes-\(m)"
        case .untilNextRotation: return "next-rotation"
        }
    }

    public init?(rawValue: String) {
        switch rawValue {
        case "forever": self = .forever
        case "next-rotation": self = .untilNextRotation
        default:
            if rawValue.hasPrefix("minutes-"), let m = Int(rawValue.dropFirst(8)), m > 0 {
                self = .minutes(m)
            } else if rawValue.hasPrefix("hours-"), let h = Int(rawValue.dropFirst(6)), h > 0 {
                // Legacy form.
                self = .minutes(h * 60)
            } else {
                return nil
            }
        }
    }

    /// Convenience for the hour-scale choices.
    public static func hours(_ h: Int) -> PinBehavior { .minutes(h * 60) }

    /// What a hand-sent message gets when nobody has chosen otherwise.
    ///
    /// Deliberately not `.forever`. A pin suppresses scheduled transitions for
    /// its lifetime, so a forever-pin would take one message to switch the
    /// whole schedule off until someone cleared the board — with nothing on
    /// screen to explain why the 11pm blank stopped happening. Two hours is
    /// long enough for a household to see a message and short enough that the
    /// schedule survives it. `.forever` remains available as an explicit choice.
    public static let defaultBehavior: PinBehavior = .minutes(120)

    /// Offered on both platforms, shortest first.
    public static let choices: [PinBehavior] = [
        .untilNextRotation,
        .minutes(1), .minutes(5), .minutes(10), .minutes(15), .minutes(30),
        .minutes(60), .minutes(120),
        .forever,
    ]

    public var displayName: String {
        switch self {
        case .forever: return "Until I clear it"
        case .untilNextRotation: return "Until next rotation"
        case .minutes(let m) where m < 60: return "For \(m) minute\(m == 1 ? "" : "s")"
        case .minutes(let m) where m == 60: return "For 1 hour"
        case .minutes(let m): return "For \(m / 60) hours"
        }
    }
}

/// Decides when ambient rotation may take the board back from a user message.
///
/// The rule the guide is emphatic about: a pinned user message always outranks
/// the rotation timer. Ambient mode is what fills the silence, never something
/// that talks over someone.
public struct AmbientPolicy: Equatable, Sendable {

    /// Rotation interval in seconds; user-configurable.
    public var rotationInterval: TimeInterval
    public var isAmbientEnabled: Bool

    public init(rotationInterval: TimeInterval = 15 * 60, isAmbientEnabled: Bool = true) {
        self.rotationInterval = rotationInterval
        self.isAmbientEnabled = isAmbientEnabled
    }

    public static let standard = AmbientPolicy()

    /// Intervals offered on both platforms. The short ones are genuinely handy
    /// for testing, and 30 s / 1 min are legitimate choices for a board someone
    /// is actively watching.
    public static let intervalChoices: [Int] = [30, 60, 300, 900, 1800, 3600, 7200]

    /// Human label for an interval in seconds.
    public static func intervalLabel(seconds: Int) -> String {
        switch seconds {
        case ..<60: return "\(seconds) seconds"
        case 60: return "1 minute"
        case ..<3600: return "\(seconds / 60) minutes"
        case 3600: return "1 hour"
        default: return "\(seconds / 3600) hours"
        }
    }

    /// Whether a user message posted at `pinnedAt` still holds the board.
    public func isPinned(pinnedAt: Date, behavior: PinBehavior, now: Date) -> Bool {
        switch behavior {
        case .forever:
            return true
        case .minutes:
            guard let duration = behavior.duration else { return true }
            return now < pinnedAt.addingTimeInterval(duration)
        case .untilNextRotation:
            return now < pinnedAt.addingTimeInterval(rotationInterval)
        }
    }

    /// When the pin lapses, or nil if it never does. Used to show the viewer
    /// what the board is going to do next.
    public func pinExpiry(pinnedAt: Date, behavior: PinBehavior) -> Date? {
        switch behavior {
        case .forever: return nil
        case .minutes: return behavior.duration.map(pinnedAt.addingTimeInterval)
        case .untilNextRotation: return pinnedAt.addingTimeInterval(rotationInterval)
        }
    }

    /// Whether ambient rotation may replace the board right now.
    ///
    /// - Parameters:
    ///   - pinnedAt: when the current user message arrived, or nil if the board
    ///     is already showing ambient content.
    ///   - lastRotation: when the ambient board last changed.
    ///   - isTransitionInFlight: tiles still moving. Rotation defers rather
    ///     than interrupting, so a quote never cuts off mid-flip.
    public func shouldRotate(
        pinnedAt: Date?,
        behavior: PinBehavior,
        lastRotation: Date,
        now: Date,
        isTransitionInFlight: Bool
    ) -> Bool {
        guard isAmbientEnabled else { return false }
        // Defer rather than interrupt: the rotation will come round again.
        guard !isTransitionInFlight else { return false }
        // A user's message outranks the timer, always.
        if let pinnedAt, isPinned(pinnedAt: pinnedAt, behavior: behavior, now: now) {
            return false
        }
        return now >= lastRotation.addingTimeInterval(rotationInterval)
    }
}

/// Picks the next ambient quote: a shuffle bag, so every quote in the pool is
/// shown once before any repeats, plus a recent-history window that stops the
/// same quote reappearing right after a season or category change refills the
/// bag.
///
/// Deterministic given a seed, so "no repeats within the window" is a property
/// tests can actually prove rather than sample.
public struct QuoteScheduler: Sendable {

    /// How many recent picks to avoid repeating.
    public var noRepeatWindow: Int
    public private(set) var recentIDs: [String] = []

    private var bag: [String] = []
    private var bagSourceIDs: Set<String> = []
    private var rng: SplitMix64

    public init(seed: UInt64 = 0x5EED, noRepeatWindow: Int = 20) {
        self.noRepeatWindow = noRepeatWindow
        self.rng = SplitMix64(seed: seed)
    }

    /// The next quote to show, or nil when the pool is empty.
    public mutating func next(from pool: [Quote]) -> Quote? {
        guard !pool.isEmpty else { return nil }
        let poolIDs = Set(pool.map(\.id))

        // Refill when the bag runs out, or when the pool itself changed — a
        // month rollover or a category toggle invalidates the old bag.
        if bag.isEmpty || bagSourceIDs != poolIDs {
            refill(with: pool, poolIDs: poolIDs)
        }

        // Prefer a quote outside the recent window; fall back to the first
        // available when the pool is too small to satisfy it, so a small
        // catalog degrades instead of looping forever.
        let window = recentIDs.suffix(noRepeatWindow)
        let pickIndex = bag.firstIndex { !window.contains($0) } ?? bag.startIndex
        let id = bag.remove(at: pickIndex)

        recentIDs.append(id)
        // Keep a little more history than the window so it stays meaningful
        // across a refill.
        let historyLimit = max(noRepeatWindow * 2, 1)
        if recentIDs.count > historyLimit {
            recentIDs.removeFirst(recentIDs.count - historyLimit)
        }

        return pool.first { $0.id == id }
    }

    private mutating func refill(with pool: [Quote], poolIDs: Set<String>) {
        bag = pool.map(\.id).shuffled(using: &rng)
        bagSourceIDs = poolIDs
        // Drop history that no longer refers to anything in the pool.
        recentIDs = recentIDs.filter(poolIDs.contains)
    }
}
