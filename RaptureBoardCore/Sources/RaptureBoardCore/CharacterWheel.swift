import Foundation

/// The physical order of glyphs on every tile's flap wheel. A real split-flap
/// module can only spin forward, so a transition from one glyph to another
/// passes through every glyph between them in wheel order (wrapping at the
/// end). That stepped journey — not a direct A-to-Z card flip — is what makes
/// the animation read as mechanical.
public struct CharacterWheel: Equatable, Sendable {
    public let glyphs: [Character]

    public init(glyphs: [Character]) {
        self.glyphs = glyphs
    }

    /// Wheel order for the standard board: blank first (rest position), then
    /// letters, digits, and the curated punctuation.
    public static let standard = CharacterWheel(
        glyphs: Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,'\"!?&()-+/:;@#$%*=")
    )

    /// The glyphs stepped through to travel from `from` to `to`, excluding
    /// the starting glyph and including the destination. Empty when the tile
    /// is already showing the target or a glyph is off-wheel.
    public func steps(from: Character, to: Character) -> [Character] {
        guard from != to else { return [] }
        // Emoji aren't on the wheel and can't be reeled to. One flip is the
        // honest fiction — a special insert flap rather than a spin.
        guard
            let start = glyphs.firstIndex(of: from),
            let end = glyphs.firstIndex(of: to)
        else { return [to] }

        let count = glyphs.count
        let distance = (end - start + count) % count
        return (1...distance).map { glyphs[(start + $0) % count] }
    }
}
