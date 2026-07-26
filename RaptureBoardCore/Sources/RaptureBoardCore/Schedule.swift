import Foundation

/// A list of transition points. The board holds whatever the most recent one
/// set until the next fires, like a thermostat.
///
/// Deliberately not time windows: transitions need no overlap resolution and no
/// priority concept, overnight blanking falls out as an ordinary pair of rules,
/// and the TV can compute what should be showing *now* rather than replaying
/// events it missed while switched off — which matters because tvOS suspends
/// background apps and a schedule cannot fire like an alarm.
public struct Schedule: Equatable, Sendable {
    public var rules: [ScheduleRule]

    public init(rules: [ScheduleRule] = []) {
        self.rules = rules
    }

    public static let empty = Schedule()

    public var isEmpty: Bool { rules.isEmpty }

    /// The rule governing the board at `now`, or nil if none has fired yet —
    /// in which case the board keeps its ordinary behaviour. An empty schedule
    /// is a no-op, so this feature cannot disturb an existing setup.
    public func activeRule(at now: Date, calendar: Calendar = .current) -> ScheduleRule? {
        let fired: [(rule: ScheduleRule, occurred: Date)] = rules
            .filter(\.isEnabled)
            .compactMap { rule in
                guard let occurred = rule.mostRecentOccurrence(atOrBefore: now, calendar: calendar) else {
                    return nil
                }
                return (rule, occurred)
            }
        let winner = fired.max { lhs, rhs in
            // Ties break on id, never array order: CloudKit merges can
            // reorder, and two devices must agree on what is displayed.
            lhs.occurred == rhs.occurred
                ? lhs.rule.id.uuidString < rhs.rule.id.uuidString
                : lhs.occurred < rhs.occurred
        }
        return winner?.rule
    }

    /// When the board next changes, for the phone's status display.
    public func nextTransition(
        after now: Date, calendar: Calendar = .current
    ) -> (date: Date, rule: ScheduleRule)? {
        rules
            .filter(\.isEnabled)
            .compactMap { rule in
                rule.nextOccurrence(after: now, calendar: calendar).map { (date: $0, rule: rule) }
            }
            .min { lhs, rhs in
                lhs.date == rhs.date
                    ? lhs.rule.id.uuidString > rhs.rule.id.uuidString  // Mirror activeRule: larger id wins on ties
                    : lhs.date < rhs.date
            }
    }
}

extension Schedule: Codable {
    /// Decoding is per rule, not all-or-nothing. A rule this build cannot parse
    /// is skipped and the others still work — otherwise shipping a new action
    /// type to the phone would wipe the schedule on every TV not yet updated.
    private struct Failable<Wrapped: Decodable>: Decodable {
        let value: Wrapped?
        init(from decoder: any Decoder) throws {
            value = try? Wrapped(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let raw = try [Failable<ScheduleRule>](from: decoder)
        self.rules = raw.compactMap(\.value)
    }

    public func encode(to encoder: any Encoder) throws {
        try rules.encode(to: encoder)
    }

    /// Stored as a JSON array string so the CloudKit field stays a simple
    /// scalar, matching how `encodedCategories` already works.
    public func encoded() -> String {
        guard
            let data = try? JSONEncoder().encode(self),
            let string = String(data: data, encoding: .utf8)
        else { return "[]" }
        return string
    }

    public static func decode(_ raw: String?) -> Schedule {
        guard
            let raw,
            let data = raw.data(using: .utf8),
            let schedule = try? JSONDecoder().decode(Schedule.self, from: data)
        else { return .empty }
        return schedule
    }

    /// True when writing `encoded()`'s current value would silently replace
    /// real rules with none.
    ///
    /// `"[]"` is only ever the honest encoding of a genuinely empty
    /// schedule — encoding a non-empty array of rules cannot itself produce
    /// it, so seeing both `!isEmpty` and `"[]"` together means the encoder
    /// failed and `encoded()` fell back to its default. That is the same
    /// failure mode as the Critical schedule-wiping defect, one layer down:
    /// the write path must refuse to persist this rather than silently
    /// uploading "no rules" over whatever was really there.
    public var wouldSilentlyDiscardRulesIfWritten: Bool {
        !isEmpty && encoded() == "[]"
    }
}
