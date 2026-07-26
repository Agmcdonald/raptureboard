import Foundation

/// The colours a tile face can take, beyond the default charcoal.
///
/// Primaries and secondaries only — a split-flap gets its colours from printed
/// card stock, so a small, saturated, obviously-physical set reads right where
/// a smooth gradient would not.
public enum TileColor: String, CaseIterable, Codable, Sendable {
    case red, yellow, blue          // primary
    case orange, green, violet      // secondary
    case brown, black, white        // the rest of the full-size keyboard squares

    /// The vivid six used by the random schemes.
    ///
    /// Brown, black and white exist so a drawing can have outlines, shadows and
    /// highlights, but scattering them at random reads as dirt on the board
    /// rather than decoration — so they're available to place deliberately and
    /// excluded from anything automatic.
    public static let decorative: [TileColor] = [.red, .yellow, .blue, .orange, .green, .violet]

    public var displayName: String {
        rawValue.capitalized
    }

    /// sRGB components, chosen to stay legible at couch distance against the
    /// board's warm ivory glyphs.
    public var components: (red: Double, green: Double, blue: Double) {
        switch self {
        case .red: return (0.78, 0.20, 0.20)
        case .yellow: return (0.85, 0.68, 0.16)
        case .blue: return (0.20, 0.38, 0.70)
        case .orange: return (0.85, 0.46, 0.18)
        case .green: return (0.26, 0.55, 0.33)
        case .violet: return (0.45, 0.30, 0.62)
        case .brown: return (0.45, 0.31, 0.20)
        case .black: return (0.04, 0.04, 0.05)
        case .white: return (0.90, 0.89, 0.86)
        }
    }

    /// Relative luminance, used to decide whether a dark or light glyph reads
    /// better on this tile.
    public var luminance: Double {
        let c = components
        return 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue
    }

    /// True when the tile is bright enough that an ivory glyph would wash out.
    public var prefersDarkGlyph: Bool { luminance > 0.5 }

    /// The coloured-square emoji that stands for this colour in a message.
    ///
    /// Using real emoji rather than a private encoding means colour tiles are
    /// typeable from the standard keyboard, survive a round trip through
    /// CloudKit as ordinary text, and are obvious in the composer preview.
    /// A row of 🟥 is a red stripe — which is what makes flags and pixel art
    /// possible without a bespoke editor.
    public var chip: Character {
        switch self {
        case .red: return "🟥"
        case .orange: return "🟧"
        case .yellow: return "🟨"
        case .green: return "🟩"
        case .blue: return "🟦"
        case .violet: return "🟪"
        case .brown: return "🟫"
        case .black: return "⬛"
        case .white: return "⬜"
        }
    }

    /// The colour a chip character stands for, or nil if it isn't a chip.
    public static func chipColor(for glyph: Character) -> TileColor? {
        allCases.first { $0.chip == glyph }
    }

    /// Whether this glyph is a colour chip rather than something to read.
    public static func isChip(_ glyph: Character) -> Bool {
        chipColor(for: glyph) != nil
    }
}

/// How the board colours its tiles.
public enum TileColorScheme: String, CaseIterable, Codable, Sendable {
    /// The default: matte charcoal, as designed.
    case charcoal
    /// Every occupied tile takes a colour, reshuffled on each message.
    case randomPerTile
    /// One colour for the whole message, changing between messages.
    case randomPerMessage

    public var displayName: String {
        switch self {
        case .charcoal: return "Charcoal"
        case .randomPerTile: return "Random per tile"
        case .randomPerMessage: return "Random per message"
        }
    }
}

/// Assigns colours to tiles.
///
/// Deterministic given a seed, which matters for more than testing: the board
/// re-renders constantly, and a colour that changed on every redraw would
/// shimmer. A tile's colour is a pure function of its position and the seed,
/// so it stays put until the message does.
public struct TileColoring: Equatable, Sendable {

    public var scheme: TileColorScheme
    /// Changed once per message so colours reshuffle when content does.
    public var seed: UInt64
    /// Blank tiles stay charcoal — colouring them would turn the board into a
    /// grid of squares and lose the message.
    public var colorsBlankTiles: Bool
    /// A fixed colour for the empty tiles around a message, independent of the
    /// scheme used for occupied ones. nil keeps them charcoal.
    public var blankTileColor: TileColor?

    public init(
        scheme: TileColorScheme = .charcoal,
        seed: UInt64 = 0,
        colorsBlankTiles: Bool = false,
        blankTileColor: TileColor? = nil
    ) {
        self.scheme = scheme
        self.seed = seed
        self.colorsBlankTiles = colorsBlankTiles
        self.blankTileColor = blankTileColor
    }

    /// The colour for the tile at `index`, or nil to use the default charcoal.
    public func color(forTileAt index: Int, glyph: Character) -> TileColor? {
        // A colour chip in the message means that exact colour, whatever the
        // scheme says. Explicit content outranks decoration.
        if let chip = TileColor.chipColor(for: glyph) { return chip }

        if glyph == " " {
            // A chosen blank colour applies even in charcoal mode: it's the
            // background of the board, not a decoration of the text.
            if let blankTileColor { return blankTileColor }
            guard scheme != .charcoal, colorsBlankTiles else { return nil }
        }
        guard scheme != .charcoal else { return nil }

        let palette = TileColor.decorative
        switch scheme {
        case .charcoal:
            return nil
        case .randomPerMessage:
            return palette[Int(Self.hash(seed) % UInt64(palette.count))]
        case .randomPerTile:
            // Mixing the index into the seed makes each tile's colour a pure
            // function of where it is, so it survives every redraw unchanged.
            return palette[Int(Self.hash(seed &+ UInt64(bitPattern: Int64(index)) &* 0x9E37_79B9) % UInt64(palette.count))]
        }
    }

    /// SplitMix64 finalizer — the same one the sound policy uses. Cheap, well
    /// distributed, and identical across platforms so two devices showing the
    /// same message colour it the same way.
    private static func hash(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
