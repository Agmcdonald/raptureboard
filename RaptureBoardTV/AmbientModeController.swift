import Foundation
import RaptureBoardCore

/// Gives the board a life of its own. When no user message is pinned, this
/// rotates a curated quote on a user-set interval — which is also what makes
/// the tvOS app fully demonstrable with no iPhone paired.
///
/// All the decisions live in `AmbientPolicy` and `QuoteScheduler` (pure and
/// unit-tested); this type owns only the clock and the mutable state.
@Observable
@MainActor
final class AmbientModeController {

    private let catalog: QuoteCatalog?
    private var scheduler: QuoteScheduler
    private var lastRotation: Date

    /// When the current user message arrived; nil while showing ambient content.
    private(set) var pinnedAt: Date?
    private(set) var currentQuote: Quote?

    var policy: AmbientPolicy
    var categories: Set<QuoteCategory>
    var pinBehavior: PinBehavior

    /// Categories imposed by the active schedule rule, if any.
    ///
    /// Transient and never persisted. A rule that changes the pool must not
    /// rewrite the user's saved categories — otherwise they open the phone at
    /// noon to find their settings silently edited by a rule set weeks ago.
    var scheduledCategories: Set<QuoteCategory>?

    /// The pool actually used for rotation.
    ///
    /// An empty override is treated as no override — mirroring the same
    /// guard `BoardViewModel.applyAmbientSettings(from:)` applies to synced
    /// categories (`!record.ambientCategories.isEmpty`) — so a schedule rule
    /// that ends up with an empty `scheduledCategories` set falls back to the
    /// configured pool instead of silently stalling rotation with no quotes
    /// and no explanation.
    var effectiveCategories: Set<QuoteCategory> {
        guard let scheduledCategories, !scheduledCategories.isEmpty else { return categories }
        return scheduledCategories
    }

    init(
        policy: AmbientPolicy = .standard,
        categories: Set<QuoteCategory> = Set(QuoteCategory.allCases),
        pinBehavior: PinBehavior = .defaultBehavior,
        now: Date = Date()
    ) {
        // A missing or unreadable catalog must not take the board down; the
        // app simply has nothing ambient to show.
        self.catalog = try? QuoteCatalog.bundled()

        var policy = policy
        #if DEBUG
        // Rotation is 15 minutes by default, which no one can sit through while
        // testing. Env AMBIENT_ROTATION_SECONDS shortens it.
        if let raw = ProcessInfo.processInfo.environment["AMBIENT_ROTATION_SECONDS"],
           let seconds = Double(raw), seconds > 0 {
            policy.rotationInterval = seconds
        }
        #endif
        self.policy = policy
        self.categories = categories
        self.pinBehavior = pinBehavior
        self.lastRotation = now
        // Seed from the launch time so two TVs in one house don't march in
        // lockstep, while a single run stays reproducible.
        self.scheduler = QuoteScheduler(seed: UInt64(bitPattern: Int64(now.timeIntervalSince1970)))
    }

    var isCatalogAvailable: Bool { catalog != nil }

    var quoteCount: Int { catalog?.entries.count ?? 0 }

    /// How many bundled quotes a category actually has — shown in the TV menu
    /// so an empty category is visible before it's selected rather than after.
    func quoteCount(in category: QuoteCategory) -> Int {
        catalog?.entries.filter { $0.categories.contains(category) }.count ?? 0
    }

    /// Bring the next rotation forward so a settings change is felt at once
    /// instead of after the remainder of the old interval.
    func rotateSoon(now: Date = Date()) {
        lastRotation = now.addingTimeInterval(-policy.rotationInterval)
    }

    /// When the ambient board last changed.
    var lastRotationAt: Date { lastRotation }

    /// When the next ambient rotation is due, or nil while a message is pinned
    /// or ambient is off.
    var nextRotationAt: Date? {
        guard policy.isAmbientEnabled else { return nil }
        if let pinnedAt, policy.isPinned(pinnedAt: pinnedAt, behavior: pinBehavior, now: Date()) {
            return nil
        }
        return lastRotation.addingTimeInterval(policy.rotationInterval)
    }

    /// When the current pin lapses, if it does.
    var pinExpiresAt: Date? {
        guard let pinnedAt else { return nil }
        return policy.pinExpiry(pinnedAt: pinnedAt, behavior: pinBehavior)
    }

    var isPinned: Bool {
        guard let pinnedAt else { return false }
        return policy.isPinned(pinnedAt: pinnedAt, behavior: pinBehavior, now: Date())
    }

    /// Pool for right now: seasonal pools open and close by the local date.
    func availableQuotes(now: Date = Date()) -> [Quote] {
        catalog?.eligible(on: now, categories: effectiveCategories) ?? []
    }

    /// Pick a quote immediately, ignoring the rotation clock. Used at launch so
    /// a fresh install has something to show at once.
    func firstQuote(now: Date = Date()) -> Quote? {
        let quote = scheduler.next(from: availableQuotes(now: now))
        if quote != nil {
            currentQuote = quote
            lastRotation = now
        }
        return quote
    }

    /// The next quote if it is time to rotate, otherwise nil.
    /// Returns nil while a message is pinned or tiles are still moving.
    func rotationDue(now: Date = Date(), isTransitionInFlight: Bool) -> Quote? {
        guard policy.shouldRotate(
            pinnedAt: pinnedAt,
            behavior: pinBehavior,
            lastRotation: lastRotation,
            now: now,
            isTransitionInFlight: isTransitionInFlight
        ) else { return nil }

        guard let quote = scheduler.next(from: availableQuotes(now: now)) else { return nil }
        // A pin that has expired is done; ambient owns the board again.
        pinnedAt = nil
        currentQuote = quote
        lastRotation = now
        return quote
    }

    /// A user message took the board.
    func pinUserMessage(at date: Date = Date()) {
        pinnedAt = date
        currentQuote = nil
        lastRotation = date
    }

    /// The user cleared their message; ambient rotation may resume at once.
    func clearPin(now: Date = Date()) {
        pinnedAt = nil
        // Backdate so the next tick rotates rather than waiting a full interval.
        lastRotation = now.addingTimeInterval(-policy.rotationInterval)
    }
}
