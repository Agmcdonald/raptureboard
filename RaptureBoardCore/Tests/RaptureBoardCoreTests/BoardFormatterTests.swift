import Foundation
import Testing
@testable import RaptureBoardCore

struct BoardFormatterTests {

    let formatter = BoardFormatter()
    let config = BoardConfiguration.standard

    // MARK: Helpers

    private func rowStrings(_ result: BoardFormatter.Result) -> [String] {
        result.rows.map { String($0) }
    }

    private func expectShape(_ result: BoardFormatter.Result) {
        #expect(result.rows.count == config.rows)
        for row in result.rows {
            #expect(row.count == config.columns)
        }
        #expect(result.flatCells.count == config.cellCount)
        #expect(result.flatCells == result.rows.flatMap { $0 })
    }

    private func blankRow() -> String {
        String(repeating: " ", count: config.columns)
    }

    // MARK: Geometry

    @Test func standardConfigurationIs22By6() {
        #expect(config.columns == 22)
        #expect(config.rows == 6)
        #expect(config.cellCount == 132)
    }

    @Test func emptyInputProducesAllBlankCells() {
        let result = formatter.format("")
        expectShape(result)
        #expect(rowStrings(result) == Array(repeating: blankRow(), count: 6))
        #expect(!result.truncated)
        #expect(result.replacedCharacters.isEmpty)
        #expect(result.accessibilityText.isEmpty)
    }

    @Test func whitespaceOnlyInputIsBlank() {
        let result = formatter.format("   \n\t  \n ")
        expectShape(result)
        #expect(rowStrings(result) == Array(repeating: blankRow(), count: 6))
        #expect(!result.truncated)
    }

    @Test func everyResultHasExactShapeEvenForGarbage() {
        for input in ["", "A", String(repeating: "X", count: 500), "🎉🎉🎉", "\n\n\n\n\n\n\n\n", "é😀\u{202E}"] {
            expectShape(formatter.format(input))
        }
    }

    // MARK: Basic placement and casing

    @Test func simpleWordIsTopLeadingByDefault() {
        let result = formatter.format("HELLO")
        #expect(rowStrings(result)[0] == "HELLO" + String(repeating: " ", count: 17))
        #expect(rowStrings(result)[1] == blankRow())
    }

    @Test func lowercaseIsUppercased() {
        let result = formatter.format("hello")
        #expect(rowStrings(result)[0].hasPrefix("HELLO"))
        #expect(result.replacedCharacters.isEmpty)
    }

    @Test func digitsAndCuratedPunctuationSurvive() {
        let text = "A1 .,'\"!?&()-+/:;@#$%"
        let result = formatter.format(text)
        #expect(rowStrings(result)[0].hasPrefix(text))
        #expect(result.replacedCharacters.isEmpty)
    }

    // MARK: Wrapping

    @Test func wordWrapBreaksAtWordBoundary() {
        // "MAKE TODAY WORTH" is 16 chars; adding "REMEMBERING" (11) would pass 22.
        let result = formatter.format("MAKE TODAY WORTH REMEMBERING")
        let rows = rowStrings(result)
        #expect(rows[0].trimmingCharacters(in: .whitespaces) == "MAKE TODAY WORTH")
        #expect(rows[1].trimmingCharacters(in: .whitespaces) == "REMEMBERING")
    }

    @Test func wordExactlyColumnWidthFillsRow() {
        let word = String(repeating: "A", count: 22)
        let result = formatter.format(word)
        #expect(rowStrings(result)[0] == word)
    }

    @Test func wordLongerThanRowHardWraps() {
        let word = String(repeating: "A", count: 25)
        let result = formatter.format(word)
        let rows = rowStrings(result)
        #expect(rows[0] == String(repeating: "A", count: 22))
        #expect(rows[1].hasPrefix("AAA "))
        #expect(!result.truncated)
    }

    @Test func multipleSpacesCollapseToOne() {
        let result = formatter.format("A  B")
        #expect(rowStrings(result)[0].hasPrefix("A B "))
    }

    // MARK: Explicit line breaks

    @Test func explicitNewlinesStartNewRows() {
        let result = formatter.format("ONE\nTWO\nTHREE")
        let rows = rowStrings(result)
        #expect(rows[0].hasPrefix("ONE "))
        #expect(rows[1].hasPrefix("TWO "))
        #expect(rows[2].hasPrefix("THREE "))
    }

    @Test func blankLineBetweenTextIsPreserved() {
        let result = formatter.format("TOP\n\nBOTTOM")
        let rows = rowStrings(result)
        #expect(rows[0].hasPrefix("TOP "))
        #expect(rows[1] == blankRow())
        #expect(rows[2].hasPrefix("BOTTOM "))
    }

    @Test func carriageReturnNewlineIsOneBreak() {
        let result = formatter.format("ONE\r\nTWO")
        let rows = rowStrings(result)
        #expect(rows[0].hasPrefix("ONE "))
        #expect(rows[1].hasPrefix("TWO "))
    }

    // MARK: Capacity and truncation

    @Test func exactlyFullBoardIsNotTruncated() {
        // Six lines of exactly 22 characters.
        let lines = (0..<6).map { _ in String(repeating: "F", count: 22) }
        let result = formatter.format(lines.joined(separator: "\n"))
        #expect(rowStrings(result) == lines)
        #expect(!result.truncated)
    }

