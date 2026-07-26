import RaptureBoardCore
import SwiftUI

/// The full 22×6 board of animating tiles, driven by a
/// `BoardTransitionCoordinator`. Same geometry as the static `BoardGridView`
/// (via `BoardLayout`) so the couch-distance proportions never differ between
/// the resting and animating boards.
public struct AnimatedBoardView: View {
    private let coordinator: BoardTransitionCoordinator

    public init(coordinator: BoardTransitionCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        let columns = coordinator.configuration.columns
        let rows = coordinator.configuration.rows

        GeometryReader { proxy in
            let layout = BoardLayout(columns: columns, rows: rows, fitting: proxy.size)
            VStack(spacing: layout.gap) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: layout.gap) {
                        ForEach(0..<columns, id: \.self) { column in
                            FlipTileView(
                                model: coordinator.tiles[row * columns + column],
                                size: layout.tile,
                                color: coordinator.color(forTileAt: row * columns + column)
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
