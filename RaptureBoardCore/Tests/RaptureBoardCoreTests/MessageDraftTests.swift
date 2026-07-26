import Foundation
import Testing
@testable import RaptureBoardCore

struct MessageDraftTests {

    let config = BoardConfiguration.standard

    // MARK: Preview/TV parity

    @Test func draftUsesTheSharedMessageOptions() {
        // The definition of done: the iPhone preview must match the TV exactly.
        // Both render through .message, so this asserts they cannot diverge.
        let text = "MAKE TODAY WORTH REMEMBERING"
        let draft = MessageDraft(text: text)
        let asTheTVWouldRender = BoardFormatter().format(text, options: .message)
        #expect(draft.board.flatCells == asTheTVWouldRender.flatCells)
    }

    @Test func sharedOptionsAreCentredAndMiddle() {
        #expect(BoardFormatter.Options.message.horizontalAlignment == .center)
        #expect(BoardFormatter.Options.message.verticalAlignment == .middle)
    }

    // MARK: Capacity

    @Test func emptyDraftUsesNoCells() {
        let draft = MessageDraft(text: "")
        #expect(draft.usedCells == 0)
        #expect(draft.remainingCells == 132)
        #expect(draft.capacity == 132)
    }

    @Test func usedCellsCountsTheVisibleMessage() {
        let draft = MessageDraft(text: "HELLO")
        #expect(draft.usedCells == 5)
        #expect(draft.remainingCells == 127)
    }

    @Test func usedCellsIncludesInternalSpaces() {
        #expect(MessageDraft(text: "A B").usedCells == 3)
    }

    @Test func usedCellsIgnoresSurroundingWhitespace() {
        #expect(MessageDraft(text: "   HI   ").usedCells == 2)
    }

    @Test func remainingNeverGoesNegative() {
        let draft = MessageDraft(text: String(repeating: "X", count: 500))
        #expect(draft.remainingCells >= 0)
    }

    // MARK: Sendability

    @Test func emptyDraftCannotBeSent() {
        #expect(!MessageDraft(text: "").isSendable)
        #expect(!MessageDraft(text: "    \n  ").isSendable)
    }

    @Test func ordinaryMessageIsSendable() {
        #expect(MessageDraft(text: "HELLO WORLD").isSendable)
    }

    @Test func wrappableMessageIsStillSendable() {
        // Needing to wrap is not an error.
        #expect(MessageDraft(text: "THIS MESSAGE IS DEFINITELY LONG ENOUGH TO WRAP ACROSS LINES").isSendable)
    }

    @Test func normalisedMessageIsStillSendable() {
        // Smart quotes and accents are fixed silently-but-visibly, not blocked.
        #expect(MessageDraft(text: "caf\u{00E9} \u{201C}hello\u{201D}").isSendable)
    }

    @Test func messageWithReplacedCharactersIsStillSendable() {
        // The user is told; they are not prevented. The preview shows the truth.
        let draft = MessageDraft(text: "HI ±")
        #expect(draft.isSendable)
        #expect(!draft.replacedCharacters.isEmpty)
    }

    // MARK: Notices

    @Test func unsupportedCharactersRaiseAReplacementNotice() {
        // Emoji are supported now; genuinely unrenderable symbols still are not.
        let draft = MessageDraft(text: "HI ±")
        #expect(draft.replacedCharacters == ["±"])
        #expect(draft.notices.contains(.replacedCharacters(["±"])))
    }

    @Test func multipleReplacementsAreAllReported() {
        let draft = MessageDraft(text: "A±B÷C")
        #expect(draft.replacedCharacters.count == 2)
    }

    @Test func cleanMessageRaisesNoNotices() {
        #expect(MessageDraft(text: "HELLO WORLD 123").notices.isEmpty)
    }

    @Test func smartTypographyRaisesANormalisationNoticeButNoReplacement() {
        let draft = MessageDraft(text: "\u{201C}HELLO\u{201D} \u{2014} caf\u{00E9}")
        #expect(draft.notices.contains(.normalizedTypography))
        #expect(draft.replacedCharacters.isEmpty)
    }

    @Test func plainAsciiRaisesNoNormalisationNotice() {
        #expect(!MessageDraft(text: "PLAIN TEXT").notices.contains(.normalizedTypography))
    }

    @Test func lowercaseInputIsNotTreatedAsNormalisation() {
        // Uppercasing is how the board always works; flagging it would be noise.
        #expect(!MessageDraft(text: "hello there").notices.contains(.normalizedTypography))
    }

    @Test func overlongMessageRaisesTruncationNotice() {
        let draft = MessageDraft(text: String(repeating: "WORD ", count: 60))
        #expect(draft.isTruncated)
        #expect(draft.notices.contains(.truncated))
    }

    @Test func exactlyFullBoardIsNotTruncated() {
        let lines = (0..<6).map { _ in String(repeating: "F", count: 22) }
        #expect(!MessageDraft(text: lines.joined(separator: "\n")).isTruncated)
    }

    // MARK: Board output

    @Test func boardAlwaysHasExactGeometry() {
        for text in ["", "HI", String(repeating: "Z", count: 400), "😀😀😀", "a\nb\nc"] {
            let draft = MessageDraft(text: text)
            #expect(draft.board.flatCells.count == config.cellCount)
            #expect(draft.board.rows.count == config.rows)
        }
    }
}
