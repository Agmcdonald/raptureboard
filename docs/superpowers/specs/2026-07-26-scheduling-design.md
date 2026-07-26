# Board scheduling — design

Status: approved 2026-07-26. Supersedes nothing.

## Problem

The board shows whatever was last sent, rotating through ambient quotes when
nobody is sending anything. There is no way to say "show this at 7am", "go back
to random after 9", or "stay dark overnight". Everything is manual and immediate.

## Shape of the solution

A schedule is a list of **transition points**: at a given time, do a given
thing. The board holds that state until the next transition, like a thermostat.

Transition points rather than time windows is the load-bearing decision. Windows
would need overlap resolution, a priority concept for the user to learn, and a
UI explaining why one rule beat another. Transitions need none of that:

- Overnight blanking is not a special case — a rule at 23:00 → blank and one at
  06:00 → ambient, with the midnight wrap falling out of the arithmetic.
- There is nothing to resolve, because exactly one rule is most recent.
- The TV computes *what should be showing now* rather than replaying a queue, so
  "the TV was off when the rule fired" needs no handling. It is not a missed
  event; it is simply not the current state.

That last point matters more than it looks. tvOS suspends background apps, and
the silent CloudKit push only wakes the app briefly, so a schedule cannot fire
like an alarm. Any design that depends on the TV being awake at a specific
instant is wrong. This one does not.

## Model

Pure, `Codable`, in `RaptureBoardCore`.

```swift
public enum ScheduleAction: Equatable, Sendable, Codable {
    case show(String)
    case ambient(categories: Set<QuoteCategory>?)  // nil = the board's configured pool
    case blank
}

public enum ScheduleRecurrence: Equatable, Sendable, Codable {
    case once(Date)                             // absolute instant
    case daily(days: DaySet, minuteOfDay: Int)  // local wall clock
}

public struct ScheduleRule: Equatable, Sendable, Codable, Identifiable {
    public var id: UUID
    public var recurrence: ScheduleRecurrence
    public var action: ScheduleAction
    public var isEnabled: Bool
    public var label: String?
}
```

Changing the quote pool is folded into `.ambient(categories:)` rather than given
its own case, because changing the pool *is* going ambient — with a different
deck.

`DaySet` is an `OptionSet` over weekdays with `.everyday`, `.weekdays`, and
`.weekends` conveniences. Note `Calendar` numbers weekdays from 1 = Sunday; the
mapping is the type's job, not its callers'.

## Evaluation

Everything reduces to one function:

```swift
func mostRecentOccurrence(of rule: ScheduleRule,
                          atOrBefore now: Date,
                          calendar: Calendar) -> Date?
```

`.once` yields its date if that date has passed. `.daily` walks back at most
seven days for the last matching weekday and builds that day's instant. Both
kinds therefore answer the same question — "when did this last fire?" — and the
active rule is whichever answer is latest.

One code path for both recurrence kinds is what makes recurring-on-top-of-one-off
cheap: a third kind means implementing this one function.

```swift
public struct Schedule: Equatable, Sendable, Codable {
    public var rules: [ScheduleRule]
    public func activeRule(at: Date, calendar: Calendar) -> ScheduleRule?
    public func nextTransition(after: Date, calendar: Calendar) -> (Date, ScheduleRule)?
}
```

### Rules that follow from this

**Ties resolve by `id`.** Not by array order. CloudKit merges can reorder the
array, and two devices disagreeing about what is on the board would be a
miserable bug to reproduce. UUID comparison is arbitrary but identical
everywhere.

**No matching rule is a no-op.** An empty or not-yet-started schedule leaves the
board behaving exactly as it does today. Scheduling is purely additive and
cannot break an existing setup.

**Transitions apply once.** The TV records the occurrence it last applied and
acts only when that value changes, or the board would re-flip every tick.

**Wall clock for recurring, absolute for one-off.** `.daily` stores minute-of-day
so 07:00 stays 7am across daylight saving and wherever the TV is. `.once` stores
a real instant, because "8pm on the 14th" names a moment. The asymmetry is
deliberate.

**`.blank` is silent.** Every other scheduled change is audible — it is a real
content change. A board clacking to black at 11pm in a quiet house is the wrong
behaviour, and going dark is the one action whose purpose is getting out of the
way.

## Sync

Rules JSON-encode into one string field, `schedule`, on the existing
`active-board` record — the approach `encodedCategories` already uses. No new
record type, no zone change, and existing conflict resolution applies unchanged.
`CloudKitSchema.md` gains the field and it deploys to Production with the rest.

