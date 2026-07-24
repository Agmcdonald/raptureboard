import SwiftUI

/// One static split-flap tile: matte charcoal face, fine hinge seam, recessed
/// edge, warm ivory glyph. Blank tiles keep the full mechanical body so the
/// grid reads as a physical object — the glyph is simply absent.
public struct TileView: View {
    let glyph: Character
    let size: CGSize

    public init(glyph: Character, size: CGSize) {
        self.glyph = glyph
        self.size = size
    }

    private var isBlank: Bool { glyph == " " }
    private var cornerRadius: CGFloat { size.width * 0.10 }

    public var body: some View {
        ZStack {
            // Tile body with a restrained top-lit sheen.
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

            // Hinge seam across the middle, with tiny side pins.
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(height: max(1, size.height * 0.015))
            HStack {
                hingePin
                Spacer()
                hingePin
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var hingePin: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Color.black.opacity(0.6))
            .frame(width: size.width * 0.045, height: size.height * 0.10)
    }
}
