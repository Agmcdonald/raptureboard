import Foundation
import Testing
@testable import RaptureBoardCore

/// A board restored from cache never ran through the formatter, so its
/// accessibility label has to be derived from the cells themselves.
struct ReadableTextTests {

    let config = BoardConfiguration.standard

    private func cells(_ text: String, centered: Bool = false, middle: Bool = false) -> [Character] {
        BoardFormatter().format(
            text,
            options: .init(
                horizontalAlignment: centered ? .center : .leading,
                verticalAlignment: middle ? .middle : .top
            )
        ).flatCells
    }

    @Test func readsBackASimpleMessage() {
        #expect(config.readableText(from: cells("HELLO")) == "HELLO")
    }

    @Test func readsBackMultipleLines() {
        #expect(config.readableText(from: cells("STAY HUNGRY\nSTAY FOOLISH")) == "STAY HUNGRY\nSTAY FOOLISH")
    }

    @Test func stripsAlignmentPadding() {
        // Centered text must not read with its leading spaces.
        let text = config.readableText(from: cells("BE KIND\n- ANON", centered: true, middle: true))
        #expect(text == "BE KIND\n- ANON")
    }

    @Test func emptyBoardReadsAsEmptyString() {
        #expect(config.readableText(from: cells("")) == "")
    }

    @Test func preservesInternalBlankLines() {
        #expect(config.readableText(from: cells("TOP\n\nBOTTOM")) == "TOP\n\nBOTTOM")
    }

    @Test func matchesFormatterAccessibilityTextForLeadingLayout() {
        for message in ["HELLO WORLD", "ONE\nTWO\nTHREE", "SO IT GOES", ""] {
            let board = BoardFormatter().format(message)
            #expect(config.readableText(from: board.flatCells) == board.accessibilityText)
        }
    }

    @Test func toleratesWrongLengthInput() {
        // Defensive: a malformed cache should not crash VoiceOver.
        #expect(config.readableText(from: Array("SHORT")) == "SHORT")
        #expect(config.readableText(from: []) == "")
    }
}
