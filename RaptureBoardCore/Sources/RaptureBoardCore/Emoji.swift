import Foundation

extension Character {
    /// Whether this grapheme cluster should be shown as an emoji.
    ///
    /// Swift's `Character` is already a grapheme cluster, so multi-scalar
    /// emoji — skin tones, ZWJ families, flags — arrive here as one character
    /// and occupy exactly one tile, which is what we want.
    ///
    /// The check deliberately isn't just `isEmoji`: that property is true for
    /// plain digits and `#`/`*` because they can be *bases* for keycap
    /// sequences. Treating "1" as an emoji would break every message with a
    /// number in it.
    public var isEmojiGlyph: Bool {
        guard let first = unicodeScalars.first else { return false }
        if unicodeScalars.count == 1 {
            return first.properties.isEmojiPresentation
        }
        // Multi-scalar: an explicit presentation selector, a ZWJ sequence, a
        // keycap, or a regional-indicator flag pair.
        if unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) { return true }
        if unicodeScalars.contains(where: { $0.value == 0xFE0F || $0.value == 0x200D }) { return true }
        return unicodeScalars.allSatisfy { (0x1F1E6...0x1F1FF).contains($0.value) }
    }
}
