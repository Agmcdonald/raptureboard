import CloudKit
import Foundation

extension SyncError {
    /// Maps a thrown error (usually a `CKError`) to an explicit sync error state.
    public init(mapping error: Error) {
        guard let ckError = error as? CKError else {
            self = .unknown(error.localizedDescription)
            return
        }
        switch ckError.code {
        case .notAuthenticated:
            self = .noAccount
        case .accountTemporarilyUnavailable:
            self = .accountTemporarilyUnavailable
        case .networkUnavailable, .networkFailure:
            self = .networkUnavailable
        case .serviceUnavailable, .requestRateLimited, .zoneBusy:
            self = .serviceUnavailable
        case .quotaExceeded:
            self = .quotaExceeded
        default:
            self = .unknown(ckError.localizedDescription)
        }
    }

    /// Maps a CloudKit account status to an error, or nil when the account is usable.
    public init?(accountStatus: CKAccountStatus) {
        switch accountStatus {
        case .available:
            return nil
        case .noAccount:
            self = .noAccount
        case .restricted:
            self = .restricted
        case .couldNotDetermine, .temporarilyUnavailable:
            self = .accountTemporarilyUnavailable
        @unknown default:
            self = .unknown("Unrecognized iCloud account status")
        }
    }
}
