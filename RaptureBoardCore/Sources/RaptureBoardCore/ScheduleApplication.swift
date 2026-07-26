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
