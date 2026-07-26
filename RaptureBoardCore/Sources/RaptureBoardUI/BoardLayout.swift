import CoreGraphics

/// Shared tile geometry for the board. One definition so the static preview and
/// the animating board compute identical tile sizes, gaps, and aspect ratio.
public struct BoardLayout {
    /// Gap between tiles as a fraction of tile width.
    public static let gapRatio: CGFloat = 0.14
    /// Tile width : height.
    public static let tileAspect: CGFloat = 0.74

    public let tile: CGSize
    public let gap: CGFloat

    public init(columns: Int, rows: Int, fitting size: CGSize) {
        let widthUnits = CGFloat(columns) + CGFloat(columns - 1) * Self.gapRatio
        let tileWidth = size.width / widthUnits
        self.tile = CGSize(width: tileWidth, height: tileWidth / Self.tileAspect)
        self.gap = tileWidth * Self.gapRatio
    }

    /// Overall width/height ratio of the tile field including gaps.
    public static func aspect(columns: Int, rows: Int) -> CGFloat {
        let widthUnits = CGFloat(columns) + CGFloat(columns - 1) * gapRatio
        let heightUnits = (CGFloat(rows) / tileAspect) + CGFloat(rows - 1) * gapRatio
        return widthUnits / heightUnits
    }
}
