import Foundation

/// Which board positions changed between two formatted results, and the order
/// and timing in which their tiles should start flipping. Pure and
/// deterministic so the coordinator's scheduling is fully testable without any
/// animation running.
public struct BoardTransition: Equatable, Sendable {

    /// How the changed tiles cascade into motion.
    public enum Wave: Sendable {
        /// Reading order: row by row, left to right.
        case leftToRight
        /// A fixed pseudo-random order (seeded, so it's deterministic).
        case seededRandom(UInt64)
    }

    /// One tile's scheduled entry into motion.
    public struct Step: Equatable, Sendable {
        /// Flat row-major index into the board (0..<cellCount).
        public let index: Int
        public let row: Int
        public let column: Int
        /// The glyph the tile currently shows.
        public let from: Character
        /// The glyph it must reach.
        public let to: Character
        /// Ordinal position of this tile within the cascade (0-based).
        public let order: Int
    }

    public let configuration: BoardConfiguration
    /// Changed tiles in cascade order. Unchanged tiles are never included.
    public let steps: [Step]

    /// Diffs `current` against `target` (both row-major grids) and orders the
    /// changed tiles by `wave`.
    public init(
        from current: [Character],
        to target: [Character],
        configuration: BoardConfiguration = .standard,
        wave: Wave = .leftToRight
    ) {
        self.configuration = configuration

        let count = configuration.cellCount
        let current = Self.normalizedLength(current, to: count)
        let target = Self.normalizedLength(target, to: count)

        var changed: [Int] = []
        for index in 0..<count where current[index] != target[index] {
            changed.append(index)
        }
        changed = Self.order(changed, by: wave)

        self.steps = changed.enumerated().map { order, index in
            Step(
                index: index,
                row: index / configuration.columns,
                column: index % configuration.columns,
                from: current[index],
                to: target[index],
                order: order
            )
        }
    }

    /// Number of tiles that will actually animate.
    public var changedCount: Int { steps.count }

    /// The start delay for a tile at cascade position `order`, given a
    /// per-group stagger interval. Grouped so whole columns (leftToRight) or
    /// bursts start together rather than one-tile-at-a-time crawl.
    public func startDelay(forOrder order: Int, stagger: TimeInterval, groupSize: Int) -> TimeInterval {
        guard groupSize > 0 else { return 0 }
        return Double(order / groupSize) * stagger
    }

    // MARK: - Helpers

    private static func normalizedLength(_ cells: [Character], to count: Int) -> [Character] {
        if cells.count == count { return cells }
        if cells.count > count { return Array(cells.prefix(count)) }
        return cells + Array(repeating: " ", count: count - cells.count)
    }

    private static func order(_ indices: [Int], by wave: Wave) -> [Int] {
        switch wave {
        case .leftToRight:
            // Row-major indices are already reading order.
            return indices.sorted()
        case .seededRandom(let seed):
            var rng = SplitMix64(seed: seed)
            return indices.shuffled(using: &rng)
        }
    }
}

/// Small deterministic RNG so seeded shuffles are reproducible across runs and
/// platforms (Swift's default RNG is not).
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
