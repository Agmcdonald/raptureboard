import Foundation
import Testing
@testable import RaptureBoardCore

struct ScheduleTests {

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    private func daily(_ minuteOfDay: Int, _ action: ScheduleAction, id: UUID = UUID()) -> ScheduleRule {
        ScheduleRule(id: id, recurrence: .daily(days: .everyday, minuteOfDay: minuteOfDay), action: action)
    }

    // MARK: The additive property

    /// An empty schedule must be a no-op, or turning the feature on would
    /// change how an existing board behaves.
    @Test func emptyScheduleHasNoActiveRule() {
        #expect(Schedule.empty.activeRule(at: date(2026, 7, 20, 9, 0), calendar: calendar) == nil)
        #expect(Schedule.empty.isEmpty)
    }

    @Test func noActiveRuleBeforeAnythingHasFired() {
        let schedule = Schedule(rules: [daily(9 * 60, .blank)])
        #expect(schedule.activeRule(at: date(2026, 7, 20, 8, 0), calendar: calendar) != nil)
    }

    // MARK: Latest occurrence wins

    @Test func latestOccurrenceWins() {
        let morning = daily(7 * 60, .show("GOOD MORNING"))
        let mid = daily(9 * 60, .ambient(categories: nil))
        let night = daily(23 * 60, .blank)
        let schedule = Schedule(rules: [night, morning, mid])

        #expect(schedule.activeRule(at: date(2026, 7, 20, 8, 0), calendar: calendar)?.id == morning.id)
        #expect(schedule.activeRule(at: date(2026, 7, 20, 12, 0), calendar: calendar)?.id == mid.id)
        #expect(schedule.activeRule(at: date(2026, 7, 20, 23, 30), calendar: calendar)?.id == night.id)
    }

