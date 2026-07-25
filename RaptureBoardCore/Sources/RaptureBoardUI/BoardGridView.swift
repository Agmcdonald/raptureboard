import RaptureBoardCore
import SwiftUI

/// Renders a formatted cell grid at the exact board proportions, fitting the
/// available space. Pure display: no focus, no interaction, no animation.
/// Shared by the iOS composer preview and used for static states. Geometry
/// comes from `BoardLayout`, the same math the animating board uses.
public struct BoardGridView: View {
    let cells: [[Character]]

    public init(cells: [[Character]]) {
        self.cells = cells
    }

    public var body: some View {
        let columns = cells.first?.count ?? 22
        let rows = cells.count

        GeometryReader { proxy in
            let layout = BoardLayout(columns: columns, rows: rows, fitting: proxy.size)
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
        .aspectRatio(BoardLayout.aspect(columns: columns, rows: rows), contentMode: .fit)
    }
}
