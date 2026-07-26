import CoreGraphics
import Foundation

/// A drawing on the board: one optional colour per cell.
///
/// The output is ordinary message content — a string of colour-chip characters
/// and spaces — so a drawing sends, syncs, caches and renders through exactly
/// the same path as any other message. There is no separate "drawing" concept
/// downstream, which is what keeps this cheap.
public struct BoardCanvas: Equatable, Sendable {

    public let configuration: BoardConfiguration
    public private(set) var colors: [TileColor?]

    public init(configuration: BoardConfiguration = .standard) {
        self.configuration = configuration
        self.colors = Array(repeating: nil, count: configuration.cellCount)
    }

    /// Rebuild a canvas from content, so an existing drawing can be reopened
    /// and edited rather than started from scratch.
    public init(content: [Character], configuration: BoardConfiguration = .standard) {
        self.configuration = configuration
        var colors = [TileColor?](repeating: nil, count: configuration.cellCount)
        for (index, glyph) in content.prefix(configuration.cellCount).enumerated() {
            colors[index] = TileColor.chipColor(for: glyph)
        }
        self.colors = colors
    }

    public var isEmpty: Bool { colors.allSatisfy { $0 == nil } }

    public var paintedCount: Int { colors.compactMap { $0 }.count }

    /// Paint a cell, or erase it with nil. Out-of-range indices are ignored so
    /// a finger sliding off the grid does nothing rather than crashing.
    public mutating func paint(_ index: Int, with color: TileColor?) {
        guard colors.indices.contains(index) else { return }
        colors[index] = color
    }

    public mutating func clear() {
        colors = Array(repeating: nil, count: configuration.cellCount)
    }

    /// The cell index at a point in a grid of `size`, or nil outside it.
    /// Lives here rather than in the view so the hit-testing is testable.
    public func index(at point: CGPoint, in size: CGSize) -> Int? {
        guard size.width > 0, size.height > 0 else { return nil }
        guard point.x >= 0, point.y >= 0, point.x < size.width, point.y < size.height else {
            return nil
        }
        let column = Int(point.x / (size.width / CGFloat(configuration.columns)))
        let row = Int(point.y / (size.height / CGFloat(configuration.rows)))
        guard column < configuration.columns, row < configuration.rows else { return nil }
        return row * configuration.columns + column
    }

    /// Combine the drawing with a message.
    ///
    /// Text wins wherever it lands: a drawing is a background, and letting
    /// paint cover a word would make the board unreadable for the sake of
    /// decoration. Painting therefore shows *around* the message.
    public func merged(withMessage message: [Character]) -> [Character] {
        var cells = [Character](repeating: " ", count: configuration.cellCount)
        for index in 0..<configuration.cellCount {
            if index < message.count, message[index] != " " {
                cells[index] = message[index]
            } else if let color = colors[index] {
                cells[index] = color.chip
            }
        }
        return cells
    }

    /// Sendable content for this drawing combined with `message`.
    public func boardText(withMessage message: [Character] = []) -> String {
        String(merged(withMessage: message))
    }
}
