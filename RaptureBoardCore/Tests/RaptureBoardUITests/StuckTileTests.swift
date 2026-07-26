import Foundation
import Testing
@testable import RaptureBoardCore
@testable import RaptureBoardUI

/// Guards the bug where a tile kept showing a stale glyph forever.
///
/// `apply` recorded the new target immediately, then cancelled the running
/// schedule. Any tile the cancelled run had not reached yet still displayed its
/// old glyph — but the coordinator believed it had already changed, so every
/// later diff compared the tile as unchanged and skipped it. One interrupted
/// transition could leave a letter stranded on screen indefinitely.
@MainActor
struct StuckTileTests {

    /// Production-like: a concurrency cap and a real stagger, so an early
    /// interruption genuinely leaves tiles the cancelled schedule never reached.
    /// A cap high enough to start every tile at once would hide the bug.
    private func coordinator() -> BoardTransitionCoordinator {
        BoardTransitionCoordinator(stepDuration: 0.09, stagger: 0.03, maxConcurrent: 8)
    }

    private func cells(_ text: String) -> [Character] {
        BoardFormatter().format(text, options: .message).flatCells
    }

    private func waitForBoard(
        _ c: BoardTransitionCoordinator,
        toShow target: [Character],
        timeout: TimeInterval = 25
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if c.tiles.map(\.settled) == target && !c.isAnimating { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func interruptedTransitionLeavesNoStaleTiles() async {
        let c = coordinator()
        // Long reel, then interrupt almost immediately so most tiles are never
        // reached by the cancelled schedule.
        c.apply(cells("IF I HAVE SEEN FURTHER IT IS BY STANDING ON THE SHOULDERS OF GIANTS"))
        try? await Task.sleep(for: .milliseconds(30))
        let final = cells("SO IT GOES")
        c.apply(final)

        await waitForBoard(c, toShow: final)
        let displayed = c.tiles.map(\.settled)
        #expect(displayed == final, "stale glyphs left behind: \(String(displayed))")
    }

    @Test func repeatedInterruptionsStillConverge() async {
        let c = coordinator()
        let messages = [
            "IF I HAVE SEEN FURTHER IT IS BY STANDING ON THE SHOULDERS OF GIANTS",
            "NOTHING IN LIFE IS TO BE FEARED",
            "STAY HUNGRY STAY FOOLISH",
            "THE FINAL BOARD",
        ]
        for message in messages {
            c.apply(cells(message))
            try? await Task.sleep(for: .milliseconds(25))
        }
        let final = cells("THE FINAL BOARD")
        await waitForBoard(c, toShow: final)
        #expect(c.tiles.map(\.settled) == final)
    }

    @Test func aTileNudgedOutOfSyncIsCorrectedByTheNextApply() async {
        let c = coordinator()
        let first = cells("HELLO")
        c.apply(first)
        await waitForBoard(c, toShow: first)

        // Simulate a tile that fell out of step with the model.
        c.tiles[3].setImmediately("Z")
        #expect(c.tiles[3].settled == "Z")

        // Applying the very same content must still repair it — the diff has to
        // compare against what the tiles actually show, not what we assumed.
        c.apply(first)
        await waitForBoard(c, toShow: first)
        #expect(c.tiles.map(\.settled) == first)
    }

    @Test func unsupportedGlyphsDoNotStrandTiles() async {
        // The tile maps an unrenderable glyph to blank, so the model's idea of
        // the cell and the tile's own target legitimately differ. That must not
        // be mistaken for a pending change on every future diff.
        let c = coordinator()
        let target = cells("A±B")
        c.apply(target)
        await waitForBoard(c, toShow: c.tiles.map(\.target))
        let settled = c.tiles.map(\.settled)
        #expect(settled == c.tiles.map(\.target))
        #expect(!c.isAnimating)
    }
}
