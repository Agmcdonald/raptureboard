import Foundation
import Testing
@testable import RaptureBoardCore

/// Guards the bug found on 2026-07-24: audio stopped several seconds before the
/// tiles did, because a dense transition was voiced by the fixed 2.60 s bed
/// with per-flap clicks suppressed.
///
/// The real transitions below run 6.4–7.8 s, so no fixed-length recording can
/// cover them. Clicks must therefore always play — they are fired by flap
/// impacts, so their coverage is the transition's own duration by construction.
struct TransitionAudioCoverageTests {

    static let bedLength: TimeInterval = 2.60

    /// Realistic messages, and how long the board actually keeps moving.
    static func measuredTransitions() -> [(label: String, changed: Int, duration: TimeInterval)] {
        let formatter = BoardFormatter()
        let wheel = CharacterWheel.standard
        let step = TileTransitionPlan.defaultStepDuration
        let options = BoardFormatter.Options(horizontalAlignment: .center, verticalAlignment: .middle)

        let messages = [
            "THE FUTURE BELONGS TO THOSE WHO BELIEVE IN THE BEAUTY OF THEIR DREAMS\n- ELEANOR ROOSEVELT",
            "STAY HUNGRY\nSTAY FOOLISH",
            "SO IT GOES",
            "ARRIVING NOW\nGATE 22\nRAPTUREBOARD",
        ]

        var out: [(String, Int, TimeInterval)] = []
        var current = formatter.format("", options: options).flatCells
        for message in messages {
            let target = formatter.format(message, options: options).flatCells
            let transition = BoardTransition(from: current, to: target, wave: .leftToRight)
            let longest = transition.steps
                .map { wheel.steps(from: $0.from, to: $0.to).count }
                .max() ?? 0
            out.append((
                String(message.prefix(20)),
                transition.changedCount,
                Double(longest) * step
            ))
            current = target
        }
        return out
    }

    @Test func realTransitionsOutlastTheBed() {
        // Establishes the premise: this is why the bed alone was never enough.
        for t in Self.measuredTransitions() {
            #expect(t.duration > Self.bedLength, "\(t.label) ran \(t.duration)s")
        }
    }

    @Test func clicksCoverEveryRealTransitionEndToEnd() {
        let policy = SoundPolicy.standard
        for t in Self.measuredTransitions() {
            let voicing = policy.voicing(changedTiles: t.changed)
            // Clicks are impact-driven, so "covered" means they are enabled at
            // all — their last strike is the board's last flap.
            #expect(voicing.playsClicks, "\(t.label) (\(t.changed) tiles) would fall silent mid-transition")
        }
    }

    @Test func worstCaseSingleTileReelFarOutlastsTheBed() {
        let worst = Double(CharacterWheel.standard.glyphs.count - 1)
            * TileTransitionPlan.defaultStepDuration
        #expect(worst > 7.0)
        #expect(worst > Self.bedLength * 2.5)
        // A tile reeling nearly the whole wheel must still click the whole way.
        #expect(SoundPolicy.standard.voicing(changedTiles: 132).playsClicks)
    }
}
