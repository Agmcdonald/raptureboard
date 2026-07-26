import Foundation
import Testing
@testable import RaptureBoardCore

struct TileColorTests {

    @Test func offersPrimariesAndSecondaries() {
        #expect(TileColor.allCases.count == 6)
        for expected in [TileColor.red, .yellow, .blue, .orange, .green, .violet] {
            #expect(TileColor.allCases.contains(expected))
        }
    }

    @Test func componentsAreInRange() {
        for color in TileColor.allCases {
            let c = color.components
            for channel in [c.red, c.green, c.blue] {
                #expect(channel >= 0 && channel <= 1, "\(color) out of range")
            }
        }
    }

    @Test func brightColoursAskForADarkGlyph() {
        // Ivory on yellow is unreadable at couch distance.
        #expect(TileColor.yellow.prefersDarkGlyph)
        #expect(!TileColor.blue.prefersDarkGlyph)
        #expect(!TileColor.violet.prefersDarkGlyph)
    }
}

struct TileColoringTests {

    private func coloring(
        _ scheme: TileColorScheme,
        seed: UInt64 = 42,
        colorsBlankTiles: Bool = false
    ) -> TileColoring {
        TileColoring(scheme: scheme, seed: seed, colorsBlankTiles: colorsBlankTiles)
    }

    // MARK: Charcoal

    @Test func charcoalSchemeColoursNothing() {
        let c = coloring(.charcoal)
        for index in 0..<132 {
            #expect(c.color(forTileAt: index, glyph: "A") == nil)
        }
    }

    // MARK: Per-tile

    @Test func perTileSchemeColoursOccupiedTiles() {
        let c = coloring(.randomPerTile)
        #expect(c.color(forTileAt: 0, glyph: "A") != nil)
        #expect(c.color(forTileAt: 5, glyph: "Z") != nil)
    }

    @Test func blankTilesStayCharcoalByDefault() {
        // Colouring blanks would turn the board into a grid of squares and
        // lose the message inside it.
        let c = coloring(.randomPerTile)
        for index in 0..<132 {
            #expect(c.color(forTileAt: index, glyph: " ") == nil)
        }
    }

    @Test func blankTilesCanBeColouredWhenAskedFor() {
        let c = coloring(.randomPerTile, colorsBlankTiles: true)
        #expect(c.color(forTileAt: 3, glyph: " ") != nil)
    }

    @Test func perTileColoursVaryAcrossTheBoard() {
        let c = coloring(.randomPerTile)
        let colors = Set((0..<132).compactMap { c.color(forTileAt: $0, glyph: "A") })
        #expect(colors.count > 1, "every tile got the same colour")
    }

    @Test func perTileUsesTheWholePalette() {
        let c = coloring(.randomPerTile)
        let colors = Set((0..<132).compactMap { c.color(forTileAt: $0, glyph: "A") })
        #expect(colors.count == TileColor.allCases.count)
    }

    // MARK: Per-message

    @Test func perMessageSchemeUsesOneColourEverywhere() {
        let c = coloring(.randomPerMessage)
        let colors = Set((0..<132).compactMap { c.color(forTileAt: $0, glyph: "A") })
        #expect(colors.count == 1)
    }

    @Test func perMessageColourChangesWithTheSeed() {
        let seeds: [UInt64] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
        let colors = Set(seeds.compactMap {
            coloring(.randomPerMessage, seed: $0).color(forTileAt: 0, glyph: "A")
        })
        #expect(colors.count > 1, "seed had no effect")
    }

    // MARK: Stability

    @Test func colourIsStableAcrossRepeatedLookups() {
        // The board redraws constantly; a colour that changed per redraw would
        // shimmer.
        let c = coloring(.randomPerTile)
        for index in [0, 17, 64, 131] {
            let first = c.color(forTileAt: index, glyph: "A")
            for _ in 0..<20 {
                #expect(c.color(forTileAt: index, glyph: "A") == first)
            }
        }
    }

    @Test func sameSeedGivesTheSameBoard() {
        let a = coloring(.randomPerTile, seed: 99)
        let b = coloring(.randomPerTile, seed: 99)
        for index in 0..<132 {
            #expect(a.color(forTileAt: index, glyph: "A") == b.color(forTileAt: index, glyph: "A"))
        }
    }

    @Test func differentSeedsGiveDifferentBoards() {
        let a = coloring(.randomPerTile, seed: 1)
        let b = coloring(.randomPerTile, seed: 2)
        let differing = (0..<132).filter {
            a.color(forTileAt: $0, glyph: "A") != b.color(forTileAt: $0, glyph: "A")
        }
        #expect(differing.count > 20, "reseeding barely changed the board")
    }

    @Test func emojiTilesAreColouredLikeAnyOtherContent() {
        let c = coloring(.randomPerTile)
        #expect(c.color(forTileAt: 8, glyph: "🎉") != nil)
    }
}
