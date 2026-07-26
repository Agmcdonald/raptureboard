import CoreGraphics
import Foundation
import Testing
@testable import RaptureBoardCore

struct BoardCanvasTests {

    let config = BoardConfiguration.standard

    private func message(_ text: String) -> [Character] {
        BoardFormatter().format(text, options: .message).flatCells
    }

    // MARK: Painting

    @Test func startsEmpty() {
        let canvas = BoardCanvas()
        #expect(canvas.isEmpty)
        #expect(canvas.paintedCount == 0)
        #expect(canvas.colors.count == config.cellCount)
    }

    @Test func paintingSetsACell() {
        var canvas = BoardCanvas()
        canvas.paint(5, with: .red)
        #expect(canvas.colors[5] == .red)
        #expect(canvas.paintedCount == 1)
        #expect(!canvas.isEmpty)
    }

    @Test func paintingWithNilErases() {
        var canvas = BoardCanvas()
        canvas.paint(5, with: .red)
        canvas.paint(5, with: nil)
        #expect(canvas.colors[5] == nil)
        #expect(canvas.isEmpty)
    }

    @Test func paintingOutsideTheBoardIsIgnored() {
        // A finger sliding off the grid must do nothing, not crash.
        var canvas = BoardCanvas()
        canvas.paint(-1, with: .red)
        canvas.paint(9999, with: .red)
        #expect(canvas.isEmpty)
    }

    @Test func clearingRemovesEverything() {
        var canvas = BoardCanvas()
        for index in 0..<20 { canvas.paint(index, with: .blue) }
        canvas.clear()
        #expect(canvas.isEmpty)
    }

    // MARK: Hit testing

    @Test func findsTheCellUnderAPoint() {
        let canvas = BoardCanvas()
        let size = CGSize(width: 220, height: 60) // 10pt per cell
        #expect(canvas.index(at: CGPoint(x: 5, y: 5), in: size) == 0)
        #expect(canvas.index(at: CGPoint(x: 15, y: 5), in: size) == 1)
        #expect(canvas.index(at: CGPoint(x: 5, y: 15), in: size) == 22)
        #expect(canvas.index(at: CGPoint(x: 215, y: 55), in: size) == 131)
    }

    @Test func pointsOutsideTheGridFindNothing() {
        let canvas = BoardCanvas()
        let size = CGSize(width: 220, height: 60)
        #expect(canvas.index(at: CGPoint(x: -1, y: 5), in: size) == nil)
        #expect(canvas.index(at: CGPoint(x: 5, y: -1), in: size) == nil)
        #expect(canvas.index(at: CGPoint(x: 221, y: 5), in: size) == nil)
        #expect(canvas.index(at: CGPoint(x: 5, y: 61), in: size) == nil)
    }

    @Test func zeroSizedGridFindsNothing() {
        #expect(BoardCanvas().index(at: .zero, in: .zero) == nil)
    }

    @Test func everyPointInTheGridMapsToAValidCell() {
        let canvas = BoardCanvas()
        let size = CGSize(width: 440, height: 120)
        for x in stride(from: 0.0, to: 440.0, by: 7.0) {
            for y in stride(from: 0.0, to: 120.0, by: 7.0) {
                let index = canvas.index(at: CGPoint(x: x, y: y), in: size)
                #expect(index != nil)
                #expect(index! >= 0 && index! < config.cellCount)
            }
        }
    }

    // MARK: Output

    @Test func paintedCellsBecomeColourChips() {
        var canvas = BoardCanvas()
        canvas.paint(0, with: .red)
        canvas.paint(1, with: .blue)
        let cells = canvas.merged(withMessage: [])
        #expect(cells[0] == "🟥")
        #expect(cells[1] == "🟦")
        #expect(cells[2] == " ")
    }

    @Test func outputIsAlwaysExactBoardSize() {
        var canvas = BoardCanvas()
        canvas.paint(64, with: .green)
        #expect(canvas.merged(withMessage: []).count == config.cellCount)
        #expect(canvas.boardText().count == config.cellCount)
    }

    @Test func aDrawingRoundTripsThroughItsContent() {
        // Reopening a drawing to edit it must give back what was painted.
        var canvas = BoardCanvas()
        canvas.paint(3, with: .violet)
        canvas.paint(70, with: .yellow)
        let reopened = BoardCanvas(content: canvas.merged(withMessage: []))
        #expect(reopened.colors == canvas.colors)
    }

    // MARK: Merging with a message

    @Test func textWinsWhereverItLands() {
        // A drawing is a background; paint covering a word would make the board
        // unreadable for the sake of decoration.
        var canvas = BoardCanvas()
        for index in 0..<config.cellCount { canvas.paint(index, with: .blue) }
        let text = message("HELLO")
        let merged = canvas.merged(withMessage: text)
        let readable = config.readableText(from: merged)
        #expect(readable.contains("HELLO"))
    }

    @Test func paintShowsAroundTheMessage() {
        var canvas = BoardCanvas()
        for index in 0..<config.cellCount { canvas.paint(index, with: .blue) }
        let merged = canvas.merged(withMessage: message("HI"))
        // Every cell is either the message or paint — no charcoal gaps.
        #expect(!merged.contains(" "))
    }

    @Test func anEmptyCanvasLeavesTheMessageUntouched() {
        let text = message("UNCHANGED")
        #expect(BoardCanvas().merged(withMessage: text) == text)
    }

    @Test func anEmptyMessageLeavesTheDrawingUntouched() {
        var canvas = BoardCanvas()
        canvas.paint(10, with: .orange)
        let merged = canvas.merged(withMessage: [])
        #expect(merged[10] == "🟧")
    }

    @Test func mergedDrawingSurvivesTheFormatter() {
        // The drawing is sent as ordinary content, so it has to come back out
        // of the formatter unchanged.
        var canvas = BoardCanvas()
        canvas.paint(0, with: .red)
        canvas.paint(21, with: .white)
        let text = canvas.boardText()
        let formatted = BoardFormatter().format(text)
        #expect(formatted.flatCells[0] == "🟥")
        #expect(formatted.replacedCharacters.isEmpty)
    }
}
