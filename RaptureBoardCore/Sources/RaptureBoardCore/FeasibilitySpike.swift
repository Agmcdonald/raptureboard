import CloudKit
import Foundation

/// Milestone 0 feasibility spike: proves both devices can round-trip a test
/// record through the shared CloudKit container while signed into the same
/// Apple Account. Deleted once real sync (Milestone 9) lands.
///
/// Uses a deterministic record ID in the default zone on purpose — the real
/// board record moves to a custom zone (`BoardZone`) in Milestone 9.
public actor FeasibilitySpikeClient {

    public static let containerIdentifier = "iCloud.RapturePress.RaptureBoard"
    static let recordType = "SpikeNote"
    static let recordName = "spike-note"

    private let database: CKDatabase
    private let container: CKContainer

    public init(containerIdentifier: String = FeasibilitySpikeClient.containerIdentifier) {
        let container = CKContainer(identifier: containerIdentifier)
        self.container = container
        self.database = container.privateCloudDatabase
    }

    /// Explicit account check before any database call.
    public func checkAccount() async -> SyncError? {
        do {
            let status = try await container.accountStatus()
            return SyncError(accountStatus: status)
        } catch {
            return SyncError(mapping: error)
        }
    }

    /// Writes `text` to the deterministic spike record, overwriting any prior value.
    public func write(_ text: String) async throws {
        if let accountError = await checkAccount() { throw accountError }
        do {
            let recordID = CKRecord.ID(recordName: Self.recordName)
            let record: CKRecord
            if let existing = try? await database.record(for: recordID) {
                record = existing
            } else {
                record = CKRecord(recordType: Self.recordType, recordID: recordID)
            }
            record["text"] = text
            record["writtenAt"] = Date()
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
        } catch let error as SyncError {
            throw error
        } catch {
            throw SyncError(mapping: error)
        }
    }

    /// Reads the spike record back, or nil when no device has written it yet.
    public func read() async throws -> String? {
        if let accountError = await checkAccount() { throw accountError }
        do {
            let record = try await database.record(for: CKRecord.ID(recordName: Self.recordName))
            return record["text"] as? String
        } catch let ckError as CKError where ckError.code == .unknownItem {
            return nil
        } catch let error as SyncError {
            throw error
        } catch {
            throw SyncError(mapping: error)
        }
    }
}
