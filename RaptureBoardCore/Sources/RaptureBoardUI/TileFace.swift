import SwiftUI

/// The full face of a tile for one glyph: body, sheen, and character — but no
/// hinge chrome. `FlipTileView` clips it into halves; `TileView` shows it
/// whole. Keeping one face definition means the static board and the
/// animating board can never render a glyph differently.
struct TileFace: View {
    let glyph: Character
    let size: CGSize

    private var isBlank: Bool { glyph == " " }
    private var cornerRadius: CGFloat { size.width * 0.10 }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            BoardPalette.tile.opacity(isBlank ? 0.82 : 1.0),
                            BoardPalette.tile.opacity(isBlank ? 0.66 : 0.80),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.45), lineWidth: 1)
                )

            if !isBlank {
                Text(String(glyph))
                    .font(.system(size: size.height * 0.68, weight: .semibold, design: .monospaced))
                    .foregroundStyle(BoardPalette.glyph)
                    .minimumScaleFactor(0.5)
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
