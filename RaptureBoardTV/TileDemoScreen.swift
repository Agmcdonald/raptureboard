#if DEBUG
import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Milestone 3 isolated demo: one production-quality tile, plus stress
/// controls proving repeated transitions and mid-flight interruption always
/// settle on the newest target. Launch with env TILE_DEMO=1.
struct TileDemoScreen: View {
    @State private var model = FlipTileModel(glyph: "A")
    @State private var impacts = 0
    @State private var stressResult = "—"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tileSize = CGSize(width: 300, height: 405)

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
                Button("A") { model.setTarget("A") }
                Button("F") { model.setTarget("F") }
                Button("Z") { model.setTarget("Z") }
                Button("Random") { model.setTarget(CharacterWheel.standard.glyphs.randomElement()!) }
                Button("Stress 100") { Task { await stress() } }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BoardPalette.background.ignoresSafeArea())
        .onAppear {
            model.reduceMotion = reduceMotion
            model.onImpact = { impacts += 1 }
            if ProcessInfo.processInfo.environment["TILE_DEMO_AUTO"] == "1" {
                Task { await autoRun() }
            }
        }
    }

    /// Hands-free viewing loop: slow, clearly separated single flips so the
    /// flip speed is easy to watch and judge. Repeats until the view goes away.
    private func autoRun() async {
        let sequence: [Character] = ["F", "A", "R", "5", " ", "Z", "3", "A"]
        var index = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.5))
            model.setTarget(sequence[index % sequence.count])
            index += 1
        }
    }

    /// 100 rapid target changes at hostile intervals; the tile must end
    /// settled on the final target with no stale animation state.
    private func stress() async {
        stressResult = "RUNNING"
        var final: Character = "A"
        for i in 0..<100 {
            let glyph = CharacterWheel.standard.glyphs.randomElement()!
            final = glyph
            model.setTarget(glyph)
            // Mix of instant replacement, mid-half-step, and mid-journey.
            try? await Task.sleep(for: .milliseconds([0, 5, 30, 60, 140][i % 5]))
        }
        // Wait out the longest possible remaining journey, then verify.
        try? await Task.sleep(for: .seconds(8))
        stressResult = (model.settled == final && model.target == final) ? "PASS" : "FAIL"
    }
}
#endif
