import Foundation
import Testing
@testable import RaptureBoardCore

struct ScheduleOccurrenceTests {

    /// A fixed calendar so these tests do not depend on the machine's locale.
    /// New York has daylight saving, which one test below relies on.
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    private func daily(_ days: DaySet, _ minuteOfDay: Int) -> ScheduleRule {
        ScheduleRule(recurrence: .daily(days: days, minuteOfDay: minuteOfDay), action: .blank)
    }

    // MARK: .once boundaries

    @Test func onceReturnsNothingBeforeItFires() {
        let rule = ScheduleRule(recurrence: .once(date(2026, 7, 20, 18, 0)), action: .blank)
        #expect(rule.mostRecentOccurrence(atOrBefore: date(2026, 7, 20, 17, 59), calendar: calendar) == nil)
    }

    @Test func onceCountsAsOccurredAtExactlyItsInstant() {
        let moment = date(2026, 7, 20, 18, 0)
        let rule = ScheduleRule(recurrence: .once(moment), action: .blank)
        #expect(rule.mostRecentOccurrence(atOrBefore: moment, calendar: calendar) == moment)
    }

    @Test func onceReturnsItsInstantAfterwards() {
        let moment = date(2026, 7, 20, 18, 0)
        let rule = ScheduleRule(recurrence: .once(moment), action: .blank)
        #expect(rule.mostRecentOccurrence(atOrBefore: date(2026, 7, 22), calendar: calendar) == moment)
    }

    // MARK: .daily

    /// 2026-07-20 is a Monday.
    @Test func dailyFindsEarlierToday() {
        let rule = daily(.weekdays, 7 * 60)
        let found = rule.mostRecentOccurrence(atOrBefore: date(2026, 7, 20, 9, 0), calendar: calendar)
        #expect(found == date(2026, 7, 20, 7, 0))
    }

    @Test func dailyWrapsToThePreviousMatchingDay() {
        // Before 07:00 on Monday, the last firing was Friday the 17th.
        let rule = daily(.weekdays, 7 * 60)
        let found = rule.mostRecentOccurrence(atOrBefore: date(2026, 7, 20, 6, 0), calendar: calendar)
        #expect(found == date(2026, 7, 17, 7, 0))
    }

    @Test func dailySkipsDaysNotInTheSet() {
        // Sunday the 19th: a weekends rule last fired that morning, not Monday.
        let rule = daily(.weekends, 10 * 60)
        let found = rule.mostRecentOccurrence(atOrBefore: date(2026, 7, 19, 12, 0), calendar: calendar)
        #expect(found == date(2026, 7, 19, 10, 0))
    }

    @Test func dailyReturnsNothingWhenTheSetIsEmpty() {
        let rule = daily([], 7 * 60)
        #expect(rule.mostRecentOccurrence(atOrBefore: date(2026, 7, 20, 9, 0), calendar: calendar) == nil)
    }

    // MARK: Daylight saving

    /// US spring-forward 2026 is 8 March, when 02:00 jumps to 03:00. A 07:00
    /// rule must still mean 07:00 — computing it by adding 420 minutes to
    /// midnight would land on 08:00.
    @Test func dailyHoldsWallClockAcrossSpringForward() {
        let rule = daily(.everyday, 7 * 60)
        let found = rule.mostRecentOccurrence(atOrBefore: date(2026, 3, 8, 12, 0), calendar: calendar)
        #expect(found == date(2026, 3, 8, 7, 0))
        #expect(calendar.component(.hour, from: found!) == 7)
    }

    /// US fall-back 2026 is 1 November, when 02:00 happens twice.
    @Test func dailyHoldsWallClockAcrossFallBack() {
        let rule = daily(.everyday, 7 * 60)
        let found = rule.mostRecentOccurrence(atOrBefore: date(2026, 11, 1, 12, 0), calendar: calendar)
        #expect(calendar.component(.hour, from: found!) == 7)
    }

    // MARK: nextOccurrence

    @Test func nextFindsLaterToday() {
        let rule = daily(.weekdays, 7 * 60)
        let found = rule.nextOccurrence(after: date(2026, 7, 20, 6, 0), calendar: calendar)
        #expect(found == date(2026, 7, 20, 7, 0))
    }

    @Test func nextRollsToTheFollowingMatchingDay() {
        // After 07:00 on Friday the 17th, the next weekday firing is Monday.
        let rule = daily(.weekdays, 7 * 60)
        let found = rule.nextOccurrence(after: date(2026, 7, 17, 8, 0), calendar: calendar)
        #expect(found == date(2026, 7, 20, 7, 0))
    }

    @Test func nextIsNilForAOnceRuleThatAlreadyFired() {
        let rule = ScheduleRule(recurrence: .once(date(2026, 7, 20, 18, 0)), action: .blank)
        #expect(rule.nextOccurrence(after: date(2026, 7, 21), calendar: calendar) == nil)
    }

    @Test func nextIsTheInstantForAOnceRuleStillAhead() {
        let moment = date(2026, 7, 20, 18, 0)
        let rule = ScheduleRule(recurrence: .once(moment), action: .blank)
        #expect(rule.nextOccurrence(after: date(2026, 7, 20, 9, 0), calendar: calendar) == moment)
    }
}
