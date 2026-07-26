import Foundation
import Testing
@testable import RaptureBoardCore

struct ScreenCarePolicyTests {

    let policy = ScreenCarePolicy(
        dimAfter: 600,
        dimRampDuration: 60,
        dimmedBrightness: 0.8,
        driftPeriod: 240,
        driftAmplitude: 0.02
    )
    let epoch = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func fullBrightnessBeforeIdleThreshold() {
        #expect(policy.brightness(lastContentChange: epoch, now: epoch) == 1.0)
        #expect(policy.brightness(lastContentChange: epoch, now: epoch.addingTimeInterval(599)) == 1.0)
    }

    @Test func dimsToConfiguredLevelAfterRamp() {
        let after = policy.brightness(
            lastContentChange: epoch,
            now: epoch.addingTimeInterval(600 + 60)
        )
        #expect(after == 0.8)
        let muchLater = policy.brightness(
            lastContentChange: epoch,
            now: epoch.addingTimeInterval(3600 * 5)
        )
        #expect(muchLater == 0.8)
    }

    @Test func rampIsMonotonicAndBounded() {
        var previous = 1.0
        for second in stride(from: 600.0, through: 660.0, by: 5.0) {
            let value = policy.brightness(lastContentChange: epoch, now: epoch.addingTimeInterval(second))
            #expect(value <= previous)
            #expect(value >= 0.8)
            #expect(value <= 1.0)
            previous = value
        }
    }

    @Test func contentChangeRestoresFullBrightness() {
        // A newer content change means the elapsed clock restarts.
        let recentChange = epoch.addingTimeInterval(10_000)
        let value = policy.brightness(lastContentChange: recentChange, now: recentChange.addingTimeInterval(30))
        #expect(value == 1.0)
    }

    @Test func driftStaysWithinAmplitude() {
        for second in stride(from: 0.0, through: 1000.0, by: 7.0) {
            let drift = policy.luminanceDrift(now: epoch.addingTimeInterval(second))
            #expect(abs(drift) <= 0.02 + .ulpOfOne)
        }
    }

    @Test func driftCyclesWithConfiguredPeriod() {
        let a = policy.luminanceDrift(now: epoch)
        let b = policy.luminanceDrift(now: epoch.addingTimeInterval(240))
        #expect(abs(a - b) < 1e-9)
        // And it actually moves within a cycle.
        let mid = policy.luminanceDrift(now: epoch.addingTimeInterval(60))
        #expect(abs(mid - a) > 0.001)
    }

    @Test func driftIsDeterministic() {
        let t = epoch.addingTimeInterval(123.456)
        #expect(policy.luminanceDrift(now: t) == policy.luminanceDrift(now: t))
    }
}

/// Pixel shifting is the strongest mitigation an app can apply: a tile edge
/// that never lands on the same pixel twice cannot burn in.
struct PixelShiftTests {

    let policy = ScreenCarePolicy(shiftRadius: 12, shiftPeriod: 420)
    let epoch = Date(timeIntervalSinceReferenceDate: 2_000_000)

    @Test func offsetStaysWithinTheConfiguredRadius() {
        for second in stride(from: 0.0, through: 900.0, by: 3.0) {
            let offset = policy.shiftOffset(now: epoch.addingTimeInterval(second))
            #expect(abs(offset.x) <= 12 + 1e-6)
            #expect(abs(offset.y) <= 12 + 1e-6)
        }
    }

    @Test func theBoardActuallyMoves() {
        let a = policy.shiftOffset(now: epoch)
        let b = policy.shiftOffset(now: epoch.addingTimeInterval(105))
        #expect(abs(a.x - b.x) > 1)
    }

    @Test func offsetIsDeterministic() {
        let t = epoch.addingTimeInterval(37.5)
        let a = policy.shiftOffset(now: t)
        let b = policy.shiftOffset(now: t)
        #expect(a.x == b.x && a.y == b.y)
    }

    @Test func horizontalAndVerticalTravelAreNotInLockstep() {
        // A plain circle would return every pixel to the same place each cycle.
        var matched = 0
        for second in stride(from: 0.0, through: 420.0, by: 7.0) {
            let o = policy.shiftOffset(now: epoch.addingTimeInterval(second))
            if abs(abs(o.x) - abs(o.y)) < 0.01 { matched += 1 }
        }
        #expect(matched < 8, "x and y move together too often")
    }

    @Test func shiftRadiusExceedsATileGapSoEdgesLandOnNewPixels() {
        // A shift smaller than the gap between tiles would never move an edge
        // off the pixels it already occupies.
        #expect(ScreenCarePolicy.standard.shiftRadius >= 8)
    }
}
