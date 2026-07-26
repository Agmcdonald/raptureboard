# Board Scheduling Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the board change itself on a timetable — show a message at a set time, return to ambient rotation, switch quote pools, or go dark overnight.

**Architecture:** A schedule is a list of transition points ("at 07:00, do X"), not time windows. The board holds a state until the next transition. Every rule resolves to "when did this last fire?", so the active rule is simply the latest such occurrence — one pure function, no overlap resolution, and the TV computes current state rather than replaying events it missed while switched off. Rules ride on the existing `active-board` CloudKit record as a JSON string field; evaluation happens on tvOS; the phone edits.

**Tech Stack:** Swift 6, SwiftUI, swift-testing (`@Test`/`#expect`), CloudKit, Swift Package Manager (`RaptureBoardCore` pure + `RaptureBoardUI` views).

## Global Constraints

- Design tokens are locked in `Design/DESIGN.md`. Use `BoardPalette`; do not introduce new colours.
- All new logic lives in the pure `RaptureBoardCore` target so it tests without a simulator. No SwiftUI imports there.
- Tests are swift-testing: `@Test func name()` with `#expect`, inside a `struct XTests`. Not XCTest.
- Run `swift test --package-path RaptureBoardCore` from the repo root.
- Runtime builds must be signed. Never build with `CODE_SIGNING_ALLOWED=NO` — CloudKit traps at launch without entitlements.
- Signing identity comes from the untracked `Signing.xcconfig`.
- A schedule must never write back into saved settings or into the record's `content`.
- Never use `Date()` implicitly in evaluation code — every function takes an explicit `now` so it is testable.

---

### Task 1: DaySet

**Files:**
- Create: `RaptureBoardCore/Sources/RaptureBoardCore/DaySet.swift`
- Test: `RaptureBoardCore/Tests/RaptureBoardCoreTests/DaySetTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces: `DaySet: OptionSet, Sendable, Hashable, Codable` with `rawValue: Int`; members `.sunday .monday .tuesday .wednesday .thursday .friday .saturday`; conveniences `.everyday .weekdays .weekends`; method `func contains(weekday: Int) -> Bool`

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter DaySetTests`
Expected: FAIL — `cannot find 'DaySet' in scope`

- [ ] **Step 3: Write minimal implementation**

```swift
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter DaySetTests`
Expected: PASS — 7 tests

- [ ] **Step 5: Commit**

```bash
git add RaptureBoardCore/Sources/RaptureBoardCore/DaySet.swift RaptureBoardCore/Tests/RaptureBoardCoreTests/DaySetTests.swift
git commit -m "Add DaySet for recurring schedule rules"
```

---

### Task 2: ScheduleRule and its wire format

**Files:**
- Create: `RaptureBoardCore/Sources/RaptureBoardCore/ScheduleRule.swift`
- Test: `RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleRuleTests.swift`

**Interfaces:**
- Consumes: `DaySet` (Task 1), `QuoteCategory` (existing, `enum QuoteCategory: String, Codable, CaseIterable, Sendable` with cases `books, movies, tv, people, proverbs`)
- Produces:
  - `enum ScheduleAction: Equatable, Sendable, Codable` — `.show(String)`, `.ambient(categories: Set<QuoteCategory>?)`, `.blank`
  - `enum ScheduleRecurrence: Equatable, Sendable, Codable` — `.once(Date)`, `.daily(days: DaySet, minuteOfDay: Int)`
  - `struct ScheduleRule: Equatable, Sendable, Codable, Identifiable` — `id: UUID`, `recurrence`, `action`, `isEnabled: Bool`, `label: String?`

Coding is written by hand rather than synthesised so the JSON is stable and legible, and so an unknown `kind` throws — Task 3 relies on that throw to skip one bad rule without losing the rest.

- [ ] **Step 1: Write the failing test**

```swift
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
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleRuleTests`
Expected: FAIL — `cannot find 'ScheduleRule' in scope`

- [ ] **Step 3: Write minimal implementation**

```swift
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
            self = .ambient(categories: raw.map { Set($0.compactMap(QuoteCategory.init(rawValue:))) })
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleRuleTests`
Expected: PASS — 10 tests

- [ ] **Step 5: Commit**

