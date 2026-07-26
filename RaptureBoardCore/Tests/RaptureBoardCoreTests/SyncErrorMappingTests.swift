import CloudKit
import Testing
@testable import RaptureBoardCore

struct SyncErrorMappingTests {

    @Test func accountStatusAvailableProducesNoError() {
        #expect(SyncError(accountStatus: .available) == nil)
    }

    @Test func accountStatusNoAccountMapsToNoAccount() {
        #expect(SyncError(accountStatus: .noAccount) == .noAccount)
    }

    @Test func accountStatusRestrictedMapsToRestricted() {
        #expect(SyncError(accountStatus: .restricted) == .restricted)
    }

    @Test func accountStatusIndeterminateMapsToTemporarilyUnavailable() {
        #expect(SyncError(accountStatus: .couldNotDetermine) == .accountTemporarilyUnavailable)
        #expect(SyncError(accountStatus: .temporarilyUnavailable) == .accountTemporarilyUnavailable)
    }

    @Test func ckErrorCodesMapToExplicitCases() {
        #expect(SyncError(mapping: CKError(.notAuthenticated)) == .noAccount)
        #expect(SyncError(mapping: CKError(.networkUnavailable)) == .networkUnavailable)
        #expect(SyncError(mapping: CKError(.networkFailure)) == .networkUnavailable)
        #expect(SyncError(mapping: CKError(.serviceUnavailable)) == .serviceUnavailable)
        #expect(SyncError(mapping: CKError(.requestRateLimited)) == .serviceUnavailable)
        #expect(SyncError(mapping: CKError(.quotaExceeded)) == .quotaExceeded)
        #expect(SyncError(mapping: CKError(.accountTemporarilyUnavailable)) == .accountTemporarilyUnavailable)
    }

    @Test func unmappedErrorsBecomeUnknownWithDetail() {
        struct Oops: Error {}
        if case .unknown = SyncError(mapping: Oops()) {
        } else {
            Issue.record("Expected .unknown for an unrecognized error")
        }
    }

    @Test func everyErrorHasNonEmptyUserGuidance() {
        let all: [SyncError] = [
            .noAccount, .restricted, .accountTemporarilyUnavailable,
            .networkUnavailable, .serviceUnavailable, .quotaExceeded,
            .noBoardYet, .unknown("detail"),
        ]
        for error in all {
            #expect(!error.userGuidance.isEmpty)
        }
    }

    /// A schedule write with no board record yet must surface as a distinct,
    /// meaningful error rather than being swallowed — see
    /// `CloudBoardRepository.updateSchedule`.
    @Test func noBoardYetIsDistinctFromEveryOtherCase() {
        let others: [SyncError] = [
            .noAccount, .restricted, .accountTemporarilyUnavailable,
            .networkUnavailable, .serviceUnavailable, .quotaExceeded,
            .unknown("detail"),
        ]
        #expect(!others.contains(.noBoardYet))
    }
}
