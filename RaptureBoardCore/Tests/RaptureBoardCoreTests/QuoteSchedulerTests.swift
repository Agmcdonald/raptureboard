import Foundation
import Testing
@testable import RaptureBoardCore

struct PinBehaviorTests {

    @Test func roundTripsThroughWireForm() {
        for behavior: PinBehavior in [.forever, .untilNextRotation, .hours(1), .hours(4), .hours(24)] {
            #expect(PinBehavior(rawValue: behavior.rawValue) == behavior)
        }
    }

    @Test func rejectsMalformedWireForms() {
        for raw in ["", "hours-", "hours-0", "hours--3", "hours-abc", "nonsense", "hours--1"] {
            #expect(PinBehavior(rawValue: raw) == nil, "accepted '\(raw)'")
        }
    }
}

struct AmbientPolicyTests {

    let policy = AmbientPolicy(rotationInterval: 900) // 15 minutes
    let pinned = Date(timeIntervalSinceReferenceDate: 100_000)

    // MARK: Pin lifetime

    @Test func foreverPinNeverExpires() {
        #expect(policy.isPinned(pinnedAt: pinned, behavior: .forever, now: pinned))
        #expect(policy.isPinned(pinnedAt: pinned, behavior: .forever, now: pinned.addingTimeInterval(86_400 * 365)))
    }

    @Test func hoursPinExpiresAfterThatManyHours() {
        let behavior = PinBehavior.hours(4)
        #expect(policy.isPinned(pinnedAt: pinned, behavior: behavior, now: pinned.addingTimeInterval(3600 * 3.9)))
        #expect(!policy.isPinned(pinnedAt: pinned, behavior: behavior, now: pinned.addingTimeInterval(3600 * 4.1)))
    }

    @Test func nextRotationPinLastsOneInterval() {
        let behavior = PinBehavior.untilNextRotation
        #expect(policy.isPinned(pinnedAt: pinned, behavior: behavior, now: pinned.addingTimeInterval(899)))
        #expect(!policy.isPinned(pinnedAt: pinned, behavior: behavior, now: pinned.addingTimeInterval(901)))
    }

    // MARK: Rotation gating

    @Test func rotatesOnceTheIntervalElapses() {
        let last = pinned
        #expect(!policy.shouldRotate(pinnedAt: nil, behavior: .forever, lastRotation: last,
                                     now: last.addingTimeInterval(899), isTransitionInFlight: false))
        #expect(policy.shouldRotate(pinnedAt: nil, behavior: .forever, lastRotation: last,
                                    now: last.addingTimeInterval(901), isTransitionInFlight: false))
    }

    @Test func pinnedMessageAlwaysOutranksRotation() {
        // The headline rule: a timer never talks over a user's message.
        let last = pinned
        let wellPastInterval = last.addingTimeInterval(86_400)
        #expect(!policy.shouldRotate(pinnedAt: pinned, behavior: .forever, lastRotation: last,
                                     now: wellPastInterval, isTransitionInFlight: false))
    }

    @Test func rotationResumesAfterPinExpires() {
        let last = pinned
        let now = pinned.addingTimeInterval(3600 * 5)
        #expect(policy.shouldRotate(pinnedAt: pinned, behavior: .hours(4), lastRotation: last,
                                    now: now, isTransitionInFlight: false))
    }

    @Test func rotationDefersWhileTilesAreStillMoving() {
        // Deferring, not skipping: a quote must never cut off mid-flip.
        let last = pinned
        #expect(!policy.shouldRotate(pinnedAt: nil, behavior: .forever, lastRotation: last,
                                     now: last.addingTimeInterval(5000), isTransitionInFlight: true))
    }

    @Test func disabledAmbientNeverRotates() {
        let off = AmbientPolicy(rotationInterval: 900, isAmbientEnabled: false)
        #expect(!off.shouldRotate(pinnedAt: nil, behavior: .forever, lastRotation: pinned,
                                  now: pinned.addingTimeInterval(86_400), isTransitionInFlight: false))
    }
}

struct QuoteSchedulerTests {

    private func pool(_ count: Int) -> [Quote] {
        (0..<count).map {
            Quote(id: "q\($0)", text: "TEXT \($0)", attribution: "ANON",
                  categories: [.proverbs], rights: "traditional")
        }
    }

    @Test func emptyPoolYieldsNothing() {
        var scheduler = QuoteScheduler()
        #expect(scheduler.next(from: []) == nil)
    }

    @Test func singleQuotePoolDoesNotHangAndKeepsReturningIt() {
        // Degenerate case: the no-repeat rule cannot be honoured, and must not
        // trap the caller in a loop.
        var scheduler = QuoteScheduler(noRepeatWindow: 20)
        for _ in 0..<10 {
            #expect(scheduler.next(from: pool(1))?.id == "q0")
        }
    }

    @Test func everyQuoteIsShownBeforeAnyRepeats() {
        // The shuffle-bag property: a full pass uses the whole pool.
        var scheduler = QuoteScheduler(noRepeatWindow: 0)
        let quotes = pool(12)
        var seen: [String] = []
        for _ in 0..<12 {
            seen.append(scheduler.next(from: quotes)!.id)
        }
        #expect(Set(seen).count == 12)
    }

    @Test func noRepeatWithinTheConfiguredWindow() {
        var scheduler = QuoteScheduler(noRepeatWindow: 10)
        let quotes = pool(40)
        var history: [String] = []
        for _ in 0..<200 {
            let id = scheduler.next(from: quotes)!.id
            #expect(!history.suffix(10).contains(id), "repeated \(id) within window")
            history.append(id)
        }
    }

    @Test func windowLargerThanPoolStillTerminates() {
        // Window exceeds what the pool can satisfy; must degrade, not deadlock.
        var scheduler = QuoteScheduler(noRepeatWindow: 50)
        let quotes = pool(3)
        for _ in 0..<30 {
            #expect(scheduler.next(from: quotes) != nil)
        }
    }

    @Test func selectionIsDeterministicForAGivenSeed() {
        var a = QuoteScheduler(seed: 99)
        var b = QuoteScheduler(seed: 99)
        let quotes = pool(25)
        for _ in 0..<50 {
            #expect(a.next(from: quotes)?.id == b.next(from: quotes)?.id)
        }
    }

    @Test func differentSeedsProduceDifferentOrders() {
        var a = QuoteScheduler(seed: 1)
        var b = QuoteScheduler(seed: 2)
        let quotes = pool(30)
        let orderA = (0..<20).map { _ in a.next(from: quotes)!.id }
        let orderB = (0..<20).map { _ in b.next(from: quotes)!.id }
        #expect(orderA != orderB)
    }

    @Test func poolChangingMidRotationIsHandled() {
        // Happens for real when the month rolls over or categories change.
        var scheduler = QuoteScheduler(noRepeatWindow: 5)
        let summer = pool(20)
        let winter = (0..<20).map {
            Quote(id: "w\($0)", text: "WINTER \($0)", attribution: "ANON",
                  categories: [.proverbs], rights: "traditional")
        }
        for _ in 0..<10 { _ = scheduler.next(from: summer) }
        for _ in 0..<10 {
            let picked = scheduler.next(from: winter)
            #expect(picked != nil)
            #expect(picked!.id.hasPrefix("w"), "picked a quote no longer in the pool")
        }
    }

    @Test func neverReturnsAQuoteOutsideThePool() {
        var scheduler = QuoteScheduler()
        let quotes = pool(15)
        let ids = Set(quotes.map(\.id))
        for _ in 0..<100 {
            #expect(ids.contains(scheduler.next(from: quotes)!.id))
        }
    }
}
