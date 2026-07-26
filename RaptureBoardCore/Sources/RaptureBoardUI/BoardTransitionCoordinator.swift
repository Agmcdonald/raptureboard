import Foundation
import RaptureBoardCore
import SwiftUI

/// Scales the single-tile flip to the whole board. Holds one `FlipTileModel`
/// per cell, animates only the tiles that changed, cascades them in a wave with
/// a strict concurrency cap, and guarantees the board always converges to the
/// newest applied message — a new `apply` cancels the pending schedule and each
/// tile supersedes safely. A single `onComplete` fires once the board settles.
@Observable
@MainActor
public final class BoardTransitionCoordinator {

    public let configuration: BoardConfiguration
    public let tiles: [FlipTileModel]

    /// Delay between successive cascade groups.
    public var stagger: TimeInterval
    /// Tiles per stagger group (a row by default).
    public var groupSize: Int
    /// Most tiles allowed to reel at once — protects frame rate and keeps the
    /// sound engine (Milestone 5) from a machine-gun pile-up.
    public var maxConcurrent: Int
    public var wave: BoardTransition.Wave
    /// Tile colouring. Reseeded on each applied message so colours reshuffle
    /// with the content rather than shimmering on every redraw.
    public var coloring = TileColoring()

    /// Fired on the main actor once the board has fully settled on the newest
    /// applied target (Milestone 6/9 hook for persistence and status updates).
    public var onComplete: (@MainActor () -> Void)?

    /// Fired when a transition begins, carrying how many tiles will change so
    /// the sound engine can choose per-step clicks or one dense bed.
    public var onTransitionStart: (@MainActor (Int) -> Void)?

    /// Fired at each flap step's mechanical impact — the moment the flap
    /// strikes, not when the transition starts. This is the audio trigger.
    public var onImpact: (@MainActor () -> Void)?

    /// The last applied target — what the tiles are heading toward, so chained
    /// applies diff against intent, not against mid-flight visuals.
    public private(set) var currentCells: [Character]
    private var scheduleTask: Task<Void, Never>?
    private var activeCount = 0

    public init(
        configuration: BoardConfiguration = .standard,
        stepDuration: TimeInterval = TileTransitionPlan.defaultStepDuration,
        stagger: TimeInterval = 0.03,
        maxConcurrent: Int = 22,
        wave: BoardTransition.Wave = .leftToRight
    ) {
        self.configuration = configuration
        let tiles = (0..<configuration.cellCount).map { _ in
            FlipTileModel(glyph: " ", stepDuration: stepDuration)
        }
        self.tiles = tiles
        self.currentCells = Array(repeating: " ", count: configuration.cellCount)
        self.stagger = stagger
        self.groupSize = configuration.columns
        self.maxConcurrent = maxConcurrent
        self.wave = wave

        // Every tile's mechanical impact routes through one board-level event,
        // so the sound engine sees a single ordered stream of strikes.
        for tile in tiles {
            tile.onImpact = { [weak self] in self?.onImpact?() }
        }
    }

    /// True while a transition is in flight.
    public var isAnimating: Bool { scheduleTask != nil }

    /// Snap the whole board to `cells` with no animation (cache-first startup).
    public func setImmediately(_ cells: [Character]) {
        scheduleTask?.cancel()
        scheduleTask = nil
        activeCount = 0
        let normalized = normalizedLength(cells).map(Self.renderable)
        for (index, tile) in tiles.enumerated() {
            tile.setImmediately(normalized[index])
        }
        currentCells = normalized
        reseedColoring()
    }

    /// Convenience: apply a formatter result.
    public func apply(_ result: BoardFormatter.Result) {
        apply(result.flatCells)
    }

    /// Animate the board to `target`, touching only changed tiles.
    ///
    /// `silent` is for content paths that must not sound — `.blank` via the
    /// schedule is the only caller today. It suppresses `onTransitionStart`
    /// (and every tile's impact click) and skips the staggered cascade
    /// between groups — a board going dark quietly has no clacking to
    /// sequence — but still admits tiles through the same `maxConcurrent`
    /// cap as an ordinary apply, since `.blank` changes nearly every tile at
    /// once and the cap exists to protect frame rate regardless of sound.
    /// `currentCells` (below) still updates synchronously either way, so a
    /// caller can observe the board's new *intent* immediately even though
    /// individual tiles admit gradually. The default path keeps every
    /// existing call site's behaviour — sound included — byte-for-byte
    /// identical to before this parameter existed.
    public func apply(_ target: [Character], silent: Bool = false) {
        let normalized = normalizedLength(target).map(Self.renderable)

        // Diff against what the tiles are *actually* showing, not against the
        // last target we recorded.
        //
        // Those two can disagree: cancelling a schedule leaves the tiles it
        // never reached still displaying their old glyphs. Diffing against the
        // recorded target would then treat those tiles as already correct and
        // skip them on every future transition, stranding a letter on screen
        // permanently. The tiles are the only honest source of truth.
        let displayed = tiles.map(\.target)
        let transition = BoardTransition(
            from: displayed,
            to: normalized,
            configuration: configuration,
            wave: wave
        )
        currentCells = normalized
        reseedColoring()

        // Supersede any in-flight schedule; tiles themselves settle safely.
        scheduleTask?.cancel()

        guard !transition.steps.isEmpty else {
            scheduleTask = nil
            onComplete?()
            return
        }

        if silent {
            // Silent skips the staggered wave — a board going dark quietly
            // has no clacking to sequence — but still honours `maxConcurrent`
            // via the same admission mechanism as the ordinary path, just
            // with the inter-group pause at zero. `.blank` changes nearly
            // every tile at once; starting all of them in one main-actor
            // turn was the frame-rate cap's exact reason for existing.
            scheduleTask = Task { [weak self] in
                await self?.run(transition, silent: true)
            }
            return
        }

        onTransitionStart?(transition.changedCount)
        scheduleTask = Task { [weak self] in
            await self?.run(transition, silent: false)
        }
    }

