import Foundation

/// The last board the TV rendered, persisted so a relaunch can show it
/// immediately instead of waiting on the network.
///
/// Deliberately tiny and free of anything sensitive: board content, a revision,
/// a timestamp, and a format version. No device identifiers, no diagnostics.
public struct CachedBoardState: Codable, Equatable, Sendable {

    /// Bumped whenever the formatter's output could change meaning, so a cache
    /// written by an older build is discarded rather than misrendered.
    public static let currentFormatVersion: Int64 = 1

    /// Formatted cells, row-major, exactly `configuration.cellCount` long.
    public let content: String
    /// Monotonic client revision; higher wins.
    public let revision: Int64
    /// When this content was written. Breaks revision ties deterministically.
    public let updatedAt: Date
    public let formatVersion: Int64

    public init(
        content: String,
        revision: Int64,
        updatedAt: Date,
        formatVersion: Int64 = CachedBoardState.currentFormatVersion
    ) {
        self.content = content
        self.revision = revision
        self.updatedAt = updatedAt
        self.formatVersion = formatVersion
    }

    /// Convenience for building from a formatter result.
    public init(
        board: BoardFormatter.Result,
        revision: Int64,
        updatedAt: Date = Date()
    ) {
        self.init(
            content: String(board.flatCells),
            revision: revision,
            updatedAt: updatedAt
        )
    }

    /// Cells ready to hand to the board, or nil when this cache can't be
    /// trusted for the given board geometry.
    public func cells(for configuration: BoardConfiguration = .standard) -> [Character]? {
        guard formatVersion == Self.currentFormatVersion else { return nil }
        let cells = Array(content)
        guard cells.count == configuration.cellCount else { return nil }
        return cells
    }

    /// True when this state should replace `other` on screen.
    /// Newest wins: higher revision, and on a tie the later `updatedAt`.
    public func supersedes(_ other: CachedBoardState) -> Bool {
        if revision != other.revision { return revision > other.revision }
        return updatedAt > other.updatedAt
    }
}
