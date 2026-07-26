import RaptureBoardCore
import SwiftUI

/// One static split-flap tile: matte charcoal face, fine hinge seam, recessed
/// edge, warm ivory glyph. Blank tiles keep the full mechanical body so the
/// grid reads as a physical object — the glyph is simply absent.
public struct TileView: View {
    let glyph: Character
    let size: CGSize
    let color: TileColor?

    public init(glyph: Character, size: CGSize, color: TileColor? = nil) {
        self.glyph = glyph
        self.size = size
        self.color = color
    }

    public var body: some View {
        ZStack {
            TileFace(glyph: glyph, size: size, color: color)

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