    @Test func overflowingBoardTruncatesAndFlags() {
        let lines = (0..<7).map { _ in String(repeating: "G", count: 22) }
        let result = formatter.format(lines.joined(separator: "\n"))
        expectShape(result)
        #expect(result.truncated)
        #expect(rowStrings(result) == Array(lines.prefix(6)))
    }

    @Test func longProseOverflowTruncatesAtRowBoundary() {
        let result = formatter.format(String(repeating: "WORD ", count: 60))
        expectShape(result)
        #expect(result.truncated)
    }

    // MARK: Normalization

    @Test func smartQuotesAndDashesAreNormalized() {
        let result = formatter.format("\u{2018}A\u{2019} \u{201C}B\u{201D} C\u{2014}D E\u{2013}F")
        #expect(rowStrings(result)[0].hasPrefix("'A' \"B\" C-D E-F"))
        #expect(result.replacedCharacters.isEmpty)
    }

    @Test func ellipsisBecomesThreeDots() {
        let result = formatter.format("WAIT\u{2026}")
        #expect(rowStrings(result)[0].hasPrefix("WAIT..."))
        #expect(result.replacedCharacters.isEmpty)
    }

    @Test func accentsAreStripped() {
        let result = formatter.format("café née São")
        #expect(rowStrings(result)[0].hasPrefix("CAFE NEE SAO"))
        #expect(result.replacedCharacters.isEmpty)
    }

    @Test func nonBreakingSpaceAndTabBecomeSpace() {
        let result = formatter.format("A\u{00A0}B\tC")
        #expect(rowStrings(result)[0].hasPrefix("A B C"))
    }

    @Test func emojiIsPreservedRatherThanReplaced() {
        // Emoji became first-class: if it can be typed on the phone, the board
        // shows it. Full behaviour lives in EmojiFormattingTests.
        let result = formatter.format("HI 😀")
        #expect(rowStrings(result)[0].hasPrefix("HI 😀"))
        #expect(result.replacedCharacters.isEmpty)
    }

    @Test func unsupportedSymbolsAreReplacedAndRecorded() {
        let result = formatter.format("A±B")
        #expect(rowStrings(result)[0].hasPrefix("A?B"))
        #expect(result.replacedCharacters == ["±"])
    }

    // MARK: Alignment

    @Test func centerAlignmentPadsHorizontally() {
        let result = formatter.format("HI", options: .init(horizontalAlignment: .center))
        // (22 - 2) / 2 = 10 leading spaces.
        #expect(rowStrings(result)[0] == String(repeating: " ", count: 10) + "HI" + String(repeating: " ", count: 10))
    }

    @Test func centerAlignmentFloorsOddPadding() {
        let result = formatter.format("ABC", options: .init(horizontalAlignment: .center))
        // (22 - 3) / 2 = 9 leading, 10 trailing.
        #expect(rowStrings(result)[0] == String(repeating: " ", count: 9) + "ABC" + String(repeating: " ", count: 10))
    }

    @Test func middleVerticalAlignmentCentersBlock() {
        let result = formatter.format("ONE\nTWO", options: .init(verticalAlignment: .middle))
        let rows = rowStrings(result)
        // (6 - 2) / 2 = 2 blank rows above, 2 below.
        #expect(rows[0] == blankRow())
        #expect(rows[1] == blankRow())
        #expect(rows[2].hasPrefix("ONE "))
        #expect(rows[3].hasPrefix("TWO "))
        #expect(rows[4] == blankRow())
        #expect(rows[5] == blankRow())
    }

    @Test func fullyCenteredQuoteLayout() {
        let result = formatter.format(
            "BE KIND\n- ANON",
            options: .init(horizontalAlignment: .center, verticalAlignment: .middle)
        )
        let rows = rowStrings(result)
        #expect(rows[2].trimmingCharacters(in: .whitespaces) == "BE KIND")
        #expect(rows[3].trimmingCharacters(in: .whitespaces) == "- ANON")
    }

    // MARK: Trim rules

    @Test func surroundingWhitespaceIsTrimmed() {
        let result = formatter.format("  HELLO  \n")
        #expect(rowStrings(result)[0].hasPrefix("HELLO "))
    }

    @Test func perLineTrailingSpacesAreTrimmedBeforePadding() {
        let result = formatter.format("HI   \nYO")
        let rows = rowStrings(result)
        #expect(rows[0] == "HI" + String(repeating: " ", count: 20))
        #expect(rows[1].hasPrefix("YO "))
    }

    // MARK: Determinism and accessibility

    @Test func formattingIsDeterministic() {
        let input = "café… \u{201C}Hello\u{201D} — WORLD 123 😀\nSECOND LINE"
        let a = formatter.format(input, options: .init(horizontalAlignment: .center, verticalAlignment: .middle))
        let b = formatter.format(input, options: .init(horizontalAlignment: .center, verticalAlignment: .middle))
        #expect(a == b)
    }

    @Test func accessibilityTextIsReadableMessage() {
        let result = formatter.format(
            "MAKE TODAY\nWORTH IT",
            options: .init(horizontalAlignment: .center, verticalAlignment: .middle)
        )
        #expect(result.accessibilityText == "MAKE TODAY\nWORTH IT")
    }

    @Test func accessibilityTextOmitsBlankPaddingRows() {
        let result = formatter.format("TOP\n\nBOTTOM")
        #expect(result.accessibilityText == "TOP\n\nBOTTOM")
    }
}