```bash
git add RaptureBoardCore/Sources/RaptureBoardCore/ScheduleRule.swift RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleRuleTests.swift
git commit -m "Add ScheduleRule and its wire format"
```

---

### Task 3: Occurrence resolution

**Files:**
- Modify: `RaptureBoardCore/Sources/RaptureBoardCore/ScheduleRule.swift` (append an extension)
- Test: `RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleOccurrenceTests.swift`

**Interfaces:**
- Consumes: `ScheduleRule`, `ScheduleRecurrence`, `DaySet`
- Produces, on `ScheduleRule`:
  - `func mostRecentOccurrence(atOrBefore now: Date, calendar: Calendar) -> Date?`
  - `func nextOccurrence(after now: Date, calendar: Calendar) -> Date?`

This is the heart of the feature. Both recurrence kinds answer the same question, which is what lets one-off and recurring share a single code path in Task 4.

Wall-clock instants are built with `DateComponents`, **not** by adding minutes to `startOfDay`. On a spring-forward day, adding 420 minutes to midnight yields 08:00, not the 07:00 the user asked for. The tests below pin that.

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleOccurrenceTests`
Expected: FAIL — `value of type 'ScheduleRule' has no member 'mostRecentOccurrence'`

- [ ] **Step 3: Write minimal implementation**

Append to `ScheduleRule.swift`:

```swift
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleOccurrenceTests`
Expected: PASS — 14 tests

- [ ] **Step 5: Commit**

```bash
git add RaptureBoardCore/Sources/RaptureBoardCore/ScheduleRule.swift RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleOccurrenceTests.swift
git commit -m "Resolve schedule rule occurrences, wall clock across DST"
```

---

### Task 4: Schedule evaluation

**Files:**
- Create: `RaptureBoardCore/Sources/RaptureBoardCore/Schedule.swift`
- Test: `RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleTests.swift`

**Interfaces:**
- Consumes: `ScheduleRule` and its occurrence methods (Task 3)
- Produces: `struct Schedule: Equatable, Sendable, Codable`
  - `var rules: [ScheduleRule]`
  - `init(rules: [ScheduleRule] = [])`
  - `static let empty: Schedule`
  - `var isEmpty: Bool`
  - `func activeRule(at now: Date, calendar: Calendar) -> ScheduleRule?`
  - `func nextTransition(after now: Date, calendar: Calendar) -> (date: Date, rule: ScheduleRule)?`
  - `func encoded() -> String`
  - `static func decode(_ raw: String?) -> Schedule`

- [ ] **Step 1: Write the failing test**

```swift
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
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleTests`
Expected: FAIL — `cannot find 'Schedule' in scope`

- [ ] **Step 3: Write minimal implementation**

```swift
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
        rules
            .filter(\.isEnabled)
            .compactMap { rule in
                rule.mostRecentOccurrence(atOrBefore: now, calendar: calendar).map { (rule, $0) }
            }
            .max { lhs, rhs in
                // Ties break on id, never array order: CloudKit merges can
                // reorder, and two devices must agree on what is displayed.
                lhs.1 == rhs.1
                    ? lhs.0.id.uuidString < rhs.0.id.uuidString
                    : lhs.1 < rhs.1
            }?
            .0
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
                    ? lhs.rule.id.uuidString < rhs.rule.id.uuidString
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
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleTests`
Expected: PASS — 11 tests

- [ ] **Step 5: Run the whole suite to check nothing regressed**

Run: `swift test --package-path RaptureBoardCore`
Expected: PASS — 313 existing plus 42 new

- [ ] **Step 6: Commit**

```bash
git add RaptureBoardCore/Sources/RaptureBoardCore/Schedule.swift RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleTests.swift
git commit -m "Evaluate a schedule to its active rule"
```

---

### Task 5: Carry the schedule over CloudKit

**Files:**
- Modify: `RaptureBoardCore/Sources/RaptureBoardCore/BoardRecord.swift`
- Modify: `RaptureBoardCore/Sources/RaptureBoardCore/CloudBoardRepository.swift`
- Modify: `Architecture/CloudKitSchema.md`
- Test: `RaptureBoardCore/Tests/RaptureBoardCoreTests/BoardRecordTests.swift` (append)

**Interfaces:**
- Consumes: `Schedule` (Task 4)
- Produces: `BoardRecord.schedule: Schedule` (defaults to `.empty`); CloudKit field `schedule` of type `String`

Read `BoardRecord.swift` before editing. Add the property beside `blankTileColor`, add it to the memberwise `init` with a default of `.empty` so no existing call site breaks, and mirror `encodedCategories` for the wire form.

- [ ] **Step 1: Write the failing test**

Append to `BoardRecordTests.swift`:

```swift
extension BoardRecordTests {

