import CloudKit
import Foundation

/// The real store: one record, in one custom zone, under one deterministic ID,
/// in the user's private CloudKit database.
///
/// Two decisions the guide is firm about, both visible here:
///  * The active board has a **known record ID** rather than being found by
///    querying for the newest. That removes duplicate active records and the
///    query-before-update race entirely.
///  * A write that loses to a concurrent one is **merged, not overwritten**.
///    `CKError.serverRecordChanged` carries the server's copy; we resolve
///    against it with the same newest-wins rule used everywhere else and retry
///    once, so the newest user action survives.
public actor CloudBoardRepository: BoardRepository {

    public static let defaultContainerIdentifier = "iCloud.RapturePress.RaptureBoard"

    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID: CKRecordZone.ID
    private let recordID: CKRecord.ID
    private let deviceID: String
    private var zoneEnsured = false

    public init(
        containerIdentifier: String = CloudBoardRepository.defaultContainerIdentifier,
        deviceID: String = InstallIdentity.current()
    ) {
        let container = CKContainer(identifier: containerIdentifier)
        self.container = container
        self.database = container.privateCloudDatabase
        self.zoneID = CKRecordZone.ID(zoneName: BoardRecord.zoneName, ownerName: CKCurrentUserDefaultName)
        self.recordID = CKRecord.ID(recordName: BoardRecord.activeRecordName, zoneID: zoneID)
        self.deviceID = deviceID
    }

    // MARK: Account

    public func accountStatus() async -> SyncError? {
        do {
            return SyncError(accountStatus: try await container.accountStatus())
        } catch {
            return SyncError(mapping: error)
        }
    }

    /// Creates the custom zone if it isn't there yet. Cheap and idempotent, but
    /// only actually attempted once per launch.
    public func ensureZone() async throws {
        guard !zoneEnsured else { return }
        do {
            _ = try await database.modifyRecordZones(
                saving: [CKRecordZone(zoneID: zoneID)],
                deleting: []
            )
            zoneEnsured = true
        } catch let error as CKError where error.code == .serverRecordChanged {
            // Already exists — that's the outcome we wanted.
            zoneEnsured = true
        } catch {
            throw SyncError(mapping: error)
        }
    }

    // MARK: Change notifications

    /// Deterministic ID, so re-running this is idempotent rather than piling up
    /// duplicate subscriptions on the account.
    static let subscriptionID = "board-zone-changes"

    /// Ask CloudKit to notify this device when the board changes.
    ///
    /// Push is treated as a *hint*, never as payload truth: the notification
    /// carries no content, and the app always refetches the authoritative
    /// record. Delivery is not guaranteed, which is why foreground and periodic
    /// reconciliation still exist.
    public func ensureSubscription() async throws {
        try await ensureZone()
        let subscription = CKRecordZoneSubscription(
            zoneID: zoneID,
            subscriptionID: Self.subscriptionID
        )
        let notification = CKSubscription.NotificationInfo()
        // Silent: no banner, no sound — this is a data signal, not a message
        // for the person in the room.
        notification.shouldSendContentAvailable = true
        subscription.notificationInfo = notification

        do {
            _ = try await database.modifySubscriptions(saving: [subscription], deleting: [])
        } catch let error as CKError where error.code == .serverRejectedRequest {
            // Already registered — the desired end state.
            return
        } catch {
            throw SyncError(mapping: error)
        }
    }

    // MARK: Fetch

    public func fetchActiveBoard() async throws -> BoardRecord? {
        if let accountError = await accountStatus() { throw accountError }
        do {
            return Self.decode(try await database.record(for: recordID))
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            // Nothing has ever been sent. Not an error.
            return nil
        } catch let error as SyncError {
            throw error
        } catch {
            throw SyncError(mapping: error)
        }
    }

    // MARK: Save

    @discardableResult
    public func saveActiveBoard(
        content: String,
        pinBehavior: PinBehavior,
        ambientEnabled: Bool,
        ambientCategories: Set<QuoteCategory>,
        rotationSeconds: Int
    ) async throws -> BoardRecord {
        if let accountError = await accountStatus() { throw accountError }
        try await ensureZone()

        let existing = try? await database.record(for: recordID)
        var desired = BoardRecord(
            content: content,
            revision: BoardRecord.nextRevision(
                local: existing.flatMap { $0["revision"] as? Int64 } ?? 0,
                server: existing.flatMap { $0["revision"] as? Int64 }
            ),
            updatedAt: Date(),
            writerDeviceID: deviceID,
            pinBehavior: pinBehavior,
            ambientEnabled: ambientEnabled,
            ambientCategories: ambientCategories,
            rotationSeconds: rotationSeconds
        )
        // This call only has an opinion about the fields above; everything
        // else (schedule, tile colouring, sound) must survive unchanged
        // rather than fall back to BoardRecord's memberwise defaults, or
        // `.changedKeys` uploads those defaults as if they were deliberate.
        if let existingState = existing.flatMap(Self.decode) {
            desired.preserveFieldsNotOwnedByThisWrite(from: existingState)
        }

        do {
            return try await write(desired, onto: existing)
        } catch let error as CKError where error.code == .serverRecordChanged {
            return try await mergeAndRetry(desired, error: error)
        } catch let error as SyncError {
            throw error
        } catch {
            throw SyncError(mapping: error)
        }
    }

    @discardableResult
    public func clearActiveBoard() async throws -> BoardRecord {
        let existing = try await fetchActiveBoard()
        return try await saveActiveBoard(
            content: "",
            pinBehavior: existing?.pinBehavior ?? .defaultBehavior,
            ambientEnabled: existing?.ambientEnabled ?? true,
            ambientCategories: existing?.ambientCategories ?? [.books, .people, .proverbs],
            rotationSeconds: existing?.rotationSeconds ?? 15 * 60
        )
    }

    /// Write only the ambient settings fields.
    ///
    /// Content and `revision` are left untouched, which is the whole point:
    /// either device can change how the board behaves without appearing to
    /// author a new message and without disturbing newest-wins. `.changedKeys`
    /// means the untouched fields are not even sent.
    public func updateAmbientSettings(
        pinBehavior: PinBehavior,
        ambientEnabled: Bool,
        ambientCategories: Set<QuoteCategory>,
        rotationSeconds: Int,
        tileColorScheme: TileColorScheme,
        blankTileColor: TileColor?
    ) async throws {
        if let accountError = await accountStatus() { throw accountError }
        try await ensureZone()

        // No record yet means nothing has ever been sent; there is no board
        // whose settings could be changed.
        guard let ckRecord = try? await database.record(for: recordID) else { return }
        ckRecord["pinBehavior"] = pinBehavior.rawValue
        ckRecord["ambientEnabled"] = Int64(ambientEnabled ? 1 : 0)
        ckRecord["rotationSeconds"] = Int64(rotationSeconds)
        ckRecord["rotationMinutes"] = Int64(max(1, Int((Double(rotationSeconds) / 60).rounded(.up))))
        let sorted = ambientCategories.map(\.rawValue).sorted()
        ckRecord["ambientCategories"] = (try? JSONEncoder().encode(sorted))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        ckRecord["tileColorScheme"] = tileColorScheme.rawValue
        ckRecord["blankTileColor"] = blankTileColor?.rawValue

        do {
            _ = try await database.modifyRecords(
                saving: [ckRecord], deleting: [], savePolicy: .changedKeys
            )
        } catch {
            throw SyncError(mapping: error)
        }
    }

    /// Write only the schedule field.
    ///
    /// Content and `revision` are left untouched, for the same reason as
    /// `updateAmbientSettings`: either device can change what the schedule
    /// does without appearing to author a new message and without disturbing
    /// newest-wins.
    public func updateSchedule(_ schedule: Schedule) async throws {
        if let accountError = await accountStatus() { throw accountError }
        try await ensureZone()

        // Unlike `updateAmbientSettings`, "no record yet" is not a no-op
        // here: settings without a board are meaningless, but a schedule is
        // real user intent that would otherwise vanish silently — the caller
        // sees no throw, keeps its optimistic local copy, and the rule
        // appears saved when it was never written anywhere.
        guard let ckRecord = try? await database.record(for: recordID) else {
            throw SyncError.noBoardYet
        }
        // Refuse to upload "[]" over real rules — see
        // `Schedule.wouldSilentlyDiscardRulesIfWritten`.
        guard !schedule.wouldSilentlyDiscardRulesIfWritten else {
            throw SyncError.unknown("The schedule failed to encode; refusing to save so the existing rules aren't lost.")
        }
        ckRecord["schedule"] = schedule.encoded() as NSString

        do {
            _ = try await database.modifyRecords(
                saving: [ckRecord], deleting: [], savePolicy: .changedKeys
            )
        } catch {
            throw SyncError(mapping: error)
        }
    }

    // MARK: Status

    private var statusRecordID: CKRecord.ID {
        CKRecord.ID(recordName: BoardStatus.recordName, zoneID: zoneID)
    }

    public func fetchStatus() async throws -> BoardStatus? {
        do {
            let record = try await database.record(for: statusRecordID)
            return Self.decodeStatus(record)
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            // The TV has never reported. Not an error — it may simply be off.
            return nil
        } catch {
            throw SyncError(mapping: error)
        }
    }

    public func publishStatus(_ status: BoardStatus) async throws {
        try await ensureZone()
        let record = (try? await database.record(for: statusRecordID))
            ?? CKRecord(recordType: BoardStatus.recordType, recordID: statusRecordID)
        Self.encodeStatus(status, into: record)
        do {
            // Last writer wins outright: this is a live readout, not history,
            // so there is nothing to merge.
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        } catch {
            throw SyncError(mapping: error)
        }
    }

    static func encodeStatus(_ status: BoardStatus, into record: CKRecord) {
        record["displayedText"] = status.displayedText
        record["isPinned"] = Int64(status.isPinned ? 1 : 0)
        record["pinExpiresAt"] = status.pinExpiresAt
        record["lastRotationAt"] = status.lastRotationAt
        record["nextRotationAt"] = status.nextRotationAt
        record["ambientEnabled"] = Int64(status.ambientEnabled ? 1 : 0)
        record["updatedAt"] = status.updatedAt
    }

    static func decodeStatus(_ record: CKRecord) -> BoardStatus? {
        guard let updatedAt = record["updatedAt"] as? Date ?? record.modificationDate else { return nil }
        return BoardStatus(
            displayedText: record["displayedText"] as? String ?? "",
            isPinned: (record["isPinned"] as? Int64 ?? 0) != 0,
            pinExpiresAt: record["pinExpiresAt"] as? Date,
            lastRotationAt: record["lastRotationAt"] as? Date,
            nextRotationAt: record["nextRotationAt"] as? Date,
            ambientEnabled: (record["ambientEnabled"] as? Int64 ?? 1) != 0,
            updatedAt: updatedAt
        )
    }

    private func write(_ record: BoardRecord, onto existing: CKRecord?) async throws -> BoardRecord {
        // Refuse to upload "[]" over real rules — see
        // `Schedule.wouldSilentlyDiscardRulesIfWritten`. Every write of a
        // full `BoardRecord` (a send, a clear, a conflict merge) goes
        // through here, so this one guard covers all of them.
        guard !record.schedule.wouldSilentlyDiscardRulesIfWritten else {
            throw SyncError.unknown("The schedule failed to encode; refusing to save so the existing rules aren't lost.")
        }
        let ckRecord = existing ?? CKRecord(recordType: BoardRecord.recordType, recordID: recordID)
        Self.encode(record, into: ckRecord)
        // .changedKeys so a write only claims the fields it actually touched.
        let result = try await database.modifyRecords(
            saving: [ckRecord],
            deleting: [],
            savePolicy: .changedKeys
        )
        for (_, outcome) in result.saveResults {
            if case .failure(let error) = outcome { throw error }
        }
        return record
    }

    /// Someone else wrote first. Resolve against their copy and try once more —
    /// whichever action is genuinely newer ends up on the board.
    private func mergeAndRetry(_ desired: BoardRecord, error: CKError) async throws -> BoardRecord {
        guard
            let serverRecord = error.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord,
            let serverState = Self.decode(serverRecord)
        else {
            throw SyncError(mapping: error)
        }

        // Our write is a deliberate user action, so it must outrank whatever
        // arrived in the meantime — but only by exactly one revision, keeping
        // the sequence honest.
        var merged = desired
        // `desired` preserved fields from whatever was on the server *before*
        // this conflict; `serverState` is what actually won the race, so it
        // is the freshest truth for the fields this write does not own.
        merged.preserveFieldsNotOwnedByThisWrite(from: serverState)
        merged.revision = BoardRecord.nextRevision(local: desired.revision, server: serverState.revision)
        merged.updatedAt = Date()

        let winner = BoardRecord.resolve(merged, serverState)
        guard winner != serverState else { return serverState }

        do {
            return try await write(winner, onto: serverRecord)
        } catch {
            throw SyncError(mapping: error)
        }
    }

    // MARK: CKRecord mapping

    static func encode(_ record: BoardRecord, into ckRecord: CKRecord) {
        ckRecord["content"] = record.content
        ckRecord["revision"] = record.revision
        ckRecord["updatedAt"] = record.updatedAt
        ckRecord["writerDeviceID"] = record.writerDeviceID
        ckRecord["formatVersion"] = record.formatVersion
        ckRecord["pinBehavior"] = record.pinBehavior.rawValue
        ckRecord["ambientEnabled"] = Int64(record.ambientEnabled ? 1 : 0)
        ckRecord["ambientCategories"] = record.encodedCategories
        ckRecord["rotationSeconds"] = Int64(record.rotationSeconds)
        // Written for builds that predate rotationSeconds; harmless otherwise.
        ckRecord["rotationMinutes"] = Int64(record.rotationMinutes)
        if let soundEnabled = record.soundEnabled {
            ckRecord["soundEnabled"] = Int64(soundEnabled ? 1 : 0)
        }
        ckRecord["tileColorScheme"] = record.tileColorScheme.rawValue
        ckRecord["blankTileColor"] = record.blankTileColor?.rawValue
        ckRecord["schedule"] = record.encodedSchedule as NSString
    }

    static func decode(_ ckRecord: CKRecord) -> BoardRecord? {
        guard let content = ckRecord["content"] as? String else { return nil }
        return BoardRecord(
            content: content,
            revision: ckRecord["revision"] as? Int64 ?? 0,
            updatedAt: ckRecord["updatedAt"] as? Date
                ?? ckRecord.modificationDate
                ?? Date(timeIntervalSince1970: 0),
            writerDeviceID: ckRecord["writerDeviceID"] as? String ?? "unknown",
            formatVersion: ckRecord["formatVersion"] as? Int64 ?? CachedBoardState.currentFormatVersion,
            pinBehavior: (ckRecord["pinBehavior"] as? String).flatMap(PinBehavior.init(rawValue:)) ?? .defaultBehavior,
            ambientEnabled: (ckRecord["ambientEnabled"] as? Int64 ?? 1) != 0,
            ambientCategories: BoardRecord.decodeCategories(ckRecord["ambientCategories"] as? String),
            // Prefer seconds; fall back to a legacy minutes-only record.
            rotationSeconds: (ckRecord["rotationSeconds"] as? Int64).map(Int.init)
                ?? Int(ckRecord["rotationMinutes"] as? Int64 ?? 15) * 60,
            soundEnabled: (ckRecord["soundEnabled"] as? Int64).map { $0 != 0 },
            tileColorScheme: (ckRecord["tileColorScheme"] as? String)
                .flatMap(TileColorScheme.init(rawValue:)) ?? .charcoal,
            blankTileColor: (ckRecord["blankTileColor"] as? String).flatMap(TileColor.init(rawValue:)),
            schedule: Schedule.decode(ckRecord["schedule"] as? String)
        )
    }
}
