import Foundation
import Testing
@testable import RaptureBoardCore

struct EmojiDetectionTests {

    @Test func recognisesSimpleEmoji() {
        for character in ["😀", "❤️", "🎉", "⭐️", "🔥", "🌧️"] as [Character] {
            #expect(character.isEmojiGlyph, "\(character) not detected")
        }
    }

    @Test func recognisesMultiScalarEmoji() {
        // Skin tones, ZWJ families and flags are single grapheme clusters, so
        // each occupies exactly one tile.
        for character in ["👍🏽", "👨‍👩‍👧", "🏳️‍🌈", "🇬🇧"] as [Character] {
            #expect(character.isEmojiGlyph, "\(character) not detected")
            #expect(String(character).count == 1)
        }
    }

    @Test func digitsAreNotEmoji() {
        // The trap: digits are valid keycap *bases*, so a naive isEmoji check
        // treats every number as an emoji.
        for character in "0123456789" {
            #expect(!character.isEmojiGlyph, "\(character) wrongly detected as emoji")
        }
    }

    @Test func ordinaryTextIsNotEmoji() {
        for character in "ABC xyz .,!?&#*-+/" {
            #expect(!character.isEmojiGlyph, "\(character) wrongly detected as emoji")
        }
    }
}

struct EmojiFormattingTests {

    let formatter = BoardFormatter()
    let config = BoardConfiguration.standard

    @Test func emojiSurvivesFormatting() {
        let result = formatter.format("HI 😀")
        #expect(String(result.rows[0]).hasPrefix("HI 😀"))
        #expect(result.replacedCharacters.isEmpty)
    }

    @Test func emojiOccupiesExactlyOneCell() {
        let result = formatter.format("😀😀😀")
        #expect(String(result.rows[0]).hasPrefix("😀😀😀"))
        #expect(result.flatCells.count == config.cellCount)
    }

    @Test func multiScalarEmojiOccupiesOneCell() {
        let result = formatter.format("👨‍👩‍👧 OK")
        #expect(String(result.rows[0]).hasPrefix("👨‍👩‍👧 OK"))
    }

    @Test func emojiIsNotUppercasedOrFolded() {
        let result = formatter.format("🇬🇧")
        #expect(String(result.rows[0]).hasPrefix("🇬🇧"))
    }

    @Test func emojiMixesWithTextAndWrapsNormally() {
        let result = formatter.format("PARTY 🎉 TIME 🎈 EVERYONE WELCOME HERE TONIGHT")
        #expect(result.flatCells.contains("🎉"))
        #expect(result.flatCells.contains("🎈"))
        #expect(!result.truncated)
    }

    @Test func trulyUnsupportedSymbolsAreStillReplaced() {
        // Emoji are allowed now; arbitrary non-emoji symbols still are not.
        let result = formatter.format("A±B")
        #expect(result.replacedCharacters == ["±"])
    }

    @Test func draftDoesNotWarnAboutEmoji() {
        // The composer used to say emoji "can't be shown". It can now.
        let draft = MessageDraft(text: "HELLO 😀")
        #expect(draft.replacedCharacters.isEmpty)
        #expect(draft.isSendable)
    }

    @Test func emojiCountsAsOneCellOfCapacity() {
        #expect(MessageDraft(text: "😀").usedCells == 1)
        #expect(MessageDraft(text: "👨‍👩‍👧").usedCells == 1)
    }
}

struct EmojiWheelTests {

    let wheel = CharacterWheel.standard

    @Test func emojiIsReachedWithASingleFlip() {
        // An emoji is not on the physical wheel, so it can't be reeled to.
        // One flip is the honest mechanical fiction: a special insert flap.
        #expect(wheel.steps(from: "A", to: "😀") == ["😀"])
    }

    @Test func flippingAwayFromEmojiTakesOneStep() {
        #expect(wheel.steps(from: "😀", to: "B") == ["B"])
    }

    @Test func emojiToEmojiIsOneStep() {
        #expect(wheel.steps(from: "😀", to: "🎉") == ["🎉"])
    }

    @Test func identicalEmojiNeedsNoSteps() {
        #expect(wheel.steps(from: "😀", to: "😀") == [])
    }

    @Test func ordinaryGlyphsStillReelProperly() {
        // The mechanical character of the board must not be lost.
        #expect(wheel.steps(from: "A", to: "D") == ["B", "C", "D"])
    }

    @Test func transitionPlanHandlesEmoji() {
        let plan = TileTransitionPlan(from: "A", to: "🎉")
        #expect(plan.steps == ["🎉"])
        #expect(plan.totalDuration == plan.stepDuration)
    }
}
