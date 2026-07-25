import Foundation
import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Drives the tvOS board: routes messages into the transition coordinator,
/// tracks iCloud status for the overlay, and drives screen-care (dim/drift)
/// state. CloudKit content currently comes from the Milestone 0 spike record;
/// Milestone 9 swaps in the real board record.
@Observable
@MainActor
final class BoardViewModel {

    /// Placeholder shown before any message has ever arrived (Milestone 7
    /// replaces this with the ambient quote catalog).
    static let welcomeText = """
    THE FUTURE BELONGS TO \
    THOSE WHO BELIEVE IN THE BEAUTY OF THEIR DREAMS
    \n- ELEANOR ROOSEVELT
    """

    private let formatter = BoardFormatter()
    private let spike = FeasibilitySpikeClient()
    private let cache: BoardCache
    let screenCare = ScreenCarePolicy.standard
    let coordinator = BoardTransitionCoordinator()
    private let sound = SoundEngine()

    /// Client revision of what's on screen. Milestone 9 replaces this with the
    /// server-backed revision; until then it only has to increase locally.
    private var revision: Int64 = 0
    /// True when the board on screen came from cache rather than the network,
    /// so the status line stays honest about what the viewer is looking at.
    private(set) var isShowingCachedBoard = false

    /// TV-local sound preference (the guide keeps this device-side rather than
    /// syncing it, since which room is noisy is a per-TV concern).
    var soundEnabled: Bool {
        didSet {
            UserDefaults.standard.set(soundEnabled, forKey: "soundEnabled")
            sound.isEnabled = soundEnabled
        }
    }

    private(set) var lastContentChange = Date()
    private(set) var lastUpdated: Date?
    private(set) var syncError: SyncError?
    private(set) var isRefreshing = false
    /// The whole board as one readable line for VoiceOver (Milestone 2 rule:
    /// one label, not 132 focusable tiles).
    private(set) var accessibilityText = ""
    private var hasShownFirstBoard = false

    private var formatOptions: BoardFormatter.Options {
        .init(horizontalAlignment: .center, verticalAlignment: .middle)
    }

    var statusLine: String {
        if let syncError { return syncError.userGuidance }
        if let lastUpdated {
            return "Updated \(lastUpdated.formatted(date: .omitted, time: .shortened))"
        }
        return isShowingCachedBoard ? "Showing the last saved board" : "Showing the welcome board"
    }

    var isConnected: Bool { syncError == nil && lastUpdated != nil }

    init(cache: BoardCache = BoardCache()) {
        self.cache = cache
        let stored = UserDefaults.standard.object(forKey: "soundEnabled") as? Bool
        soundEnabled = stored ?? true
        sound.isEnabled = soundEnabled

        // Route board events into the sound engine: the transition picks the
        // voicing, each flap's midpoint impact fires a click.
        coordinator.onTransitionStart = { [sound] changed in
            sound.transitionStarted(changedTiles: changed)
        }
        coordinator.onImpact = { [sound] in
            sound.impact()
        }
        // Persist only once the board has settled, so the cache always holds a
        // state the board actually finished rendering.
        coordinator.onComplete = { [weak self] in
            self?.persistCurrentBoard()
        }
    }

    /// Cache-first startup. A cached board is *snapped* into place rather than
    /// animated: replaying a full flip on every launch would be theatre, not
    /// restoration, and would fire a burst of audio for content the viewer was
    /// already looking at. CloudKit is still authoritative — `refresh()` runs
    /// straight after and animates only if what it finds differs.
    func start() {
        guard !hasShownFirstBoard else { return }
        hasShownFirstBoard = true
        sound.prepare()

        if let cached = cache.load(), let cells = cached.cells() {
            coordinator.setImmediately(cells)
            accessibilityText = BoardConfiguration.standard.readableText(from: cells)
            revision = cached.revision
            isShowingCachedBoard = true
        } else {
            // No cache, or one this build can't read: show the default board.
            // This animates, because on a genuine first run the flip *is* the
            // introduction.
            let welcome = formatter.format(Self.welcomeText, options: formatOptions)
            coordinator.apply(welcome)
            accessibilityText = welcome.accessibilityText
        }
        lastContentChange = Date()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            guard let text = try await spike.read() else {
                syncError = nil
                return
            }
            syncError = nil
            lastUpdated = Date()
            show(text)
        } catch let error as SyncError {
            syncError = error
        } catch {
            syncError = .unknown(error.localizedDescription)
        }
    }

    private func show(_ text: String) {
        let formatted = formatter.format(text, options: formatOptions)
        // Identical content is not news: don't animate, don't re-sound, and
        // don't disturb the screen-care idle clock.
        guard formatted.flatCells != coordinator.currentCells else { return }
        revision += 1
        coordinator.apply(formatted)
        accessibilityText = formatted.accessibilityText
        isShowingCachedBoard = false
        lastContentChange = Date()
    }

    /// Writes what is currently on screen. Called on transition completion, so
    /// a relaunch restores the settled board rather than a mid-flip state.
    private func persistCurrentBoard() {
        let state = CachedBoardState(
            content: String(coordinator.currentCells),
            revision: revision,
            updatedAt: Date()
        )
        // The cache is an optimisation; tvOS may purge it at any time and a
        // failed write must never surface to the viewer.
        try? cache.save(state)
    }

    /// Audio follows the app's lifecycle: released when backgrounded, restarted
    /// when the board returns to the foreground.
    func handleScenePhaseActive() {
        sound.resumeAfterInterruption()
    }

    func handleScenePhaseBackground() {
        sound.stop()
    }

    /// Whole-board luminance for burn-in mitigation (ADR-002).
    func boardLuminance(at now: Date) -> Double {
        screenCare.brightness(lastContentChange: lastContentChange, now: now)
            + screenCare.luminanceDrift(now: now)
    }

    #if DEBUG
    /// DEBUG-only: cycle contrasting messages so the transition wave (and the
    /// only-changed-tiles behaviour) can be watched. Env BOARD_DEMO=1.
    func startBoardDemoIfRequested() {
        guard ProcessInfo.processInfo.environment["BOARD_DEMO"] == "1" else { return }
        let messages = [
            "THE FUTURE BELONGS TO THOSE WHO BELIEVE IN THE BEAUTY OF THEIR DREAMS\n- ELEANOR ROOSEVELT",
            "STAY HUNGRY\nSTAY FOOLISH",
            "SO IT GOES",
            "ARRIVING NOW\nGATE 22\nRAPTUREBOARD",
        ]
        Task {
            var index = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                index = (index + 1) % messages.count
                show(messages[index])
            }
        }
    }
    #endif
}
