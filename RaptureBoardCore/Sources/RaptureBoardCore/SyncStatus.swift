import Foundation

/// High-level synchronization state shared by the iOS composer and the tvOS display.
public enum SyncStatus: Equatable, Sendable {
    case idle
    case syncing
    case synced(at: Date)
    case failed(SyncError)
}

/// Explicit, user-explainable error states for CloudKit availability and sync.
///
/// The MVP requires the iPhone and Apple TV to be signed into the same Apple
/// Account (see ADR-001). Each case maps to specific guidance shown in the UI.
public enum SyncError: Error, Equatable, Sendable {
    /// No iCloud account is signed in on this device.
    case noAccount
    /// iCloud is restricted (parental controls / MDM).
    case restricted
    /// iCloud could not determine account state; retry later.
    case accountTemporarilyUnavailable
    /// The network is unreachable.
    case networkUnavailable
    /// CloudKit itself is unavailable or throttling; retry with backoff.
    case serviceUnavailable
    /// The user's iCloud storage quota is exhausted.
    case quotaExceeded
    /// A schedule (or other board-dependent write) was attempted before any
    /// message has ever been sent, so there is no board record to attach it
    /// to. Distinct from every other case so a caller can tell "nothing to
    /// write to yet" apart from a real sync failure.
    case noBoardYet
    /// Anything not yet mapped explicitly.
    case unknown(String)

    /// Two or three words for a diagnostics row, where space is tight and the
    /// full guidance would crowd out the thing being diagnosed.
    public var shortReason: String {
        switch self {
        case .noAccount: return "not signed in"
        case .restricted: return "restricted"
        case .accountTemporarilyUnavailable: return "iCloud unavailable"
        case .networkUnavailable: return "offline"
        case .serviceUnavailable: return "iCloud busy"
        case .quotaExceeded: return "storage full"
        case .noBoardYet: return "no board yet"
        case .unknown: return "push unavailable"
        }
    }

    /// Short, honest, user-facing description used by both platforms.
    public var userGuidance: String {
        switch self {
        case .noAccount:
            return "Sign in to iCloud in Settings. RaptureBoard syncs through your iCloud account."
        case .restricted:
            return "iCloud access is restricted on this device."
        case .accountTemporarilyUnavailable:
            return "iCloud isn't ready yet. Try again in a moment."
        case .networkUnavailable:
            return "No network connection. The board will sync when you're back online."
        case .serviceUnavailable:
            return "iCloud is temporarily unavailable. The board will retry."
        case .quotaExceeded:
            return "Your iCloud storage is full."
        case .noBoardYet:
            return "Send a message from this phone at least once before adding a schedule — there's no board in iCloud yet."
        case .unknown(let detail):
            return "Something went wrong syncing with iCloud: \(detail)"
        }
    }
}
