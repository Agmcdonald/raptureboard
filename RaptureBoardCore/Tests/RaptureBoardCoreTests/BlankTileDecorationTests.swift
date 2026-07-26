import Foundation
import Testing
@testable import RaptureBoardCore

struct BlankTileDecorationTests {

    let decoration = BlankTileDecoration(isEnabled: true, interval: 45, tilesPerCycle: 6)
    let epoch = Date(timeIntervalSinceReferenceDate: 3_000_000)
    /// A realistic set: a message occupies the middle, leaving most tiles blank.
    let blanks = Array(0..<40) + Array(92..<132)

    // MARK: Scheduling

    @Test func disabledDecorationNeverAdvances() {
        let off = BlankTileDecoration(isEnabled: false)
        #expect(!off.shouldAdvance(lastChange: nil, now: epoch))
        #expect(!off.shouldAdvance(lastChange: epoch.addingTimeInterval(-9999), now: epoch))
    }

    @Test func advancesImmediatelyWhenNothingHasBeenShownYet() {
        #expect(decoration.shouldAdvance(lastChange: nil, now: epoch))
    }

    @Test func waitsForTheInterval() {
        #expect(!decoration.shouldAdvance(lastChange: epoch.addingTimeInterval(-44), now: epoch))
        #expect(decoration.shouldAdvance(lastChange: epoch.addingTimeInterval(-46), now: epoch))
    }

    // MARK: Selection

    @Test func coloursTheRequestedNumberOfTiles() {
        #expect(decoration.selection(blankIndices: blanks, step: 0).count == 6)
    }

    @Test func onlyEverColoursBlankTiles() {
        // Decoration must never touch a tile carrying the message.
        let allowed = Set(blanks)
        for step in 0..<40 {
            for index in decoration.selection(blankIndices: blanks, step: step).keys {
                #expect(allowed.contains(index), "step \(step) coloured occupied tile \(index)")
            }
        }
    }

    @Test func choiceIsDeterministicForAStep() {
        #expect(
            decoration.selection(blankIndices: blanks, step: 7)
                == decoration.selection(blankIndices: blanks, step: 7)
        )
    }

    @Test func theDecoratedSetActuallyMoves() {
        // The whole point is to move the load, not settle into one pattern.
        let a = Set(decoration.selection(blankIndices: blanks, step: 0).keys)
        let b = Set(decoration.selection(blankIndices: blanks, step: 1).keys)
        #expect(a != b)
    }

    @Test func loadSpreadsAcrossTheBoardOverTime() {
        var touched = Set<Int>()
        for step in 0..<60 {
            touched.formUnion(decoration.selection(blankIndices: blanks, step: step).keys)
        }
        // Should reach a good share of the available tiles, or it isn't moving
        // the load anywhere useful.
        #expect(touched.count > blanks.count / 2, "only reached \(touched.count) of \(blanks.count)")
    }

    @Test func usesAVarietyOfColours() {
        var colors = Set<TileColor>()
        for step in 0..<30 {
            colors.formUnion(decoration.selection(blankIndices: blanks, step: step).values)
        }
        #expect(colors.count > 2)
    }

    // MARK: Degenerate cases

    @Test func noBlankTilesYieldsNothing() {
        // A full board has nothing spare to decorate.
        #expect(decoration.selection(blankIndices: [], step: 3).isEmpty)
    }

    @Test func fewerBlanksThanRequestedIsHandled() {
        let selection = decoration.selection(blankIndices: [4, 9], step: 0)
        #expect(selection.count <= 2)
        #expect(Set(selection.keys).isSubset(of: [4, 9]))
    }

    @Test func neverRepeatsATileWithinOneCycle() {
        let selection = decoration.selection(blankIndices: blanks, step: 11)
        #expect(Set(selection.keys).count == selection.count)
    }

    @Test func defaultsToOffSoNobodyGetsItUnasked() {
        #expect(!BlankTileDecoration.standard.isEnabled)
    }

    @Test func decoratesOnlyASmallFractionOfTheBoard() {
        // A scattering, not a second message.
        #expect(BlankTileDecoration.standard.tilesPerCycle < 132 / 8)
    }
}
