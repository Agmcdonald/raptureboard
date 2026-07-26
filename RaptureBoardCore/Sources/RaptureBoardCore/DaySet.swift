import Foundation

/// The days a recurring rule fires on.
///
/// `Calendar` numbers weekdays from 1 = Sunday, and translating that is this
/// type's job rather than every caller's — an off-by-one here would fire every
/// rule on the wrong day.
public struct DaySet: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let sunday    = DaySet(rawValue: 1 << 0)
    public static let monday    = DaySet(rawValue: 1 << 1)
    public static let tuesday   = DaySet(rawValue: 1 << 2)
    public static let wednesday = DaySet(rawValue: 1 << 3)
    public static let thursday  = DaySet(rawValue: 1 << 4)
    public static let friday    = DaySet(rawValue: 1 << 5)
    public static let saturday  = DaySet(rawValue: 1 << 6)

    public static let everyday: DaySet = [
        .sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday,
    ]
    public static let weekdays: DaySet = [.monday, .tuesday, .wednesday, .thursday, .friday]
    public static let weekends: DaySet = [.sunday, .saturday]

    /// Whether this set includes a `Calendar` weekday number (1 = Sunday).
    public func contains(weekday: Int) -> Bool {
        guard (1...7).contains(weekday) else { return false }
        return contains(DaySet(rawValue: 1 << (weekday - 1)))
    }
}

extension DaySet {
    private static let abbreviations = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// Plain language for the schedule list.
    public var summary: String {
        if self == .everyday { return "Every day" }
        if self == .weekdays { return "Weekdays" }
        if self == .weekends { return "Weekends" }
        if isEmpty { return "Never" }
        return (1...7)
            .filter { contains(weekday: $0) }
            .map { Self.abbreviations[$0 - 1] }
            .joined(separator: ", ")
    }
}
