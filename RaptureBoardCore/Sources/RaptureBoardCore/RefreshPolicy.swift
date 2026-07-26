import Foundation

/// When the TV should go and ask CloudKit for the board.
///
/// Push is a hint, not a delivery guarantee, so three things drive a refresh
/// and this decides between them:
///  * a change notification arrived (fast path)
///  * the app came to the foreground
///  * a quiet interval elapsed while the app is on screen (the safety net for
///    every push that never showed up)
///
/// Pure and clock-injected, so the debounce is testable without waiting.
public struct RefreshPolicy: Equatable, Sendable {

    /// Duplicate notifications inside this window collapse into one fetch.
    /// CloudKit can deliver the same change more than once, and a board that
    /// replays the same transition twice looks broken.
    public var debounceInterval: TimeInterval
    /// How often to reconcile while the app is frontmost, covering pushes that
    /// were dropped, delayed, or never sent.
    public var activeReconcileInterval: TimeInterval

    /// 10 s rather than the 20–30 s the guide suggests as a floor: a board
    /// plugged into mains power fetching one small record is cheap, and when
    /// push doesn't arrive this interval *is* the delivery time. Halving it
    /// halves the worst case a viewer actually experiences.
    public init(
        debounceInterval: TimeInterval = 2,
        activeReconcileInterval: TimeInterval = 10
    ) {
        self.debounceInterval = debounceInterval
        self.activeReconcileInterval = activeReconcileInterval
    }

    public static let standard = RefreshPolicy()

    /// Whether a change notification should trigger a fetch now.
    public func shouldFetchForNotification(lastFetch: Date?, now: Date) -> Bool {
        guard let lastFetch else { return true }
        return now.timeIntervalSince(lastFetch) >= debounceInterval
    }

    /// Whether the periodic safety net is due.
    public func shouldReconcile(lastFetch: Date?, now: Date) -> Bool {
        guard let lastFetch else { return true }
        return now.timeIntervalSince(lastFetch) >= activeReconcileInterval
    }
}
