import Foundation
import Testing
@testable import RaptureBoardCore

struct TileColorTests {

    @Test func offersEveryFullSizeKeyboardSquare() {
        // Matches the full-size coloured squares on the iOS emoji keyboard, so
        // anything typeable there can be placed on the board.
        #expect(TileColor.allCases.count == 9)
        for expected in [TileColor.red, .yellow, .blue, .orange, .green, .violet, .brown, .black, .white] {
            #expect(TileColor.allCases.contains(expected))
        }
    }

    @Test func randomSchemesUseOnlyTheVividSix() {
        // Brown, black and white are for deliberate placement; scattered at
        // random they read as dirt rather than decoration.
        #expect(TileColor.decorative.count == 6)
        for excluded in [TileColor.brown, .black, .white] {
            #expect(!TileColor.decorative.contains(excluded))
        }
    }

    @Test func whiteAsksForADarkGlyphAndBlackDoesNot() {
        #expect(TileColor.white.prefersDarkGlyph)
        #expect(!TileColor.black.prefersDarkGlyph)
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
        #expect(colors.count == TileColor.decorative.count)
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

/// Colour chips make flags and pixel art possible from the ordinary keyboard.
struct ColorChipTests {

    @Test func everyColourHasADistinctChip() {
        let chips = TileColor.allCases.map(\.chip)
        #expect(Set(chips).count == chips.count)
    }

    @Test func chipsRoundTripToTheirColour() {
        for color in TileColor.allCases {
            #expect(TileColor.chipColor(for: color.chip) == color)
            #expect(TileColor.isChip(color.chip))
        }
    }

    @Test func ordinaryContentIsNotAChip() {
        for glyph in ["A", "7", " ", ".", "😀", "🎉"] as [Character] {
            #expect(!TileColor.isChip(glyph), "\(glyph) treated as a chip")
        }
    }

    @Test func chipsSurviveFormattingAsSingleCells() {
        // A row of chips must stay a row of chips — this is the flag case.
        let flag = String(repeating: "🟥", count: 22)
        let result = BoardFormatter().format(flag)
        #expect(String(result.rows[0]) == flag)
        #expect(result.replacedCharacters.isEmpty)
    }

    @Test func chipColourWinsOverTheScheme() {
        // Explicit content outranks decoration.
        let coloring = TileColoring(scheme: .randomPerTile, seed: 7)
        #expect(coloring.color(forTileAt: 0, glyph: "🟦") == .blue)
        #expect(coloring.color(forTileAt: 5, glyph: "🟩") == .green)
    }

    @Test func chipsWorkEvenInCharcoalMode() {
        // Someone building a flag hasn't opted into a decorative scheme.
        let coloring = TileColoring(scheme: .charcoal)
        #expect(coloring.color(forTileAt: 0, glyph: "🟥") == .red)
    }

    @Test func aTwoColourFlagRendersAsExpected() {
        let coloring = TileColoring(scheme: .charcoal)
        let cells = Array(String(repeating: "🟦", count: 11) + String(repeating: "🟨", count: 11))
        let colors = cells.enumerated().map { coloring.color(forTileAt: $0.offset, glyph: $0.element) }
        #expect(colors.prefix(11).allSatisfy { $0 == .blue })
        #expect(colors.suffix(11).allSatisfy { $0 == .yellow })
    }
}

struct BlankTileColorTests {

    @Test func blankColourAppliesEvenInCharcoalMode() {
        // It's the board's background, not a decoration of the text.
        let coloring = TileColoring(scheme: .charcoal, blankTileColor: .blue)
        #expect(coloring.color(forTileAt: 0, glyph: " ") == .blue)
    }

    @Test func blankColourLeavesOccupiedTilesAlone() {
        let coloring = TileColoring(scheme: .charcoal, blankTileColor: .blue)
        #expect(coloring.color(forTileAt: 0, glyph: "A") == nil)
    }

    @Test func blankColourIsIndependentOfTheLetterScheme() {
        let coloring = TileColoring(scheme: .randomPerMessage, seed: 3, blankTileColor: .green)
        #expect(coloring.color(forTileAt: 0, glyph: " ") == .green)
        let letter = coloring.color(forTileAt: 0, glyph: "A")
        #expect(letter != nil)
    }

    @Test func noBlankColourKeepsBlanksCharcoal() {
        let coloring = TileColoring(scheme: .randomPerTile, seed: 1)
        #expect(coloring.color(forTileAt: 0, glyph: " ") == nil)
    }
}