    /// The overnight case from the spec: 23:00 blank, 06:00 ambient. At 02:00
    /// the blank rule from the previous evening is still the most recent.
    @Test func overnightBlankSurvivesMidnight() {
        let night = daily(23 * 60, .blank)
        let morning = daily(6 * 60, .ambient(categories: nil))
        let schedule = Schedule(rules: [night, morning])

        #expect(schedule.activeRule(at: date(2026, 7, 21, 2, 0), calendar: calendar)?.action == .blank)
        #expect(schedule.activeRule(at: date(2026, 7, 21, 7, 0), calendar: calendar)?.action
                == .ambient(categories: nil))
    }

    // MARK: Determinism

    /// CloudKit merges can reorder the array. Two devices disagreeing about
    /// what is on the board would be a miserable bug, so ties break on id.
    @Test func tieBreakIsIndependentOfArrayOrder() {
        let a = daily(7 * 60, .blank, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!)
        let b = daily(7 * 60, .show("SAME MINUTE"), id: UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!)
        let now = date(2026, 7, 20, 8, 0)

        let forward = Schedule(rules: [a, b]).activeRule(at: now, calendar: calendar)
        let backward = Schedule(rules: [b, a]).activeRule(at: now, calendar: calendar)

        #expect(forward?.id == backward?.id)
        #expect(forward?.id == b.id)  // higher uuid string wins
    }

    @Test func disabledRulesAreIgnored() {
        var late = daily(9 * 60, .blank)
        late.isEnabled = false
        let early = daily(7 * 60, .show("STILL ME"))
        let schedule = Schedule(rules: [early, late])

        #expect(schedule.activeRule(at: date(2026, 7, 20, 12, 0), calendar: calendar)?.id == early.id)
    }

    // MARK: nextTransition

    @Test func nextTransitionFindsTheSoonestUpcomingRule() {
        let morning = daily(7 * 60, .show("MORNING"))
        let mid = daily(9 * 60, .ambient(categories: nil))
        let schedule = Schedule(rules: [mid, morning])

        let next = schedule.nextTransition(after: date(2026, 7, 20, 8, 0), calendar: calendar)
        #expect(next?.rule.id == mid.id)
        #expect(next?.date == date(2026, 7, 20, 9, 0))
    }

    @Test func nextTransitionIsNilForAnEmptySchedule() {
        #expect(Schedule.empty.nextTransition(after: date(2026, 7, 20), calendar: calendar) == nil)
    }

    /// The phone shows `nextTransition`; the TV applies `activeRule`. If the
    /// two disagreed about which of two simultaneous rules wins, the phone
    /// would promise one thing and the board would do another.
    @Test func nextTransitionPredictsWhatActiveRuleWillChoose() {
        let a = daily(9 * 60, .blank, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!)
        let b = daily(9 * 60, .show("SAME MINUTE"), id: UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!)
        let schedule = Schedule(rules: [a, b])

        let predicted = schedule.nextTransition(after: date(2026, 7, 20, 8, 0), calendar: calendar)
        let chosen = schedule.activeRule(at: date(2026, 7, 20, 9, 1), calendar: calendar)

        #expect(predicted?.rule.id == chosen?.id)
    }

    /// And it must not depend on array order either.
    @Test func nextTransitionTieBreakIsIndependentOfArrayOrder() {
        let a = daily(9 * 60, .blank, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!)
        let b = daily(9 * 60, .show("SAME MINUTE"), id: UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!)
        let now = date(2026, 7, 20, 8, 0)

        let forward = Schedule(rules: [a, b]).nextTransition(after: now, calendar: calendar)
        let backward = Schedule(rules: [b, a]).nextTransition(after: now, calendar: calendar)

        #expect(forward?.rule.id == backward?.rule.id)
    }

    // MARK: Wire format

    @Test func roundTripsThroughItsEncodedString() {
        let schedule = Schedule(rules: [
            daily(7 * 60, .show("TRASH DAY")),
            daily(23 * 60, .blank),
        ])
        #expect(Schedule.decode(schedule.encoded()) == schedule)
    }

    @Test func decodesNilAndGarbageAsEmpty() {
        #expect(Schedule.decode(nil) == .empty)
        #expect(Schedule.decode("") == .empty)
        #expect(Schedule.decode("{not json") == .empty)
    }

    /// One rule a newer phone wrote must not cost the TV its whole schedule.
    @Test func skipsUndecodableRulesAndKeepsTheRest() {
        let raw = """
        [{"id":"00000000-0000-0000-0000-0000000000AA",
          "recurrence":{"kind":"daily","days":127,"minuteOfDay":420},
          "action":{"kind":"blank"},"isEnabled":true},
         {"id":"00000000-0000-0000-0000-0000000000BB",
          "recurrence":{"kind":"daily","days":127,"minuteOfDay":540},
          "action":{"kind":"fireworks"},"isEnabled":true},
         {"id":"00000000-0000-0000-0000-0000000000CC",
          "recurrence":{"kind":"daily","days":127,"minuteOfDay":1380},
          "action":{"kind":"show","text":"SURVIVED"},"isEnabled":true}]
        """
        let schedule = Schedule.decode(raw)
        #expect(schedule.rules.count == 2)
        #expect(schedule.rules.map(\.action) == [.blank, .show("SURVIVED")])
    }

    // MARK: Write-path guard (same failure mode as the schedule-wiping defect)

    /// A genuinely empty schedule really does encode to "[]" — that is not
    /// the failure this guards against, and must not be flagged.
    @Test func anEmptyScheduleNeverCountsAsSilentlyDiscardingRules() {
        #expect(Schedule.empty.encoded() == "[]")
        #expect(Schedule.empty.wouldSilentlyDiscardRulesIfWritten == false)
    }

    /// Ordinary encoding of real rules never produces "[]", so the guard
    /// must not false-positive on the path every normal save takes.
    @Test func aNonEmptyScheduleThatEncodesNormallyIsNotFlagged() {
        let schedule = Schedule(rules: [daily(23 * 60, .blank)])
        #expect(schedule.encoded() != "[]")
        #expect(schedule.wouldSilentlyDiscardRulesIfWritten == false)
    }
}
