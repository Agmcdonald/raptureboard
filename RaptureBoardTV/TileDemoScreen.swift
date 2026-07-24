#if DEBUG
import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Milestone 3 isolated demo: one production-quality tile, plus stress
/// controls proving repeated transitions and mid-flight interruption always
/// settle on the newest target. Launch with env TILE_DEMO=1 (and
/// TILE_DEMO_AUTO=1 to hands-free cycle clean flips for judging the speed).
struct TileDemoScreen: View {
    @State private var model = FlipTileModel(glyph: "A")
    @State private var impacts = 0
    @State private var stressResult = "—"
    @State private var autoTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tileSize = CGSize(width: 300, height: 405)
    private let wheel = CharacterWheel.standard

    var body: some View {
        VStack(spacing: 48) {
            FlipTileView(model: model, size: tileSize)

            Text("target \(String(model.target))   settled \(String(model.settled))   impacts \(impacts)")
                .font(.system(.title3, design: .monospaced))
                .foregroundStyle(BoardPalette.glyph)

            Text("stress: \(stressResult)")
                .font(.system(.title3, design: .monospaced))
                .foregroundStyle(stressResult == "PASS" ? BoardPalette.connected : BoardPalette.primaryAction)

            HStack(spacing: 24) {
                Button("A") { manual("A") }
                Button("F") { manual("F") }
                Button("Z") { manual("Z") }
                Button("Random") { manual(wheel.glyphs.randomElement()!) }
                Button("Stress 100") {
                    autoTask?.cancel()
                    Task { await stress() }
                }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BoardPalette.background.ignoresSafeArea())
        .onAppear {
            model.reduceMotion = reduceMotion
            model.onImpact = { impacts += 1 }
            if ProcessInfo.processInfo.environment["TILE_DEMO_AUTO"] == "1" {
                autoTask = Task { await autoRun() }
            }
        }
        .onDisappear { autoTask?.cancel() }
    }

    private func manual(_ glyph: Character) {
        autoTask?.cancel()
        model.setTarget(glyph)
    }

    /// Hands-free viewing loop. Each flip is a modest FORWARD reel (a fixed
    /// hop along the wheel), and we wait for it to fully settle before firing
    /// the next — so flips never interrupt each other and read cleanly. This
    /// is the loop for judging step speed.
    private func autoRun() async {
        var index = wheel.glyphs.firstIndex(of: model.settled) ?? 0
        let hop = 6 // ~6 steps ≈ a satisfying, legible mechanical reel
        while !Task.isCancelled {
            index = (index + hop) % wheel.glyphs.count
            model.setTarget(wheel.glyphs[index])
            await awaitSettled()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Suspends until the tile has fully settled on its current target, or the
    /// task is cancelled.
    private func awaitSettled() async {
        while !Task.isCancelled {
            if model.phase == .idle && model.settled == model.target { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// 100 rapid target changes at hostile intervals; the tile must end
    /// settled on the newest target with no stale animation state.
    private func stress() async {
        stressResult = "RUNNING"
        var final: Character = model.settled
        for i in 0..<100 {
            let glyph = wheel.glyphs.randomElement()!
            final = glyph
            model.setTarget(glyph)
            // Mix of instant replacement, mid-half-step, and mid-journey.
            try? await Task.sleep(for: .milliseconds([0, 5, 30, 60, 140][i % 5]))
        }
        // Wait out the worst-case remaining reel (a near-full wheel rotation)
        // plus a margin, scaled to the current step duration.
        let worstCase = Double(wheel.glyphs.count) * TileTransitionPlan.defaultStepDuration + 2
        try? await Task.sleep(for: .seconds(worstCase))
        stressResult = (model.settled == final && model.target == final) ? "PASS" : "FAIL"
    }
}
#endif
