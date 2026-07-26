import Foundation

/// A random per-install identifier used only for debugging which device wrote
/// a record. Never a hardware serial or anything that identifies the person.
public enum InstallIdentity {
    static let storageKey = "installIdentifier"

    public static func current(defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: storageKey) { return existing }
        let fresh = UUID().uuidString
        defaults.set(fresh, forKey: storageKey)
        return fresh
    }
}

/// The authoritative board state as it lives in CloudKit: one record, in one
/// custom zone, under one deterministic ID. Content and ambient settings
/// travel together so the TV and the phone never disagree about either.
///
/// Kept free of CloudKit types so the merge rules can be tested without a
/// network or an iCloud account.
public struct BoardRecord: Equatable, Sendable {

    public static let recordType = "Board"
    public static let zoneName = "BoardZone"
    /// A known ID rather than "query for the newest": no duplicate active
    /// records, and no query-before-update race.
    public static let activeRecordName = "active-board"

    public var content: String
    public var revision: Int64
    public var updatedAt: Date
    public var writerDeviceID: String
    public var formatVersion: Int64

    // Ambient settings ride along with the board content.
    public var pinBehavior: PinBehavior
    public var ambientEnabled: Bool
    public var ambientCategories: Set<QuoteCategory>
    /// Rotation interval in **seconds**. Sub-minute intervals are genuinely
    /// useful (mostly for testing, but 30s is a legitimate choice), which whole
    /// minutes cannot express. `rotationMinutes` is still written for any build
    /// that predates this field.
    public var rotationSeconds: Int
    public var soundEnabled: Bool?
    /// How tiles are coloured, and optionally a fixed colour for the blank
    /// tiles around a message. Synced so the phone and TV agree.
    public var tileColorScheme: TileColorScheme
    public var blankTileColor: TileColor?
    /// Transition points for the board. Empty means the board behaves exactly
    /// as it did before scheduling existed.
    public var schedule: Schedule

    /// Legacy view of the interval, rounded up so an old build never rotates
    /// faster than intended.
    public var rotationMinutes: Int {
        max(1, Int((Double(rotationSeconds) / 60).rounded(.up)))
    }

    public init(
        content: String,
        revision: Int64,
        updatedAt: Date,
        writerDeviceID: String,
        formatVersion: Int64 = CachedBoardState.currentFormatVersion,
        pinBehavior: PinBehavior = .defaultBehavior,
        ambientEnabled: Bool = true,
        ambientCategories: Set<QuoteCategory> = [.books, .people, .proverbs],
        rotationSeconds: Int = 15 * 60,
        soundEnabled: Bool? = nil,
        tileColorScheme: TileColorScheme = .charcoal,
        blankTileColor: TileColor? = nil,
        schedule: Schedule = .empty
    ) {
        self.content = content
        self.revision = revision
        self.updatedAt = updatedAt
        self.writerDeviceID = writerDeviceID
        self.formatVersion = formatVersion
        self.pinBehavior = pinBehavior
        self.ambientEnabled = ambientEnabled
        self.ambientCategories = ambientCategories
        self.rotationSeconds = rotationSeconds
        self.soundEnabled = soundEnabled
        self.tileColorScheme = tileColorScheme
        self.blankTileColor = blankTileColor
        self.schedule = schedule
    }

    /// Categories are stored as a JSON array string so the field stays a simple
    /// scalar in the CloudKit schema.
    public var encodedCategories: String {
        let sorted = ambientCategories.map(\.rawValue).sorted()
        guard let data = try? JSONEncoder().encode(sorted) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    /// Stored as a JSON array string so the field stays a simple scalar,
    /// matching `encodedCategories`.
    public var encodedSchedule: String { schedule.encoded() }

    public static func decodeCategories(_ raw: String?) -> Set<QuoteCategory> {
        guard
            let raw,
            let data = raw.data(using: .utf8),
            let values = try? JSONDecoder().decode([String].self, from: data)
        else { return [.books, .people, .proverbs] }
        return Set(values.compactMap(QuoteCategory.init(rawValue:)))
    }

    /// The revision a new local write should carry so it beats anything already
    /// on the server.
    public static func nextRevision(local: Int64, server: Int64?) -> Int64 {
        max(local, server ?? 0) + 1
    }

    /// Carries forward every field this write does not own from `existing`.
    ///
    /// A call like sending a message only has an opinion about a handful of
    /// fields (content, pin behaviour, ambient settings, rotation); the rest
    /// come from `BoardRecord`'s memberwise defaults unless something
    /// explicitly restates them. Because CloudKit writes use `.changedKeys`,
    /// assigning a default is indistinguishable from a deliberate change —
    /// it uploads and wins. This is the mechanism that already reset
    /// `tileColorScheme`/`blankTileColor` on every send before scheduling
    /// existed, and would silently wipe `schedule` too. Call this on the
    /// record about to be written, before it goes anywhere near CloudKit, so
    /// the next field added here does not reintroduce the bug.
    public mutating func preserveFieldsNotOwnedByThisWrite(from existing: BoardRecord) {
        soundEnabled = existing.soundEnabled
        tileColorScheme = existing.tileColorScheme
        blankTileColor = existing.blankTileColor
        schedule = existing.schedule
    }

    /// Which of two competing records should win.
    ///
    /// Newest wins: the higher revision, then the later `updatedAt`, and
    /// finally a stable comparison of the writer id. That last step matters —
    /// without it two devices can each keep their own copy forever and the
    /// board never converges.
    public static func resolve(_ a: BoardRecord, _ b: BoardRecord) -> BoardRecord {
        a.supersedes(b) ? a : b
    }

    /// True when `self` should replace `other` on screen.
    public func supersedes(_ other: BoardRecord) -> Bool {
        if revision != other.revision { return revision > other.revision }
        if updatedAt != other.updatedAt { return updatedAt > other.updatedAt }
        // Last resort: any total order will do, as long as both devices pick
        // the same one. Without this, a simultaneous write on two devices
        // leaves each convinced it won.
        return writerDeviceID > other.writerDeviceID
    }
}
