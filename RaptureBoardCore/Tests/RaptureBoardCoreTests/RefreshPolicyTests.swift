import Foundation
import Testing
@testable import RaptureBoardCore

struct RefreshPolicyTests {

    let policy = RefreshPolicy(debounceInterval: 2, activeReconcileInterval: 20)
    let now = Date(timeIntervalSinceReferenceDate: 900_000)

    @Test func firstNotificationAlwaysFetches() {
        #expect(policy.shouldFetchForNotification(lastFetch: nil, now: now))
    }

    @Test func duplicateNotificationsCollapseIntoOneFetch() {
        // CloudKit can deliver the same change twice; replaying the transition
        // would look like a glitch.
        let justFetched = now.addingTimeInterval(-0.5)
        #expect(!policy.shouldFetchForNotification(lastFetch: justFetched, now: now))
    }

    @Test func notificationAfterTheDebounceWindowFetches() {
        let older = now.addingTimeInterval(-2.5)
        #expect(policy.shouldFetchForNotification(lastFetch: older, now: now))
    }

    @Test func reconcileWaitsForItsInterval() {
        #expect(!policy.shouldReconcile(lastFetch: now.addingTimeInterval(-19), now: now))
        #expect(policy.shouldReconcile(lastFetch: now.addingTimeInterval(-21), now: now))
    }

    @Test func reconcileRunsWhenNothingHasEverBeenFetched() {
        #expect(policy.shouldReconcile(lastFetch: nil, now: now))
    }

    @Test func aRecentPushSuppressesTheRedundantReconcile() {
        // The safety net should not double-fetch right after a push already did.
        let pushFetch = now.addingTimeInterval(-3)
        #expect(!policy.shouldReconcile(lastFetch: pushFetch, now: now))
    }

    @Test func debounceIsShorterThanReconcile() {
        // Otherwise the safety net would fire before duplicates settle.
        #expect(RefreshPolicy.standard.debounceInterval < RefreshPolicy.standard.activeReconcileInterval)
    }
}
