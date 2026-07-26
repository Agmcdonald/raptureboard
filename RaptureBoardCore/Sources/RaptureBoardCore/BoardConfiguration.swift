import Foundation

extension String {
    func trimmingLeadingSpaces() -> String {
        String(drop { $0 == " " })
    }
}

/// Geometry and glyph rules for the physical board. Fixed at 22×6 for the
/// first public release, configurable internally.
public struct BoardConfiguration: Equatable, Sendable {
    public let columns: Int
    public let rows: Int
    /// Every glyph a tile can display. Input outside this set is normalized
    /// or replaced — never silently dropped.
    public let allowedGlyphs: Set<Character>
    /// Shown in place of characters that cannot be normalized.
    public let replacementGlyph: Character
    /// Whether emoji may occupy tiles.
    ///
    /// They aren't on the physical character wheel, so they can't be reeled to
    /// the way letters are — a tile flips to an emoji in a single step, like a
    /// special insert flap. Worth the small break in the mechanical fiction:
    /// if someone can type it on their phone, the board should show it.
    public let allowsEmoji: Bool

    public var cellCount: Int { columns * rows }

    public init(
        columns: Int,
        rows: Int,
        allowedGlyphs: Set<Character>,
        replacementGlyph: Character,
        allowsEmoji: Bool = true
    ) {
        self.columns = columns
        self.rows = rows
        self.allowedGlyphs = allowedGlyphs
        self.replacementGlyph = replacementGlyph
        self.allowsEmoji = allowsEmoji
    }

    /// One readable line of text for the board as currently shown, derived from
    /// cells rather than from the original message. Needed when restoring a
    /// cached board, where no formatter run happened — VoiceOver must still
    /// read the board as a message, not as 132 tiles.
    public func readableText(from cells: [Character]) -> String {
        var lines: [String] = []
        var index = 0
        while index < cells.count {
            let end = min(index + columns, cells.count)
            let line = String(cells[index..<end])
            // Alignment padding is presentation, not content.
            lines.append(String(line.reversed().drop { $0 == " " }.reversed()).trimmingLeadingSpaces())
            index = end
        }
        // Blank rows above and below the message are padding; blank rows
        // between lines are part of the message.
        while let first = lines.first, first.isEmpty { lines.removeFirst() }
        while let last = lines.last, last.isEmpty { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// The v1 production board: 22×6, uppercase Latin, digits, space, and a
    /// curated punctuation set.
    public static let standard = BoardConfiguration(
        columns: 22,
        rows: 6,
        allowedGlyphs: Set(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,'\"!?&()-+/:;@#$%*="
        ),
        replacementGlyph: "?"
    )
}
