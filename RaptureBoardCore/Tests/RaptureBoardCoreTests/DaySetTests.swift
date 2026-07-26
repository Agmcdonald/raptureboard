import Foundation
import Testing
@testable import RaptureBoardCore

struct DaySetTests {

    // MARK: Calendar weekday mapping

    /// `Calendar` numbers weekdays from 1 = Sunday. Getting this off by one
    /// would fire every rule on the wrong day, so it is pinned explicitly.
    @Test func mapsCalendarWeekdayNumbers() {
        #expect(DaySet.sunday.contains(weekday: 1))
        #expect(DaySet.monday.contains(weekday: 2))
        #expect(DaySet.saturday.contains(weekday: 7))
        #expect(!DaySet.sunday.contains(weekday: 2))
    }

    @Test func rejectsOutOfRangeWeekdays() {
        #expect(!DaySet.everyday.contains(weekday: 0))
        #expect(!DaySet.everyday.contains(weekday: 8))
        #expect(!DaySet.everyday.contains(weekday: -1))
    }

    // MARK: Conveniences

    @Test func weekdaysAreMondayToFriday() {
        #expect(!DaySet.weekdays.contains(weekday: 1))
        for weekday in 2...6 { #expect(DaySet.weekdays.contains(weekday: weekday)) }
        #expect(!DaySet.weekdays.contains(weekday: 7))
    }

    @Test func weekendsAreSaturdayAndSunday() {
        #expect(DaySet.weekends.contains(weekday: 1))
        #expect(DaySet.weekends.contains(weekday: 7))
        for weekday in 2...6 { #expect(!DaySet.weekends.contains(weekday: weekday)) }
    }

    @Test func everydayCoversAllSeven() {
        for weekday in 1...7 { #expect(DaySet.everyday.contains(weekday: weekday)) }
    }

    @Test func weekdaysAndWeekendsPartitionEveryday() {
        #expect(DaySet.weekdays.union(.weekends) == .everyday)
        #expect(DaySet.weekdays.intersection(.weekends).isEmpty)
    }

    // MARK: Codable

    @Test func roundTripsThroughJSON() throws {
        let original: DaySet = [.monday, .thursday]
        let data = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(DaySet.self, from: data) == original)
    }
}
