import RaptureBoardCore
import SwiftUI

/// Renders a formatted cell grid at the exact board proportions, fitting the
/// available space. Pure display: no focus, no interaction. Shared by the tvOS
/// board and the iOS composer preview so geometry can never diverge.
public struct BoardGridView: View {
    let cells: [[Character]]

    /// Gap between tiles as a fraction of tile width.
    private let gapRatio: CGFloat = 0.14
    /// Tile width : height.
    private let tileAspect: CGFloat = 0.74

    public init(cells: [[Character]]) {
        self.cells = cells
    }

    public var body: some View {
        GeometryReader { proxy in
            let layout = tileLayout(fitting: proxy.size)
            VStack(spacing: layout.gap) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: layout.gap) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, glyph in
                            TileView(glyph: glyph, size: layout.tile)
                        }
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(boardAspect, contentMode: .fit)
    }

    private var columns: CGFloat { CGFloat(cells.first?.count ?? 22) }
    private var rows: CGFloat { CGFloat(cells.count) }

    /// Overall width/height ratio of the tile field including gaps.
    private var boardAspect: CGFloat {
        let widthUnits = columns + (columns - 1) * gapRatio
        let heightUnits = (rows / tileAspect) + (rows - 1) * gapRatio
        return widthUnits / heightUnits
    }

    private func tileLayout(fitting size: CGSize) -> (tile: CGSize, gap: CGFloat) {
        let widthUnits = columns + (columns - 1) * gapRatio
        let tileWidth = size.width / widthUnits
        return (
            tile: CGSize(width: tileWidth, height: tileWidth / tileAspect),
            gap: tileWidth * gapRatio
        )
    }
}