    @Test func defaultsToAnEmptySchedule() {
        let record = BoardRecord(content: "HELLO")
        #expect(record.schedule.isEmpty)
    }

    @Test func carriesAScheduleThroughItsEncodedForm() {
        var record = BoardRecord(content: "HELLO")
        record.schedule = Schedule(rules: [
            ScheduleRule(recurrence: .daily(days: .weekdays, minuteOfDay: 420),
                         action: .show("TRASH DAY"))
        ])
        #expect(Schedule.decode(record.encodedSchedule) == record.schedule)
    }

    /// A record written before scheduling existed must still load.
    @Test func treatsAMissingScheduleFieldAsEmpty() {
        #expect(Schedule.decode(nil).isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter BoardRecordTests`
Expected: FAIL — `value of type 'BoardRecord' has no member 'schedule'`

- [ ] **Step 3: Write minimal implementation**

In `BoardRecord.swift`, add beside `blankTileColor`:

```swift
    /// Transition points for the board. Empty means the board behaves exactly
    /// as it did before scheduling existed.
    public var schedule: Schedule
```

Add to the memberwise `init` parameter list, after `blankTileColor`:

```swift
        schedule: Schedule = .empty,
```

and in the body:

```swift
        self.schedule = schedule
```

Then, next to `encodedCategories`:

```swift
    /// Stored as a JSON array string so the field stays a simple scalar,
    /// matching `encodedCategories`.
    public var encodedSchedule: String { schedule.encoded() }
```

In `CloudBoardRepository.swift`, where the record is written (alongside `ckRecord["ambientEnabled"]`):

```swift
        ckRecord["schedule"] = record.encodedSchedule as NSString
```

and where it is read back into a `BoardRecord`:

```swift
            schedule: Schedule.decode(ckRecord["schedule"] as? String),
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter BoardRecordTests`
Expected: PASS

- [ ] **Step 5: Document the schema change**

In `Architecture/CloudKitSchema.md`, add to the field table:

```markdown
| `schedule` | String | JSON array of schedule rules. Absent or unparseable means no schedule, which is a no-op. Decoded per rule so an unknown action type costs one rule, not the whole schedule. |
```

Add a line to the deployment note stating that `schedule` must exist in Production before a build carrying it ships.

- [ ] **Step 6: Build both apps**

Run: `./Scripts/ci.sh`
Expected: both targets build, full suite passes

- [ ] **Step 7: Commit**

```bash
git add RaptureBoardCore Architecture/CloudKitSchema.md
git commit -m "Carry the schedule on the board record"
```

---

### Task 6: Apply the schedule on tvOS

**Files:**
- Modify: `RaptureBoardTV/BoardViewModel.swift`
- Modify: `RaptureBoardTV/AmbientModeController.swift`
- Test: `RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleApplicationTests.swift`

**Interfaces:**
- Consumes: `Schedule`, `ScheduleRule`, `ScheduleAction`
- Produces: `struct ScheduleApplication` in `RaptureBoardCore` —
  - `init(lastAppliedOccurrence: Date?)`
  - `func decide(schedule: Schedule, now: Date, isPinned: Bool, calendar: Calendar) -> ScheduleDecision?`
  - `enum ScheduleDecision: Equatable { case apply(rule: ScheduleRule, occurrence: Date) }`

The decision logic goes in `RaptureBoardCore` as a pure type so the three hazards from the spec are testable without a simulator. `BoardViewModel` only performs what it is told.

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleApplicationTests`
Expected: FAIL — `cannot find 'ScheduleApplication' in scope`

- [ ] **Step 3: Write minimal implementation**

Create `RaptureBoardCore/Sources/RaptureBoardCore/ScheduleApplication.swift`:

```swift
import Foundation

public enum ScheduleDecision: Equatable, Sendable {
    case apply(rule: ScheduleRule, occurrence: Date)
}

/// Decides whether the board should change right now. Pure, so the awkward
/// cases — a pin deferring a transition, an occurrence already applied — are
/// testable without a simulator.
public struct ScheduleApplication: Equatable, Sendable {
    /// The occurrence the board is already showing, if any.
    public var lastAppliedOccurrence: Date?

    public init(lastAppliedOccurrence: Date? = nil) {
        self.lastAppliedOccurrence = lastAppliedOccurrence
    }

    public func decide(
        schedule: Schedule,
        now: Date,
        isPinned: Bool,
        calendar: Calendar = .current
    ) -> ScheduleDecision? {
        // A hand-sent message wins for the life of its pin. The transition is
        // deferred rather than lost: the occurrence is never recorded as
        // applied, so it still differs once the pin expires and takes effect
        // then. The rule describes what the board should show, and that is
        // still true an hour later.
        guard !isPinned else { return nil }
        guard let rule = schedule.activeRule(at: now, calendar: calendar) else { return nil }
        guard let occurrence = rule.mostRecentOccurrence(atOrBefore: now, calendar: calendar) else {
            return nil
        }
        guard occurrence != lastAppliedOccurrence else { return nil }
        return .apply(rule: rule, occurrence: occurrence)
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleApplicationTests`
Expected: PASS — 6 tests

- [ ] **Step 5: Give the coordinator a silent content path**

`applyDecoration` cannot do this job — it takes `[Int: TileColor]` and skips
tiles carrying the message. `apply(_ target: [Character])` is the content path,
but it fires `onTransitionStart`, which is what drives the sound. `.blank` needs
content applied *without* that callback, so thread a flag through.

Test first — create `RaptureBoardCore/Tests/RaptureBoardUITests/SilentApplyTests.swift`:

```swift
import Foundation
import Testing
@testable import RaptureBoardUI

@MainActor
struct SilentApplyTests {

    @Test func silentApplyDoesNotReportATransition() {
        let coordinator = BoardTransitionCoordinator()
        var reported = 0
        coordinator.onTransitionStart = { _ in reported += 1 }

        coordinator.apply(Array(repeating: Character("A"), count: 132), silent: true)
        #expect(reported == 0)
    }

    @Test func ordinaryApplyStillReportsATransition() {
        let coordinator = BoardTransitionCoordinator()
        var reported = 0
        coordinator.onTransitionStart = { _ in reported += 1 }

        coordinator.apply(Array(repeating: Character("A"), count: 132))
        #expect(reported == 1)
    }

    @Test func silentApplyStillChangesWhatTheTilesShow() {
        let coordinator = BoardTransitionCoordinator()
        let target = Array(repeating: Character("B"), count: 132)
        coordinator.apply(target, silent: true)
        #expect(coordinator.tiles.map(\.target) == target)
    }
}
```

Run: `swift test --package-path RaptureBoardCore --filter SilentApplyTests`
Expected: FAIL — no `silent:` parameter

Then in `BoardTransitionCoordinator.swift`, change the signature at line 94 to
`public func apply(_ target: [Character], silent: Bool = false)`, and guard the
`onTransitionStart?(transition.changedCount)` call at line 123 with
`if !silent`. Pass `silent` down to the per-tile `setTarget(_:silent:)` that
`FlipTileModel` already provides. The default keeps every existing call site
unchanged.

Run: `swift test --package-path RaptureBoardCore --filter SilentApplyTests`
Expected: PASS — 3 tests

- [ ] **Step 6: Wire it into the TV**

In `AmbientModeController.swift`, add a transient override that never touches configured state:

```swift
    /// Categories imposed by the active schedule rule, if any.
    ///
    /// Transient and never persisted. A rule that changes the pool must not
    /// rewrite the user's saved categories — otherwise they open the phone at
    /// noon to find their settings silently edited by a rule set weeks ago.
    var scheduledCategories: Set<QuoteCategory>?

    /// The pool actually used for rotation.
    var effectiveCategories: Set<QuoteCategory> { scheduledCategories ?? categories }
```

Then replace uses of `categories` inside `availableQuotes(now:)` with `effectiveCategories`. Leave every other reference to `categories` alone — those are the configured value.

In `BoardViewModel.swift`, add state beside `decorationLastChange`:

```swift
    private var schedule = Schedule.empty
    private var scheduleApplication = ScheduleApplication()
```

In `apply(_ record:)`, pick up the synced rules:

```swift
        schedule = record.schedule
```

Add the evaluation, and call it from `startRotation()`'s loop body, from `handleChangeNotification()`, and from `start()`:

```swift
    /// Re-evaluated on the rotation tick, on record change, and on foreground.
    /// Never fires like an alarm — it asks what should be showing now, which is
    /// why a TV switched on mid-window lands in the right state.
    private func evaluateSchedule(now: Date = Date()) {
        guard let decision = scheduleApplication.decide(
            schedule: schedule, now: now, isPinned: ambient.isPinned
        ) else { return }

        guard case .apply(let rule, let occurrence) = decision else { return }
        scheduleApplication.lastAppliedOccurrence = occurrence

        switch rule.action {
        case .show(let text):
            // Displayed, not written to `content`: the schedule must not edit
            // the record that stores it, and the phone must not report a
            // scheduled message as one someone sent.
            ambient.scheduledCategories = nil
            isScheduledMessageShowing = true
            show(text)

        case .ambient(let categories):
            ambient.scheduledCategories = categories
            isScheduledMessageShowing = false
            ambient.rotateSoon(now: now)

        case .blank:
            ambient.scheduledCategories = nil
            isScheduledMessageShowing = true
            // Silent: a board clacking to black at 11pm is the wrong behaviour,
            // and going dark is the one action whose purpose is getting out of
            // the way. Uses the silent path added in Step 5 — `applyDecoration`
            // is for colour and deliberately skips message tiles.
            coordinator.apply(Array(repeating: Character(" "), count: 132), silent: true)
        }
        publishStatus()
    }
```

Add the flag beside `hasShownFirstBoard`:

```swift
    /// A `.show` or `.blank` rule holds the board until the next transition,
    /// or ambient rotation would replace it within a minute.
    private var isScheduledMessageShowing = false
```

and guard the rotation loop body so it skips rotating while that is set.

- [ ] **Step 7: Build and check the suite**

Run: `./Scripts/ci.sh`
Expected: both targets build, full suite passes

- [ ] **Step 8: Commit**

```bash
git add RaptureBoardCore RaptureBoardTV
git commit -m "Apply the schedule on tvOS without touching saved settings"
```

---

### Task 7: Schedule list screen

**Files:**
- Create: `RaptureBoard/ScheduleListView.swift`
- Modify: `RaptureBoard/ComposerViewModel.swift`
- Modify: `RaptureBoard/MessageComposerView.swift`

**Interfaces:**
- Consumes: `Schedule`, `ScheduleRule`, `ScheduleAction`, `BoardPalette`
- Produces:
  - `ScheduleListView(model: ComposerViewModel)`
  - on `ComposerViewModel` — `private(set) var schedule: Schedule`, `func loadSchedule() async`, `func addRule(_:) async`, `func updateRule(_:) async`, `func deleteRule(_ id: UUID) async`, `func setRuleEnabled(_ id: UUID, _ enabled: Bool) async`
  - on `BoardRepository` — `func updateSchedule(_ schedule: Schedule) async throws`
  - on `ScheduleRule` — `var summary: String`

- [ ] **Step 1: Write the failing test**

Create `RaptureBoardCore/Tests/RaptureBoardCoreTests/ScheduleSummaryTests.swift`:

```swift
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleSummaryTests`
Expected: FAIL — no member `summary`

- [ ] **Step 3: Write minimal implementation**

Append to `ScheduleRule.swift`:

```swift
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleSummaryTests`
Expected: PASS — 5 tests

- [ ] **Step 5: Build the list screen**

Create `RaptureBoard/ScheduleListView.swift`. Follow `AmbientSettingsView.swift` for structure and spacing. Requirements:

- `NavigationStack` titled "Schedule", `BoardPalette.background` behind it, Done button dismissing the sheet.
- A header card on `BoardPalette.surface` showing what is active now and when it next changes, from `schedule.activeRule(at:)` and `schedule.nextTransition(after:)`, wrapped in `TimelineView(.periodic(from: .now, by: 30))`.
- Rules sorted by time of day. Each row: time (`.monospacedDigit()`), day summary, `rule.summary`, and a `Toggle` tinted `BoardPalette.connected` bound through `setRuleEnabled`.
- `.swipeActions` delete calling `deleteRule`.
- An empty state explaining that with no rules the board behaves exactly as it does now.
- A "＋ Add rule" button in ember (`BoardPalette.primaryAction`) presenting `ScheduleRuleEditorView` from Task 8.

On `ComposerViewModel`, add the state and the three mutators. These write
through `BoardRepository`, so `BoardRepository` needs an `updateSchedule(_:)`
alongside the existing `updateAmbientSettings(...)` — implement it in
`CloudBoardRepository` the same way, fetching, setting `record.schedule`, and
saving with the existing conflict-retry path.

```swift
    /// The synced schedule. Loaded with the rest of the record, not separately,
    /// so it cannot drift from what the TV is evaluating.
    private(set) var schedule = Schedule.empty
    private(set) var scheduleError: SyncError?

    func loadSchedule() async {
        guard let record = try? await repository.fetchActiveBoard() else { return }
        schedule = record.schedule
    }

    /// Mutate locally first so the list reacts immediately, then persist. On
    /// failure the local copy is rolled back rather than left lying about what
    /// the TV will actually do.
    private func mutate(_ change: (inout Schedule) -> Void) async {
        let previous = schedule
        var updated = schedule
        change(&updated)
        schedule = updated
        do {
            try await repository.updateSchedule(updated)
            scheduleError = nil
        } catch {
            schedule = previous
            scheduleError = SyncError(error)
        }
    }

    func addRule(_ rule: ScheduleRule) async {
        await mutate { $0.rules.append(rule) }
    }

    func updateRule(_ rule: ScheduleRule) async {
        await mutate { schedule in
            guard let index = schedule.rules.firstIndex(where: { $0.id == rule.id }) else { return }
            schedule.rules[index] = rule
        }
    }

    func deleteRule(_ id: UUID) async {
        await mutate { $0.rules.removeAll { $0.id == id } }
    }

    func setRuleEnabled(_ id: UUID, _ enabled: Bool) async {
        await mutate { schedule in
            guard let index = schedule.rules.firstIndex(where: { $0.id == id }) else { return }
            schedule.rules[index].isEnabled = enabled
        }
    }
```

In `MessageComposerView.swift`, add `@State private var showSchedule = false`, a `.sheet` presenting `ScheduleListView(model: model)`, and a calendar-glyph button beside the existing gear.

- [ ] **Step 6: Build and verify on the simulator**

Run: `xcodebuild build -project RaptureBoard.xcodeproj -scheme RaptureBoard -destination 'generic/platform=iOS'`
Then install and launch on the iPhone simulator, open the sheet, and confirm the empty state renders on the dark background with no layout warnings in the console.

- [ ] **Step 7: Commit**

```bash
git add RaptureBoardCore RaptureBoard
git commit -m "Add the schedule list screen"
```

---

### Task 8: Rule editor

**Files:**
- Create: `RaptureBoard/ScheduleRuleEditorView.swift`
- Modify: `RaptureBoard/ScheduleListView.swift` (present it)

**Interfaces:**
- Consumes: `ScheduleRule`, `DaySet`, `BoardPreviewView` (existing, `BoardPreviewView(draft:coloring:)`), `MessageDraft`
- Produces: `ScheduleRuleEditorView(rule: ScheduleRule?, onSave: (ScheduleRule) -> Void)` — `nil` rule means create

- [ ] **Step 1: Write the failing test**

Append to `ScheduleSummaryTests.swift`:

```swift
extension ScheduleSummaryTests {

    @Test func describesDaySetsInPlainLanguage() {
        #expect(DaySet.everyday.summary == "Every day")
        #expect(DaySet.weekdays.summary == "Weekdays")
        #expect(DaySet.weekends.summary == "Weekends")
        #expect(DaySet([.monday, .thursday]).summary == "Mon, Thu")
        #expect(DaySet([]).summary == "Never")
    }

    @Test func ordersDayAbbreviationsFromSunday() {
        #expect(DaySet([.friday, .monday]).summary == "Mon, Fri")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleSummaryTests`
Expected: FAIL — no member `summary` on `DaySet`

- [ ] **Step 3: Write minimal implementation**

Append to `DaySet.swift`:

```swift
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path RaptureBoardCore --filter ScheduleSummaryTests`
Expected: PASS — 7 tests

- [ ] **Step 5: Build the editor**

Create `RaptureBoard/ScheduleRuleEditorView.swift`:

- A repeat picker choosing `.daily` or `.once`. `.daily` shows day chips (S M T W T F S) plus Every day / Weekdays / Weekends shortcuts; `.once` shows a `DatePicker`.
- A time picker for `.daily`, bound to `minuteOfDay` via hour and minute components.
- An action picker: Show message / Ambient quotes / Dark board.
- When Show is selected, a `TextEditor` that uppercases as you type (match the composer, which does `model.text = $0.uppercased()`) feeding a live `BoardPreviewView`, so the exact 22×6 result is visible before saving and wrapping cannot surprise anyone.
- When Ambient is selected, optional category chips; none selected means "the board's configured pool" and must encode as `nil`, not as an empty set.
- Save in ember, disabled when a `.daily` rule has no days selected or a Show rule has empty text.
- Selected chips fill `BoardPalette.primaryAction`; unselected use `BoardPalette.surface`.

- [ ] **Step 6: Build and verify on the simulator**

Run: `xcodebuild build -project RaptureBoard.xcodeproj -scheme RaptureBoard -destination 'generic/platform=iOS'`
Then on the simulator: create a `.daily` weekday rule showing "TRASH DAY" at 07:00, confirm the preview matches the composer's rendering of the same text, save, and confirm the row appears with "Weekdays" and "Show “TRASH DAY”".

- [ ] **Step 7: Commit**

```bash
git add RaptureBoardCore RaptureBoard
git commit -m "Add the schedule rule editor"
```

---

### Task 9: Hardware verification and documentation

**Files:**
- Modify: `README.md`
- Modify: `Architecture/ADR-002-screen-policy.md`

- [ ] **Step 1: Deploy the CloudKit field**

In the CloudKit console, add `schedule` (String) to the `Board` record type in the Development environment. Confirm both apps sync a schedule between devices before continuing.

- [ ] **Step 2: Verify a transition fires**

On the phone create a `.daily` rule for two minutes from now showing "SCHEDULE TEST". Watch the TV. Expected: the board flips to the message audibly at the set minute.

- [ ] **Step 3: Verify pin precedence and deferral**

Send a message by hand with a five-minute pin, then create a rule due one minute later. Expected: the board keeps the hand-sent message, then flips to the scheduled one when the pin expires — deferred, not skipped.

- [ ] **Step 4: Verify the blank window is silent**

Create a `.blank` rule for one minute from now. Expected: the board goes dark with no sound.

- [ ] **Step 5: Verify computed state on launch**

With a blank window active, force-quit the TV app and reopen it. Expected: it opens dark rather than showing the previous message and then flipping.

- [ ] **Step 6: Verify saved settings are untouched**

Note the categories on the phone. Let an `.ambient(categories:)` rule fire. Reopen the phone's ambient settings. Expected: the configured categories are unchanged.

- [ ] **Step 7: Document it**

Add a Scheduling paragraph to `README.md` covering transition-point semantics and the tvOS-suspension reason behind them. Add a line to `ADR-002-screen-policy.md` noting that a scheduled `.blank` window is now the strongest burn-in mitigation available and is silent by design.

- [ ] **Step 8: Commit**

```bash
git add README.md Architecture/ADR-002-screen-policy.md
git commit -m "Document board scheduling"
```

---

## Deferred

**Calendar integration.** Its own spec. EventKit on the phone, with Foundation Models condensing event titles to fit 132 cells. Verified 2026-07-26 that Foundation Models is **not** available on tvOS — Apple lists iOS, iPadOS, Mac Catalyst, macOS and visionOS at 26.0, watchOS at 27.0 — so the phone must read and condense, sending fitted text to a TV that stays a display. This schedule model is the substrate it would build on.
