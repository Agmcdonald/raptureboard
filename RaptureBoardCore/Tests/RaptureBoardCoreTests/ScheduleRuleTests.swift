import Foundation
import Testing
@testable import RaptureBoardCore

struct ScheduleRuleTests {

    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    private func roundTrip(_ rule: ScheduleRule) throws -> ScheduleRule {
        try decoder.decode(ScheduleRule.self, from: encoder.encode(rule))
    }

    // MARK: Round trips

    @Test func roundTripsAShowRule() throws {
        let rule = ScheduleRule(
            recurrence: .daily(days: .weekdays, minuteOfDay: 7 * 60),
            action: .show("TRASH DAY"),
            label: "Bins"
        )
        #expect(try roundTrip(rule) == rule)
    }

    @Test func roundTripsAmbientWithoutCategories() throws {
        let rule = ScheduleRule(recurrence: .once(Date(timeIntervalSince1970: 1_800_000_000)),
                                action: .ambient(categories: nil))
        #expect(try roundTrip(rule) == rule)
    }

    @Test func roundTripsAmbientWithCategories() throws {
        let rule = ScheduleRule(recurrence: .daily(days: .everyday, minuteOfDay: 9 * 60),
                                action: .ambient(categories: [.books, .proverbs]))
        #expect(try roundTrip(rule) == rule)
    }

    @Test func roundTripsBlank() throws {
        let rule = ScheduleRule(recurrence: .daily(days: .everyday, minuteOfDay: 23 * 60),
                                action: .blank)
        #expect(try roundTrip(rule) == rule)
    }

    @Test func preservesIdentity() throws {
        let rule = ScheduleRule(recurrence: .daily(days: .weekends, minuteOfDay: 600), action: .blank)
        #expect(try roundTrip(rule).id == rule.id)
    }

    // MARK: Forward compatibility

    /// An action written by a newer phone must throw here so `Schedule` can
    /// drop that one rule and keep the others.
    @Test func unknownActionKindThrows() {
        let json = Data("""
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301",
         "recurrence":{"kind":"daily","days":127,"minuteOfDay":420},
         "action":{"kind":"fireworks"},
         "isEnabled":true}
        """.utf8)
        #expect(throws: (any Error).self) {
            try decoder.decode(ScheduleRule.self, from: json)
        }
    }

    @Test func unknownRecurrenceKindThrows() {
        let json = Data("""
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301",
         "recurrence":{"kind":"lunar"},
         "action":{"kind":"blank"},
         "isEnabled":true}
        """.utf8)
        #expect(throws: (any Error).self) {
            try decoder.decode(ScheduleRule.self, from: json)
        }
    }

    /// Categories the running build does not know are dropped, not fatal —
    /// the rule still means "go ambient".
    @Test func unknownCategoriesAreDroppedNotFatal() throws {
        let json = Data("""
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301",
         "recurrence":{"kind":"daily","days":127,"minuteOfDay":420},
         "action":{"kind":"ambient","categories":["books","haiku"]},
         "isEnabled":true}
        """.utf8)
        let rule = try decoder.decode(ScheduleRule.self, from: json)
        #expect(rule.action == .ambient(categories: [.books]))
    }

    @Test func defaultsIsEnabledToTrueWhenAbsent() throws {
        let json = Data("""
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301",
         "recurrence":{"kind":"daily","days":127,"minuteOfDay":420},
         "action":{"kind":"blank"}}
        """.utf8)
        #expect(try decoder.decode(ScheduleRule.self, from: json).isEnabled)
    }

    /// All categories unknown to this build means the rule still says "go
    /// ambient" — with the configured pool, not with an empty one that would
    /// leave the board no quotes to rotate through.
    @Test func allUnknownCategoriesFallBackToTheConfiguredPool() throws {
        let json = Data("""
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301",
         "recurrence":{"kind":"daily","days":127,"minuteOfDay":420},
         "action":{"kind":"ambient","categories":["haiku","sonnet"]},
         "isEnabled":true}
        """.utf8)
        let rule = try decoder.decode(ScheduleRule.self, from: json)
        #expect(rule.action == .ambient(categories: nil))
    }

    /// An explicitly empty list is the same statement: nothing to narrow to.
    @Test func anEmptyCategoryListFallsBackToTheConfiguredPool() throws {
        let json = Data("""
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301",
         "recurrence":{"kind":"daily","days":127,"minuteOfDay":420},
         "action":{"kind":"ambient","categories":[]},
         "isEnabled":true}
        """.utf8)
        let rule = try decoder.decode(ScheduleRule.self, from: json)
        #expect(rule.action == .ambient(categories: nil))
    }
}
