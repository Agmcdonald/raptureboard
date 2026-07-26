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

extension ScheduleRule {

    /// When this rule last fired at or before `now`, or nil if it never has.
    ///
    /// Both recurrence kinds answer this same question, which is what lets
    /// one-off and recurring rules share one comparison in `Schedule`.
    public func mostRecentOccurrence(atOrBefore now: Date, calendar: Calendar) -> Date? {
        switch recurrence {
        case .once(let moment):
            return moment <= now ? moment : nil

        case .daily(let days, let minuteOfDay):
            // Eight steps covers today plus a full week back, so any non-empty
            // day set is guaranteed to be found.
            for offset in 0...7 {
                guard
                    let day = calendar.date(byAdding: .day, value: -offset, to: now),
                    days.contains(weekday: calendar.component(.weekday, from: day)),
                    let instant = Self.instant(onDayOf: day, minuteOfDay: minuteOfDay, calendar: calendar),
                    instant <= now
                else { continue }
                return instant
            }
            return nil
        }
    }

    /// When this rule will next fire strictly after `now`, or nil if never.
    public func nextOccurrence(after now: Date, calendar: Calendar) -> Date? {
        switch recurrence {
        case .once(let moment):
            return moment > now ? moment : nil

        case .daily(let days, let minuteOfDay):
            for offset in 0...7 {
                guard
                    let day = calendar.date(byAdding: .day, value: offset, to: now),
                    days.contains(weekday: calendar.component(.weekday, from: day)),
                    let instant = Self.instant(onDayOf: day, minuteOfDay: minuteOfDay, calendar: calendar),
                    instant > now
                else { continue }
                return instant
            }
            return nil
        }
    }

    /// The wall-clock instant `minuteOfDay` on the calendar day containing `day`.
    ///
    /// Built from date components rather than by adding minutes to the start of
    /// the day: on a spring-forward date, adding 420 minutes to midnight lands
    /// on 08:00, but the user asked for 07:00.
    private static func instant(onDayOf day: Date, minuteOfDay: Int, calendar: Calendar) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = minuteOfDay / 60
        components.minute = minuteOfDay % 60
        components.second = 0
        return calendar.date(from: components)
    }
}

extension ScheduleRule {
    /// One line of plain language for the schedule list.
    public var summary: String {
        switch action {
        case .show(let text):
            let trimmed = text.count > 24 ? text.prefix(24) + "\u{2026}" : text[...]
            return "Show \u{201C}\(trimmed)\u{201D}"
        case .ambient(let categories):
            guard let categories, !categories.isEmpty else { return "Ambient quotes" }
            return "Ambient: " + categories.map(\.displayName).sorted().joined(separator: ", ")
        case .blank:
            return "Dark board"
        }
    }
}
