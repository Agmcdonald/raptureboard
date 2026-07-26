import Foundation
import Testing
@testable import RaptureBoardCore

struct ScheduleSummaryTests {

    @Test func describesAShowRule() {
        let rule = ScheduleRule(recurrence: .daily(days: .weekdays, minuteOfDay: 7 * 60),
                                action: .show("TRASH DAY"))
        #expect(rule.summary == "Show \u{201C}TRASH DAY\u{201D}")
    }

    @Test func describesAmbientWithTheDefaultPool() {
        let rule = ScheduleRule(recurrence: .daily(days: .everyday, minuteOfDay: 540),
                                action: .ambient(categories: nil))
        #expect(rule.summary == "Ambient quotes")
    }

    @Test func describesAmbientWithASpecificPool() {
        let rule = ScheduleRule(recurrence: .daily(days: .everyday, minuteOfDay: 540),
                                action: .ambient(categories: [.books, .proverbs]))
        #expect(rule.summary == "Ambient: Books, Proverbs")
    }

    @Test func describesBlank() {
        let rule = ScheduleRule(recurrence: .daily(days: .everyday, minuteOfDay: 1380),
                                action: .blank)
        #expect(rule.summary == "Dark board")
    }

    @Test func truncatesLongMessagesInTheSummary() {
        let rule = ScheduleRule(
            recurrence: .daily(days: .everyday, minuteOfDay: 0),
            action: .show(String(repeating: "A", count: 60))
        )
        #expect(rule.summary.count < 40)
    }
}
