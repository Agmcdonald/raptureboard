import Foundation
import Testing
@testable import RaptureBoardCore
@testable import RaptureBoardUI

@MainActor
struct BoardTransitionCoordinatorTests {

    private func makeCoordinator() -> BoardTransitionCoordinator {
        // Fast steps and generous concurrency so tests run quickly.
        BoardTransitionCoordinator(stepDuration: 0.09, stagger: 0.005, maxConcurrent: 132)
    }

    private func cells(_ text: String) -> [Character] {
        let formatter = BoardFormatter()
        return formatter.format(text).flatCells
    }

    private func waitForBoard(_ c: BoardTransitionCoordinator, toShow target: [Character], timeout: TimeInterval = 20) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if c.tiles.map(\.settled) == target && !c.isAnimating { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func boardConvergesOnAppliedMessage() async {
        let c = makeCoordinator()
        let target = cells("HELLO WORLD")
        c.apply(target)
        await waitForBoard(c, toShow: target)
        #expect(c.tiles.map(\.settled) == target)
        #expect(!c.isAnimating)
    }

    @Test func setImmediatelySnapsWithoutAnimating() async {
        let c = makeCoordinator()
        let target = cells("INSTANT")
        c.setImmediately(target)
        #expect(c.tiles.map(\.settled) == target)
        #expect(!c.isAnimating)
    }

    @Test func unchangedApplyDoesNotAnimate() async {
        let c = makeCoordinator()
        let target = cells("STATIC")
        c.setImmediately(target)

        var completions = 0
        c.onComplete = { completions += 1 }
        c.apply(target) // identical -> no work
        #expect(!c.isAnimating)
        #expect(completions == 1)
    }

    @Test func onlyChangedTilesLeaveTheirStartingGlyph() async {
        let c = makeCoordinator()
        c.setImmediately(cells("HELLO"))
        // Capture identity of an unchanged tile's model to ensure it never moved.
        let unchangedIndex = 4 // 'O'
        c.apply(cells("JELLO")) // only index 0 changes H->J
        // Immediately after apply, unchanged tile is already correct and idle.
        #expect(c.tiles[unchangedIndex].settled == "O")
        #expect(c.tiles[unchangedIndex].phase == .idle)
        await waitForBoard(c, toShow: cells("JELLO"))
        #expect(c.tiles[0].settled == "J")
    }

    @Test func newestMessageWinsAcrossRapidApplies() async {
        let c = makeCoordinator()
        let messages = ["ALPHA", "BETA GAMMA", "DELTA", "THE FINAL BOARD STATE"]
        for m in messages {
            c.apply(cells(m))
            try? await Task.sleep(for: .milliseconds(40)) // interrupt mid-transition
        }
        let final = cells("THE FINAL BOARD STATE")
        await waitForBoard(c, toShow: final)
        #expect(c.tiles.map(\.settled) == final)
        #expect(!c.isAnimating)
    }

    @Test func completionFiresAfterBoardSettles() async {
        let c = makeCoordinator()
        var completed = false
        c.onComplete = { completed = true }
        let target = cells("DONE")
        c.apply(target)
        await waitForBoard(c, toShow: target)
        // Give the drain loop a beat to fire completion.
        try? await Task.sleep(for: .milliseconds(60))
        #expect(completed)
    }
}
