import Foundation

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

    public var cellCount: Int { columns * rows }

    public init(
        columns: Int,
        rows: Int,
        allowedGlyphs: Set<Character>,
        replacementGlyph: Character
    ) {
        self.columns = columns
        self.rows = rows
        self.allowedGlyphs = allowedGlyphs
        self.replacementGlyph = replacementGlyph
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
