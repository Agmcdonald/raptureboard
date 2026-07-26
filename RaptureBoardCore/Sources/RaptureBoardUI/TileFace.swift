import RaptureBoardCore
import SwiftUI

/// The full face of a tile for one glyph: body, sheen, and character — but no
/// hinge chrome. `FlipTileView` clips it into halves; `TileView` shows it
/// whole. Keeping one face definition means the static board and the
/// animating board can never render a glyph differently.
struct TileFace: View {
    let glyph: Character
    let size: CGSize
    /// nil keeps the default matte charcoal.
    var color: TileColor? = nil

    private var isBlank: Bool { glyph == " " }
    private var faceColor: Color { color.map(BoardPalette.tile) ?? BoardPalette.tile }
    private var cornerRadius: CGFloat { size.width * 0.10 }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            faceColor.opacity(isBlank ? 0.82 : 1.0),
                            faceColor.opacity(isBlank ? 0.66 : 0.80),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.45), lineWidth: 1)
                )

            // A colour chip is the tile's colour, not something to read on it.
            if !isBlank && !TileColor.isChip(glyph) {
                Text(String(glyph))
                    // Emoji are drawn from their own colour font and read wider
                    // than a monospaced capital, so they need to sit smaller to
                    // stay inside the tile.
                    .font(
                        glyph.isEmojiGlyph
                            ? .system(size: size.height * 0.52)
                            : .system(size: size.height * 0.68, weight: .semibold, design: .monospaced)
                    )
                    .foregroundStyle(glyph.isEmojiGlyph ? Color.primary : BoardPalette.glyph(on: color))
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// The face cropped to its upper or lower half (half the tile height).
    func half(_ half: TileHalf) -> some View {
        frame(height: size.height / 2, alignment: half == .top ? .top : .bottom)
            .clipped()
    }
}

enum TileHalf {
    case top, bottom
}
