import Foundation

/// What a rule does to the board when it becomes the active one.
public enum ScheduleAction: Equatable, Sendable, Codable {
    /// Show this exact text. Formatted by `BoardFormatter` like any message.
    case show(String)
    /// Resume ambient rotation. `nil` categories means the board's configured
    /// pool — changing the pool *is* going ambient, with a different deck.
    case ambient(categories: Set<QuoteCategory>?)
    /// A dark board.
    case blank

    private enum CodingKeys: String, CodingKey { case kind, text, categories }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .show(let text):
            try container.encode("show", forKey: .kind)
            try container.encode(text, forKey: .text)
        case .ambient(let categories):
            try container.encode("ambient", forKey: .kind)
            try container.encodeIfPresent(
                categories.map { $0.map(\.rawValue).sorted() }, forKey: .categories
            )
        case .blank:
            try container.encode("blank", forKey: .kind)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "show":
            self = .show(try container.decode(String.self, forKey: .text))
        case "ambient":
            let raw = try container.decodeIfPresent([String].self, forKey: .categories)
            // Unknown categories drop out; the rule still means "go ambient".
            let decoded = raw.map { Set($0.compactMap(QuoteCategory.init(rawValue:))) }
            // An empty set after decoding means all categories were unknown;
            // nil means use the configured pool, which is what we want.
            self = .ambient(categories: decoded?.isEmpty == false ? decoded : nil)
        case "blank":
            self = .blank
        case let other:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container,
                debugDescription: "unknown schedule action '\(other)'"
            )
        }
    }
}

/// When a rule fires.
public enum ScheduleRecurrence: Equatable, Sendable, Codable {
    /// An absolute instant. "8pm on the 14th" names a moment.
    case once(Date)
    /// Local wall clock, so 07:00 stays 7am across daylight saving.
    case daily(days: DaySet, minuteOfDay: Int)

    private enum CodingKeys: String, CodingKey { case kind, date, days, minuteOfDay }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .once(let date):
            try container.encode("once", forKey: .kind)
            try container.encode(date, forKey: .date)
        case .daily(let days, let minuteOfDay):
            try container.encode("daily", forKey: .kind)
            try container.encode(days, forKey: .days)
            try container.encode(minuteOfDay, forKey: .minuteOfDay)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "once":
            self = .once(try container.decode(Date.self, forKey: .date))
        case "daily":
            self = .daily(
                days: try container.decode(DaySet.self, forKey: .days),
                minuteOfDay: try container.decode(Int.self, forKey: .minuteOfDay)
            )
        case let other:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container,
                debugDescription: "unknown schedule recurrence '\(other)'"
            )
        }
    }
}

/// One transition point: at some time, do something to the board.
public struct ScheduleRule: Equatable, Sendable, Codable, Identifiable {
    public var id: UUID
    public var recurrence: ScheduleRecurrence
    public var action: ScheduleAction
    public var isEnabled: Bool
    public var label: String?

    public init(
        id: UUID = UUID(),
        recurrence: ScheduleRecurrence,
        action: ScheduleAction,
        isEnabled: Bool = true,
        label: String? = nil
    ) {
        self.id = id
        self.recurrence = recurrence
        self.action = action
        self.isEnabled = isEnabled
        self.label = label
    }

    private enum CodingKeys: String, CodingKey { case id, recurrence, action, isEnabled, label }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.recurrence = try container.decode(ScheduleRecurrence.self, forKey: .recurrence)
        self.action = try container.decode(ScheduleAction.self, forKey: .action)
        // A rule that omits the flag is on. Absent should not mean disabled.
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.label = try container.decodeIfPresent(String.self, forKey: .label)
    }
}
