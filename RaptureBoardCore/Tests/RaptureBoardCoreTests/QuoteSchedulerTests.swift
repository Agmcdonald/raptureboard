import Foundation
import Testing
@testable import RaptureBoardCore

struct PinBehaviorTests {

    @Test func roundTripsThroughWireForm() {
        for behavior in PinBehavior.choices {
            #expect(PinBehavior(rawValue: behavior.rawValue) == behavior)
        }
    }

    @Test func legacyHoursFormStillDecodes() {
        // Records written before minute-level pins must keep working.
        #expect(PinBehavior(rawValue: "hours-4") == .minutes(240))
        #expect(PinBehavior(rawValue: "hours-1") == .minutes(60))
    }

    @Test func rejectsMalformedWireForms() {
        for raw in ["", "hours-", "hours-0", "minutes-", "minutes-0", "minutes-abc", "nonsense", "hours--1"] {
            #expect(PinBehavior(rawValue: raw) == nil, "accepted '\(raw)'")
        }
    }

    @Test func offersShortAndLongDurations() {
        // The point of the change: short pins are reachable, not just hours.
        #expect(PinBehavior.choices.contains(.minutes(1)))
        #expect(PinBehavior.choices.contains(.minutes(30)))
        #expect(PinBehavior.choices.contains(.forever))
    }

    /// A forever-pin suppresses every scheduled transition for as long as it
    /// lasts, so the default must expire on its own.
    @Test func theDefaultPinExpiresSoTheScheduleSurvivesIt() {
        #expect(PinBehavior.defaultBehavior != .forever)
        #expect(PinBehavior.defaultBehavior.duration != nil)
    }

    @Test func displayNamesReadNaturally() {
        #expect(PinBehavior.minutes(1).displayName == "For 1 minute")
        #expect(PinBehavior.minutes(30).displayName == "For 30 minutes")
        #expect(PinBehavior.minutes(60).displayName == "For 1 hour")
        #expect(PinBehavior.minutes(120).displayName == "For 2 hours")
    }

    @Test func pinExpiryReflectsTheBehaviour() {
        let policy = AmbientPolicy(rotationInterval: 900)
        let pinned = Date(timeIntervalSinceReferenceDate: 1000)
        #expect(policy.pinExpiry(pinnedAt: pinned, behavior: .forever) == nil)
        #expect(policy.pinExpiry(pinnedAt: pinned, behavior: .minutes(5)) == pinned.addingTimeInterval(300))
        #expect(policy.pinExpiry(pinnedAt: pinned, behavior: .untilNextRotation) == pinned.addingTimeInterval(900))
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
