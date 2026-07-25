import CoreGraphics

/// Shared tile geometry for the board. One definition so the static preview and
/// the animating board compute identical tile sizes, gaps, and aspect ratio.
struct BoardLayout {
    /// Gap between tiles as a fraction of tile width.
    static let gapRatio: CGFloat = 0.14
    /// Tile width : height.
    static let tileAspect: CGFloat = 0.74

    let tile: CGSize
    let gap: CGFloat

    init(columns: Int, rows: Int, fitting size: CGSize) {
        let widthUnits = CGFloat(columns) + CGFloat(columns - 1) * Self.gapRatio
        let tileWidth = size.width / widthUnits
        self.tile = CGSize(width: tileWidth, height: tileWidth / Self.tileAspect)
        self.gap = tileWidth * Self.gapRatio
    }

    /// Overall width/height ratio of the tile field including gaps.
    static func aspect(columns: Int, rows: Int) -> CGFloat {
        let widthUnits = CGFloat(columns) + CGFloat(columns - 1) * gapRatio
        let heightUnits = (CGFloat(rows) / tileAspect) + CGFloat(rows - 1) * gapRatio
        return widthUnits / heightUnits
    }
}
