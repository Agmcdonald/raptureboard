import RaptureBoardCore
import SwiftUI

/// Renders a formatted cell grid at the exact board proportions, fitting the
/// available space. Pure display: no focus, no interaction, no animation.
/// Shared by the iOS composer preview and used for static states. Geometry
/// comes from `BoardLayout`, the same math the animating board uses.
public struct BoardGridView: View {
    let cells: [[Character]]
    let coloring: TileColoring

    public init(cells: [[Character]], coloring: TileColoring = TileColoring()) {
        self.cells = cells
        self.coloring = coloring
    }

    public var body: some View {
        let columns = cells.first?.count ?? 22
        let rows = cells.count

        GeometryReader { proxy in
            let layout = BoardLayout(columns: columns, rows: rows, fitting: proxy.size)
            VStack(spacing: layout.gap) {
                ForEach(Array(cells.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: layout.gap) {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, glyph in
                            TileView(
                                glyph: glyph,
                                size: layout.tile,
                                color: coloring.color(
                                    forTileAt: rowIndex * columns + column,
                                    glyph: glyph
                                )
                            )
                        }
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(BoardLayout.aspect(columns: columns, rows: rows), contentMode: .fit)
    }
}
