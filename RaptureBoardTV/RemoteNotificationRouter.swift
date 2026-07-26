import CloudKit
import Foundation
import UIKit

/// Receives CloudKit's silent change notifications and turns them into a
/// request to refetch.
///
/// The notification is deliberately treated as a **hint with no payload
/// value** — it says "something changed", and the app goes and reads the
/// authoritative record. Trusting push contents, or relying on push arriving at
/// all, is how boards end up stale or wrong.
final class RemoteNotificationRouter: NSObject, UIApplicationDelegate {

    /// Set by the board scene once it exists.
    @MainActor static var onChange: (() async -> Void)?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Only act on notifications that are actually ours.
        guard
            let info = userInfo as? [String: NSObject],
            let notification = CKNotification(fromRemoteNotificationDictionary: info),
            notification.subscriptionID == CloudBoardRepositorySubscriptionID
        else {
            completionHandler(.noData)
            return
        }
        Task { @MainActor in
            await Self.onChange?()
            completionHandler(.newData)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Not fatal: updates simply arrive on the reconcile interval instead of
        // instantly. The board never depends on push to be correct.
    }
}

/// Mirrors `CloudBoardRepository.subscriptionID`, which is internal to the
/// package.
let CloudBoardRepositorySubscriptionID = "board-zone-changes"
