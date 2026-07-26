import Foundation
import RaptureBoardCore
import SwiftUI

/// Drives one tile through mechanical wheel steps. All state lives here — the
/// view is a pure function of it — and cancellation is explicit: a new target
/// cancels the running journey, keeps whatever is currently visible, and
/// replans from there. The final settled glyph always equals the last target.
@Observable
@MainActor
public final class FlipTileModel {

    public enum Phase: Equatable, Sendable {
        /// Nothing moving; `settled` fills the tile.
        case idle
        /// Top flap of `settled` falling; `incoming` top half already behind it.
        case topFalling
        /// Bottom flap of `incoming` landing over `settled`'s bottom half.
        case bottomLanding
    }

    public private(set) var settled: Character
    public private(set) var incoming: Character?
    public private(set) var phase: Phase = .idle
    public private(set) var target: Character

    /// Rotation of the falling top flap (0 → -90) and landing bottom flap
    /// (90 → 0), mutated inside `withAnimation` so the render server tweens.
    public private(set) var topFlapAngle: Double = 0
    public private(set) var bottomFlapAngle: Double = 90

    /// Fired at each step's midpoint — the mechanical impact — for audio (M5).
    public var onImpact: (@MainActor () -> Void)?
    /// When true (Reduce Motion), transitions crossfade instead of flipping.
    public var reduceMotion = false

    private let wheel: CharacterWheel
    private let stepDuration: TimeInterval
    private var journey: Task<Void, Never>?

    public init(
        glyph: Character = " ",
        wheel: CharacterWheel = .standard,
        stepDuration: TimeInterval = TileTransitionPlan.defaultStepDuration
    ) {
        self.settled = glyph
        self.target = glyph
        self.wheel = wheel
        self.stepDuration = stepDuration
    }

    public var halfStepDuration: TimeInterval { stepDuration / 2 }

    /// Snap straight to a glyph with no animation — for cache-first startup
    /// (Milestone 6) and resets, where replaying flips would be wrong.
    public func setImmediately(_ glyph: Character) {
        let destination = (wheel.glyphs.contains(glyph) || glyph.isEmojiGlyph) ? glyph : " "
        journey?.cancel()
        journey = nil
        settled = destination
        target = destination
        incoming = nil
        phase = .idle
        topFlapAngle = 0
        bottomFlapAngle = 90
    }

    /// Flip to `glyph` without sounding.
    ///
    /// Used for decorative flips of unused tiles. The click means "the board is
    /// telling you something"; decoration that clicked would make the audio
    /// meaningless.
    public func setTargetSilently(_ glyph: Character) {
        setTarget(glyph, silent: true)
    }

    public func setTarget(_ glyph: Character) {
        setTarget(glyph, silent: false)
    }

    private func setTarget(_ glyph: Character, silent: Bool) {
        // Emoji aren't on the wheel but are legitimate tile content, so they
        // must not be flattened to blank the way an unknown glyph is.
        let destination = (wheel.glyphs.contains(glyph) || glyph.isEmojiGlyph) ? glyph : " "
        guard destination != target || settled != target else {
            target = destination
            return
        }
        target = destination
        journey?.cancel()
        journey = Task { await run(to: destination, silent: silent) }
    }

    private func run(to destination: Character, silent: Bool = false) async {
        // Adopt whatever the cancelled journey left visible: a glyph mid-fall
        // counts as arrived, since its top flap already covered the old one.
        if let incoming {
            settled = incoming
            self.incoming = nil
        }
        phase = .idle
        topFlapAngle = 0
        bottomFlapAngle = 90

        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.25)) { settled = destination }
            return
        }

        for next in TileTransitionPlan(from: settled, to: destination, wheel: wheel, stepDuration: stepDuration).steps {
            if Task.isCancelled { return }
            incoming = next
            phase = .topFalling
            topFlapAngle = 0
            bottomFlapAngle = 90
            withAnimation(.easeIn(duration: halfStepDuration)) {
                topFlapAngle = -90
            }
            try? await Task.sleep(for: .seconds(halfStepDuration))
            if Task.isCancelled { return }

            if !silent { onImpact?() }
            phase = .bottomLanding
            withAnimation(.easeOut(duration: halfStepDuration)) {
                bottomFlapAngle = 0
            }
            try? await Task.sleep(for: .seconds(halfStepDuration))
            if Task.isCancelled { return }

            settled = next
            incoming = nil
            phase = .idle
        }
    }
}
