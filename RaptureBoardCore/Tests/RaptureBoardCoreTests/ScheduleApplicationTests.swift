import Foundation
import Testing
@testable import RaptureBoardCore

struct ScheduleApplicationTests {

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    let sixPM = ScheduleRule(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
        recurrence: .daily(days: .everyday, minuteOfDay: 18 * 60),
        action: .show("DINNER")
    )
    var schedule: Schedule { Schedule(rules: [sixPM]) }

    // MARK: Applying once

    @Test func appliesARuleThatHasJustBecomeActive() {
        let application = ScheduleApplication(lastAppliedOccurrence: nil)
        let decision = application.decide(
            schedule: schedule, now: date(2026, 7, 20, 18, 1),
            isPinned: false, calendar: calendar
        )
        #expect(decision == .apply(rule: sixPM, occurrence: date(2026, 7, 20, 18, 0)))
    }

    @Test func doesNotReapplyTheSameOccurrence() {
        let application = ScheduleApplication(lastAppliedOccurrence: date(2026, 7, 20, 18, 0))
        let decision = application.decide(
            schedule: schedule, now: date(2026, 7, 20, 19, 0),
            isPinned: false, calendar: calendar
        )
        #expect(decision == nil)
    }

    @Test func appliesTheNextDaysOccurrence() {
        let application = ScheduleApplication(lastAppliedOccurrence: date(2026, 7, 20, 18, 0))
        let decision = application.decide(
            schedule: schedule, now: date(2026, 7, 21, 18, 1),
            isPinned: false, calendar: calendar
        )
        #expect(decision == .apply(rule: sixPM, occurrence: date(2026, 7, 21, 18, 0)))
    }

    // MARK: Pin precedence

    @Test func aPinSuppressesApplication() {
        let application = ScheduleApplication(lastAppliedOccurrence: nil)
        let decision = application.decide(
            schedule: schedule, now: date(2026, 7, 20, 18, 1),
            isPinned: true, calendar: calendar
        )
        #expect(decision == nil)
    }

    /// The spec's deferral property: a transition due under a pin is not lost.
    /// It applies as soon as the pin expires, because the occurrence still
    /// differs from the last one applied.
    @Test func aTransitionDeferredByAPinAppliesOnceThePinExpires() {
        let application = ScheduleApplication(lastAppliedOccurrence: nil)

        #expect(application.decide(schedule: schedule, now: date(2026, 7, 20, 18, 1),
                                   isPinned: true, calendar: calendar) == nil)

        let afterPin = application.decide(schedule: schedule, now: date(2026, 7, 20, 19, 0),
                                          isPinned: false, calendar: calendar)
        #expect(afterPin == .apply(rule: sixPM, occurrence: date(2026, 7, 20, 18, 0)))
    }

    // MARK: Nothing to do

    @Test func anEmptyScheduleDecidesNothing() {
        let application = ScheduleApplication(lastAppliedOccurrence: nil)
        #expect(application.decide(schedule: .empty, now: date(2026, 7, 20, 18, 1),
                                   isPinned: false, calendar: calendar) == nil)
    }
}
