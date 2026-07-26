import Foundation

/// Periodically flips a few of the *unused* tiles around a message to colour.
///
/// Its purpose is burn-in mitigation for a board left on one message for a long
/// time: the tiles nobody is reading are the ones most at risk of holding a
/// single value for days, and flipping them moves that load around. It is also
/// rather nice to look at.
///
/// Two deliberate constraints, both because this is decoration rather than
/// content:
///  * **Silent.** These flips make no sound. The click means "the board is
///    telling you something", and diluting it with decoration would make the
///    audio meaningless.
///  * **Not activity.** It never touches the idle clock, the rotation schedule,
///    or a pinned message. Dimming must still happen on schedule, and the next
///    quote must still arrive when it was due — decoration cannot keep the
///    board awake or push real content back.
public struct BlankTileDecoration: Equatable, Sendable {

    public var isEnabled: Bool
    /// How often the decorated set changes.
    public var interval: TimeInterval
    /// How many tiles carry colour at once. Deliberately a small fraction of
    /// the board: this is a scattering, not a second message.
    public var tilesPerCycle: Int

    public init(
        isEnabled: Bool = false,
        interval: TimeInterval = 45,
        tilesPerCycle: Int = 6
    ) {
        self.isEnabled = isEnabled
        self.interval = interval
        self.tilesPerCycle = tilesPerCycle
    }

    public static let standard = BlankTileDecoration()

    /// Whether the decorated set is due to change.
    public func shouldAdvance(lastChange: Date?, now: Date) -> Bool {
        guard isEnabled else { return false }
        guard let lastChange else { return true }
        return now.timeIntervalSince(lastChange) >= interval
    }

    /// Which blank tiles to colour on `step`, and with what.
    ///
    /// Deterministic in `step` so the choice is reproducible, and different on
    /// each step so the load genuinely moves rather than settling into a
    /// pattern.
    public func selection(blankIndices: [Int], step: Int) -> [Int: TileColor] {
        guard !blankIndices.isEmpty, tilesPerCycle > 0 else { return [:] }

        var rng = SplitMix64(seed: 0xD3C0 &+ UInt64(bitPattern: Int64(step)))
        // Shuffle then take, so a tile can't be picked twice in one cycle and
        // successive steps land somewhere genuinely different.
        let chosen = blankIndices.shuffled(using: &rng).prefix(tilesPerCycle)

        let palette = TileColor.decorative
        var result: [Int: TileColor] = [:]
        for index in chosen {
            result[index] = palette[Int(rng.next() % UInt64(palette.count))]
        }
        return result
    }
}
