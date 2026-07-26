import Foundation

/// Everything either app needs from the backing store. The composer and the TV
/// are written against this rather than CloudKit directly, so both can run —
/// and be demonstrated — without an account.
public protocol BoardRepository: Sendable {
    /// Whether the account backing this repository is usable right now.
    func accountStatus() async -> SyncError?
    /// The current board, or nil when nothing has ever been sent.
    func fetchActiveBoard() async throws -> BoardRecord?
    /// Publish new board content, carrying the ambient settings alongside it.
    /// Returns the record as it ended up after any conflict resolution.
    @discardableResult
    func saveActiveBoard(
        content: String,
        pinBehavior: PinBehavior,
        ambientEnabled: Bool,
        ambientCategories: Set<QuoteCategory>,
        rotationSeconds: Int
    ) async throws -> BoardRecord
    /// Clear the board back to ambient rotation.
    @discardableResult
    func clearActiveBoard() async throws -> BoardRecord
    /// Change ambient settings without touching the board's content or
    /// revision, so either device can adjust them without competing for
    /// authorship of what's displayed.
    func updateAmbientSettings(
        pinBehavior: PinBehavior,
        ambientEnabled: Bool,
        ambientCategories: Set<QuoteCategory>,
        rotationSeconds: Int,
        tileColorScheme: TileColorScheme,
        blankTileColor: TileColor?
    ) async throws
    /// Replace the schedule wholesale, leaving content and ambient settings
    /// untouched — the list screen and editor always work with the full set
    /// of rules rather than one at a time.
    func updateSchedule(_ schedule: Schedule) async throws
    /// What the TV is currently showing, if it has reported recently.
    func fetchStatus() async throws -> BoardStatus?
    /// Publish what this device is showing. Called by the TV only.
    func publishStatus(_ status: BoardStatus) async throws
}

/// Development and preview stand-in. Keeps the record in memory and can be told
/// to fail, so every state in the UI is reachable without a network.
public actor InMemoryBoardRepository: BoardRepository {

    private var record: BoardRecord?
    private let deviceID: String
    private var latency: Duration
    private var nextError: SyncError?
    private var accountError: SyncError?

    public init(
        record: BoardRecord? = nil,
        deviceID: String = "in-memory-device",
        latency: Duration = .milliseconds(400)
    ) {
        self.record = record
        self.deviceID = deviceID
        self.latency = latency
    }

    public func accountStatus() async -> SyncError? { accountError }

    public func fetchActiveBoard() async throws -> BoardRecord? {
        try await Task.sleep(for: latency)
        if let error = takeError() { throw error }
        return record
    }

    @discardableResult
    public func saveActiveBoard(
        content: String,
        pinBehavior: PinBehavior,
        ambientEnabled: Bool,
        ambientCategories: Set<QuoteCategory>,
        rotationSeconds: Int
    ) async throws -> BoardRecord {
        try await Task.sleep(for: latency)
        if let error = takeError() { throw error }
        let updated = BoardRecord(
            content: content,
            revision: BoardRecord.nextRevision(local: record?.revision ?? 0, server: record?.revision),
            updatedAt: Date(),
            writerDeviceID: deviceID,
            pinBehavior: pinBehavior,
            ambientEnabled: ambientEnabled,
            ambientCategories: ambientCategories,
            rotationSeconds: rotationSeconds
        )
        record = updated
        return updated
    }

    @discardableResult
    public func clearActiveBoard() async throws -> BoardRecord {
        try await saveActiveBoard(
            content: "",
            pinBehavior: record?.pinBehavior ?? .defaultBehavior,
            ambientEnabled: record?.ambientEnabled ?? true,
            ambientCategories: record?.ambientCategories ?? [.books, .people, .proverbs],
            rotationSeconds: record?.rotationSeconds ?? 15 * 60
        )
    }

    public func updateAmbientSettings(
        pinBehavior: PinBehavior,
        ambientEnabled: Bool,
        ambientCategories: Set<QuoteCategory>,
        rotationSeconds: Int,
        tileColorScheme: TileColorScheme,
        blankTileColor: TileColor?
    ) async throws {
        guard var record else { return }
        record.tileColorScheme = tileColorScheme
        record.blankTileColor = blankTileColor
        record.pinBehavior = pinBehavior
        record.ambientEnabled = ambientEnabled
        record.ambientCategories = ambientCategories
        record.rotationSeconds = rotationSeconds
        self.record = record
    }

    public func updateSchedule(_ schedule: Schedule) async throws {
        guard var record else { return }
        record.schedule = schedule
        self.record = record
    }

    private var status: BoardStatus?

    public func fetchStatus() async throws -> BoardStatus? { status }

    public func publishStatus(_ status: BoardStatus) async throws { self.status = status }

    private func takeError() -> SyncError? {
        defer { nextError = nil }
        return nextError
    }

    // MARK: Test and preview controls

    public func setNextError(_ error: SyncError?) { nextError = error }
    public func setAccountError(_ error: SyncError?) { accountError = error }
    public func setLatency(_ value: Duration) { latency = value }
    public func currentRecord() -> BoardRecord? { record }
}
