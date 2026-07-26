import RaptureBoardCore
import SwiftUI

/// One animating split-flap tile. Pure function of a `FlipTileModel`:
///
/// - rear top half always shows the incoming glyph (revealed as the flap falls)
/// - rear bottom half keeps the settled glyph until the landing flap covers it
/// - the falling top flap pivots on the hinge with perspective; at 90° it is
///   edge-on, which is exactly when the model swaps it for the landing flap —
///   so the glyph change is never visible as a jump
public struct FlipTileView: View {
    let model: FlipTileModel
    let size: CGSize
    let color: TileColor?

    public init(model: FlipTileModel, size: CGSize, color: TileColor? = nil) {
        self.model = model
        self.size = size
        self.color = color
    }

    private var perspective: CGFloat { 0.45 }

    public var body: some View {
        ZStack {
            // Rear halves.
            VStack(spacing: 0) {
                TileFace(glyph: model.incoming ?? model.settled, size: size, color: color).half(.top)
                TileFace(glyph: model.settled, size: size, color: color).half(.bottom)
            }

            // Falling top flap: the settled glyph's upper half.
            if model.phase == .topFalling {
                TileFace(glyph: model.settled, size: size, color: color).half(.top)
                    .rotation3DEffect(
                        .degrees(model.topFlapAngle),
                        axis: (x: 1, y: 0, z: 0),
                        anchor: .bottom,
                        perspective: perspective
                    )
                    .frame(maxHeight: .infinity, alignment: .top)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
            }

            // Landing bottom flap: the incoming glyph's lower half.
            if model.phase == .bottomLanding, let incoming = model.incoming {
                TileFace(glyph: incoming, size: size, color: color).half(.bottom)
                    .rotation3DEffect(
                        .degrees(model.bottomFlapAngle),
                        axis: (x: 1, y: 0, z: 0),
                        anchor: .top,
                        perspective: perspective
                    )
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
            }

            // Hinge chrome stays above everything, like the real mechanism.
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
