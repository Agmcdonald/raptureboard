import RaptureBoardCore
import SwiftUI

/// The locked RaptureBoard color tokens (Design/DESIGN.md). Shared by the
/// tvOS board and the iOS preview so the two can never drift.
public enum BoardPalette {
    /// `#090B0D` — app/screen background.
    public static let background = Color(red: 0x09 / 255, green: 0x0B / 255, blue: 0x0D / 255)
    /// `#15191C` — cards, editor, overlays.
    public static let surface = Color(red: 0x15 / 255, green: 0x19 / 255, blue: 0x1C / 255)
    /// `#202428` — board tile faces.
    public static let tile = Color(red: 0x20 / 255, green: 0x24 / 255, blue: 0x28 / 255)
    /// `#F2E9D8` — warm ivory glyphs.
    public static let glyph = Color(red: 0xF2 / 255, green: 0xE9 / 255, blue: 0xD8 / 255)
    /// `#D8753E` — ember orange, reserved for mechanical/action emphasis.
    public static let primaryAction = Color(red: 0xD8 / 255, green: 0x75 / 255, blue: 0x3E / 255)
    /// `#7FA38A` — muted sage, connected/success states only.
    public static let connected = Color(red: 0x7F / 255, green: 0xA3 / 255, blue: 0x8A / 255)
    /// `#5FD98D` — the same sage brought up for small indicators.
    ///
    /// A muted colour that reads well across a toggle or an icon goes dim at
    /// the size of an 8pt status dot, where there simply isn't enough area to
    /// register. Same hue family, more luminance, used only where the element
    /// is too small to carry the quieter tone.
    public static let connectedIndicator = Color(red: 0x5F / 255, green: 0xD9 / 255, blue: 0x8D / 255)
    /// `#6E9DAA` — informational.
    public static let informational = Color(red: 0x6E / 255, green: 0x9D / 255, blue: 0xAA / 255)

    /// A coloured tile face.
    public static func tile(_ color: TileColor) -> Color {
        let c = color.components
        return Color(red: c.red, green: c.green, blue: c.blue)
    }

    /// The glyph colour that stays readable on a given tile colour.
    public static func glyph(on color: TileColor?) -> Color {
        guard let color else { return glyph }
        // Ivory on yellow washes out; near-black keeps it legible.
        return color.prefersDarkGlyph ? Color(red: 0.08, green: 0.09, blue: 0.10) : glyph
    }
}