    /// `silent` uses `setTargetSilently` instead of `setTarget` and skips the
    /// stagger pause between cascade groups; the concurrency cap and
    /// completion draining are identical either way.
    private func run(_ transition: BoardTransition, silent: Bool) async {
        activeCount = 0
        var lastGroup = -1

        for step in transition.steps {
            if Task.isCancelled { return }

            // Wave: pause between cascade groups. Silent has no wave to
            // sequence, so this is skipped entirely rather than staggered
            // with a zero-length sleep.
            if !silent {
                let group = step.order / max(groupSize, 1)
                if group != lastGroup {
                    if lastGroup >= 0 {
                        try? await Task.sleep(for: .seconds(stagger))
                    }
                    lastGroup = group
                }
            }

            // Concurrency cap: wait for a slot.
            while activeCount >= maxConcurrent {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(15))
            }
            if Task.isCancelled { return }

            let tile = tiles[step.index]
            activeCount += 1
            if silent {
                tile.setTargetSilently(step.to)
            } else {
                tile.setTarget(step.to)
            }
            Task { [weak self] in
                await self?.waitUntilSettled(tile)
                self?.activeCount -= 1
            }
        }

        // Drain remaining reels before announcing completion.
        while activeCount > 0 {
            if Task.isCancelled { return }
            try? await Task.sleep(for: .milliseconds(15))
        }
        if Task.isCancelled { return }
        scheduleTask = nil
        onComplete?()
    }

    private func waitUntilSettled(_ tile: FlipTileModel) async {
        while !Task.isCancelled {
            if tile.phase == .idle && tile.settled == tile.target { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Colour a scattering of the unused tiles, silently.
    ///
    /// Deliberately bypasses the transition machinery: no wave, no concurrency
    /// cap, no `onTransitionStart`, no `onComplete`. Decoration is not content,
    /// so it must not announce itself, must not be persisted, and must not
    /// disturb anything that keys off a real transition finishing.
    ///
    /// `currentCells` is untouched, so the content model stays clean — and
    /// because a real transition diffs against the tiles themselves, the next
    /// message clears any decoration on its way past.
    public func applyDecoration(_ colors: [Int: TileColor]) {
        for (index, tile) in tiles.enumerated() {
            // Never decorate a tile that is carrying the message.
            guard index < currentCells.count, currentCells[index] == " " else { continue }
            let desired: Character = colors[index]?.chip ?? " "
            guard tile.target != desired else { continue }
            tile.setTargetSilently(desired)
        }
    }

    /// The tiles the message isn't using.
    public var blankTileIndices: [Int] {
        currentCells.enumerated().compactMap { $0.element == " " ? $0.offset : nil }
    }

    /// Derive the colour seed from the content itself, so the same message
    /// always colours the same way — including after a relaunch from cache.
    private func reseedColoring() {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for cell in currentCells {
            for scalar in String(cell).unicodeScalars {
                hash = (hash ^ UInt64(scalar.value)) &* 0x1000_0000_01B3
            }
        }
        coloring.seed = hash
    }

    /// The colour for a tile, honouring the current scheme.
    public func color(forTileAt index: Int) -> TileColor? {
        guard index < currentCells.count else { return nil }
        return coloring.color(forTileAt: index, glyph: currentCells[index])
    }

    /// What a tile can actually display. Applying the same rule here as the
    /// tiles use keeps `currentCells` honest — otherwise an unrenderable glyph
    /// would look like a permanently pending change on every diff.
    static func renderable(_ glyph: Character) -> Character {
        (CharacterWheel.standard.glyphs.contains(glyph) || glyph.isEmojiGlyph) ? glyph : " "
    }

    private func normalizedLength(_ cells: [Character]) -> [Character] {
        let count = configuration.cellCount
        if cells.count == count { return cells }
        if cells.count > count { return Array(cells.prefix(count)) }
        return cells + Array(repeating: " ", count: count - cells.count)
    }
}