Decoding is **per rule, not all-or-nothing**. An unparseable rule is skipped and
the others still work. Without this, shipping a new action type to the phone
would wipe the schedule on every TV that had not yet updated.

## Application on tvOS

Re-evaluate on the rotation tick, on record change, and on foreground. Guards in
order: skip if pinned, skip if the occurrence matches the last applied, else
apply.

**Pin precedence.** A hand-sent message already pins, so scheduled transitions
simply respect the existing pin. A note to the family does not get wiped four
minutes later by a forgotten rule, and no new mechanism is needed to achieve it.

A transition that comes due while pinned is **deferred, not lost**. This falls
out of the two guards rather than needing its own logic: the occurrence is never
applied while pinned, so it still differs from the last-applied value once the
pin expires, and the next evaluation applies it. A rule due at 6pm under a pin
until 7pm takes effect at 7pm. This is the right behaviour — the rule describes
what the board should show, and that is still true an hour later — but it is a
consequence worth asserting in a test rather than leaving to chance.

**A schedule never writes back into saved settings.** This is the subtle failure
mode. A 7am rule setting the pool to motivational is a *transient override*
until the next transition, not an edit to `ambientCategories`. Otherwise you
open the phone at noon, find your categories silently rewritten by a rule set
weeks ago, and cannot tell what did it. The ambient controller gains an
effective-value notion — override first, configured value otherwise — and never
mutates the configured value.

The same holds for `.show`: the TV displays the text but does not write it to
`content`, or the schedule would be editing the record that stores it, and the
phone would misreport a scheduled message as one someone sent. The record keeps
the last hand-sent message; what is actually on screen already travels through
`BoardStatus.displayedText`, which drives the phone's "On your board now" card.

**`.show` suspends rotation** until the next transition, or ambient would rotate
the scheduled message away within a minute. A `.show` with no rule after it
therefore holds the board until the next day's rule — correct thermostat
behaviour, and the reason a `.show` is normally paired with a later `.ambient`.

**Launch and wake evaluate immediately**, so a TV switched on at 3am mid-blank
shows a dark board rather than last night's message followed by a flip.

## Phone UI

A Schedule screen off the gear menu, beside Ambient settings rather than inside
it — the ambient sheet is already dense and scheduling is its own concern.

- **List:** rules sorted by time of day; each row shows time, days, a
  plain-language action summary, and an enable toggle. A header states what is
  active now and when it next changes. Swipe to delete.
- **Editor:** time picker, day chips (S M T W T F S plus Everyday / Weekdays /
  Weekends), action picker. `.show` wires its text field into the existing
  `BoardPreviewView`, so the exact 22×6 result is visible before saving and
  wrapping cannot surprise anyone.
- Locked tokens throughout: ember for the primary action, surface cards, sage
  for enabled states.

## Testing

Core evaluation is pure, so it is TDD in `RaptureBoardCore` like everything else.

- `.once` before, exactly at, and after the boundary
- `.daily` earlier today; wrapping to a previous matching weekday; today not in
  the set
- overnight blank — 23:00 blank plus 06:00 ambient, assert blank at 02:00
- latest occurrence wins across several rules
- **tie-break is order-independent** — shuffle the array, expect the same answer
- disabled rules excluded; empty schedule returns nil
- a 07:00 daily rule stays 07:00 across spring-forward
- `nextTransition` correctness
- `Codable` round trip; a rule with an unknown action decodes as skip-that-one

View-model integration tests for the four hazards above: pinned suppresses
application, a transition deferred by a pin still applies once the pin expires,
the same occurrence does not re-apply, and a category override leaves saved
settings untouched.

Hardware check: a rule two minutes out, and a blank window set around the
current time.

## Out of scope

**Calendar integration.** Viable and worth doing next, as its own spec:
EventKit on the phone, with the Foundation Models on-device model condensing
event titles to fit 132 cells. Verified 2026-07-26 that Foundation Models is
**not available on tvOS** — Apple lists iOS, iPadOS, Mac Catalyst, macOS and
visionOS at 26.0, watchOS at 27.0. So the phone must do the reading and the
condensing and send fitted text, leaving the TV a display. That matches the
existing split. This schedule model is what such a feature would build on.

**Time windows with priority.** Deliberately rejected above. Revisit only if
real use demands overlapping rules, and note the sync format would change.
