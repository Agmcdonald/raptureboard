import Foundation
import RaptureBoardCore

/// Where a sent message goes. The composer is built against this rather than
/// CloudKit directly, so the UI is complete and testable before any sync
/// exists — Milestone 9 supplies the CloudKit implementation without the
/// composer changing.
protocol MessageRepository: Sendable {
    /// Publish `text` as the current board.
    func save(text: String, pinBehavior: PinBehavior) async throws
    /// Clear the board back to ambient rotation.
    func clear() async throws
    /// Whether the account backing this repository is usable.
    func accountStatus() async -> SyncError?
}

/// Development stand-in. Keeps the last message in memory and can be told to
/// fail, so every send state in the UI is reachable without a network.
actor InMemoryMessageRepository: MessageRepository {

    private(set) var currentText: String?
    private(set) var pinBehavior: PinBehavior = .forever

    /// Simulated latency so the saving state is actually visible.
    var latency: Duration = .milliseconds(600)
    /// When set, the next save fails with this error.
    var nextError: SyncError?
    var accountError: SyncError?

    func save(text: String, pinBehavior: PinBehavior) async throws {
        try await Task.sleep(for: latency)
        if let nextError {
            self.nextError = nil
            throw nextError
        }
        currentText = text
        self.pinBehavior = pinBehavior
    }

    func clear() async throws {
        try await Task.sleep(for: latency)
        if let nextError {
            self.nextError = nil
            throw nextError
        }
        currentText = nil
    }

    func accountStatus() async -> SyncError? { accountError }

    func setNextError(_ error: SyncError?) { nextError = error }
    func setAccountError(_ error: SyncError?) { accountError = error }
}
