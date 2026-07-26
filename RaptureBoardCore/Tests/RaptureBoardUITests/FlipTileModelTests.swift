import Foundation
import Testing
@testable import RaptureBoardCore
@testable import RaptureBoardUI

@MainActor
struct FlipTileModelTests {

    /// Poll until the tile reports fully settled on its target, or fail after
    /// a generous timeout (worst case is a near-full wheel rotation).
    private func waitUntilSettled(_ model: FlipTileModel, timeout: TimeInterval = 12) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if model.phase == .idle && model.settled == model.target { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func settlesOnASingleTarget() async {
        let model = FlipTileModel(glyph: "A", stepDuration: 0.09)
        model.setTarget("D")
        await waitUntilSettled(model)
        #expect(model.settled == "D")
        #expect(model.phase == .idle)
        #expect(model.incoming == nil)
    }

    @Test func newestTargetWinsAfterRapidInterruptions() async {
        let model = FlipTileModel(glyph: "A", stepDuration: 0.09)
        let wheel = CharacterWheel.standard

        // Fire many targets at hostile intervals; the last one must win.
        var final: Character = "A"
        for i in 0..<40 {
            let glyph = wheel.glyphs[(i * 7 + 3) % wheel.glyphs.count]
            final = glyph
            model.setTarget(glyph)
            try? await Task.sleep(for: .milliseconds([0, 5, 40, 90][i % 4]))
        }
        await waitUntilSettled(model)
        #expect(model.settled == final)
        #expect(model.target == final)
        #expect(model.phase == .idle)
    }

    @Test func repeatingCurrentTargetDoesNotResettle() async {
        let model = FlipTileModel(glyph: "M", stepDuration: 0.09)
        model.setTarget("M")
        await waitUntilSettled(model)
        #expect(model.settled == "M")
        #expect(model.phase == .idle)
    }

    @Test func emojiTargetIsShownRatherThanBlanked() async {
        // Emoji aren't on the wheel but are valid tile content.
        let model = FlipTileModel(glyph: "A", stepDuration: 0.09)
        model.setTarget("😀")
        await waitUntilSettled(model)
        #expect(model.settled == "😀")
    }

    @Test func genuinelyUnknownGlyphStillFallsBackToBlank() async {
        let model = FlipTileModel(glyph: "A", stepDuration: 0.09)
        model.setTarget("±")
        await waitUntilSettled(model)
        #expect(model.settled == " ")
    }

    @Test func reduceMotionStillReachesTarget() async {
        let model = FlipTileModel(glyph: "A", stepDuration: 0.09)
        model.reduceMotion = true
        model.setTarget("Q")
        await waitUntilSettled(model)
        #expect(model.settled == "Q")
        #expect(model.phase == .idle)
    }
}
