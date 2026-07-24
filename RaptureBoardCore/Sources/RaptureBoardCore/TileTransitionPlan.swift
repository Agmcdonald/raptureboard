import Foundation

/// The complete, precomputed journey for one tile: which glyphs it steps
/// through and how fast. Pure data so the animation layer just replays it.
public struct TileTransitionPlan: Equatable, Sendable {
    /// Design-locked motion range (Design/DESIGN.md): 90–140 ms per step.
    public static let stepDurationRange: ClosedRange<TimeInterval> = 0.090...0.140
    /// Tuned from 110 ms after review — 25% slower so each flip reads clearly.
    public static let defaultStepDuration: TimeInterval = 0.138

    /// Glyphs flipped through, destination last. Empty means nothing to do.
    public let steps: [Character]
    /// Seconds per flap step, clamped to `stepDurationRange`.
    public let stepDuration: TimeInterval

    public var totalDuration: TimeInterval {
        Double(steps.count) * stepDuration
    }

    public init(
        from: Character,
        to: Character,
        wheel: CharacterWheel = .standard,
        stepDuration: TimeInterval = TileTransitionPlan.defaultStepDuration
    ) {
        self.steps = wheel.steps(from: from, to: to)
        self.stepDuration = min(
            max(stepDuration, Self.stepDurationRange.lowerBound),
            Self.stepDurationRange.upperBound
        )
    }
}
