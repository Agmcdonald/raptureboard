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

    @Test func silentApplyStillChangesWhatTheTilesShow() async {
        // `currentCells` updates synchronously regardless of `silent` — that
        // alone would pass even against a silent path that never moved a
        // tile. Assert the actual effect instead: await settle and check
        // what the tiles rendered, in the same style as
        // `silentApplyHonoursTheConcurrencyCap` below.
        let coordinator = BoardTransitionCoordinator()
        let target = Array(repeating: Character("B"), count: 132)
        coordinator.apply(target, silent: true)

        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if coordinator.tiles.map(\.settled) == target && !coordinator.isAnimating { break }
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(coordinator.tiles.map(\.settled) == target)
        #expect(!coordinator.isAnimating)
    }

    @Test func silentApplyHonoursTheConcurrencyCap() async {
        // Production-like timing and a low cap, mirroring StuckTileTests: a
        // cap high enough to reel every tile in one breath would hide the
        // bug finding #3 is about (every non-space tile of a `.blank`
        // reeling in a single main-actor turn, defeating `maxConcurrent`'s
        // purpose of protecting frame rate on Apple TV hardware).
        let coordinator = BoardTransitionCoordinator(stepDuration: 0.09, maxConcurrent: 8)
        let target = Array(repeating: Character("B"), count: 132)
        coordinator.apply(target, silent: true)

        var maxConcurrentlyReeling = 0
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            let reeling = coordinator.tiles.filter { $0.phase != .idle }.count
            maxConcurrentlyReeling = max(maxConcurrentlyReeling, reeling)
            if coordinator.tiles.map(\.settled) == target && !coordinator.isAnimating { break }
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(coordinator.tiles.map(\.settled) == target)
        #expect(!coordinator.isAnimating)
        #expect(maxConcurrentlyReeling > 0)
        #expect(maxConcurrentlyReeling <= 8)
    }
}
