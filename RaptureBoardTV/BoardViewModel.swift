import Foundation
import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Drives the tvOS board: routes messages into the transition coordinator,
/// tracks iCloud status for the overlay, and drives screen-care (dim/drift)
/// state. Board content comes from the authoritative CloudKit record; the
/// cache only decides what is on screen before the first fetch returns.
@Observable
@MainActor
final class BoardViewModel {

    /// Last resort only: shown if the bundled quote catalog is unreadable, so
    /// the board still says something rather than sitting blank.
    static let fallbackText = "RAPTUREBOARD"

    private let formatter = BoardFormatter()
    let ambient = AmbientModeController()
    private var rotationTask: Task<Void, Never>?
    private let repository: BoardRepository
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

    /// Shared with the iPhone composer's preview so the two can never disagree
    /// about layout (Milestone 8 definition of done).
    private var formatOptions: BoardFormatter.Options { .message }

    var statusLine: String {
        if let syncError { return syncError.userGuidance }
        if let lastUpdated {
            return "Updated \(lastUpdated.formatted(date: .omitted, time: .shortened))"
        }
        return isShowingCachedBoard ? "Showing the last saved board" : "Showing the welcome board"
    }

    var isConnected: Bool { syncError == nil && lastUpdated != nil }

    init(
        cache: BoardCache = BoardCache(),
        repository: BoardRepository = CloudBoardRepository()
    ) {
        self.cache = cache
        self.repository = repository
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
            // Fresh install: an ambient quote appears at once, so the TV is
            // alive out of the box with no iPhone paired. This one animates,
            // because on a genuine first run the flip *is* the introduction.
            let first = ambient.firstQuote()
            let board = formatter.format(first?.boardText ?? Self.fallbackText, options: formatOptions)
            coordinator.apply(board)
            accessibilityText = board.accessibilityText
        }
        lastContentChange = Date()
        startRotation()
    }

    /// Ambient rotation ticks often and cheaply; the policy decides whether
    /// anything actually happens, so a tick during a transition or a pinned
    /// message simply defers.
    private func startRotation() {
        rotationTask?.cancel()
        rotationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                if let quote = self.ambient.rotationDue(isTransitionInFlight: self.coordinator.isAnimating) {
                    self.showAmbient(quote)
                }
            }
        }
    }

    private func showAmbient(_ quote: Quote) {
        let board = formatter.format(quote.boardText, options: formatOptions)
        guard board.flatCells != coordinator.currentCells else { return }
        revision += 1
        coordinator.apply(board)
        accessibilityText = board.accessibilityText
        isShowingCachedBoard = false
        lastContentChange = Date()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let record = try await repository.fetchActiveBoard()
            syncError = nil
            lastUpdated = Date()
            guard let record else { return }
            apply(record)
        } catch let error as SyncError {
            // The board keeps showing whatever it has; only the status changes.
            syncError = error
        } catch {
            syncError = .unknown(error.localizedDescription)
        }
    }

    /// Apply an authoritative record: settings first, then content.
    private func apply(_ record: BoardRecord) {
        applyAmbientSettings(from: record)

        // Older or equal revisions are stale — the board already shows
        // something at least as new.
        guard record.revision >= revision else { return }
        revision = record.revision

        // Empty content means the user cleared the board; hand it back to
        // ambient rotation rather than showing 132 blank tiles.
        guard !record.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            ambient.clearPin()
            return
        }
        show(record.content)
    }

    /// Settings synced from the iPhone. Applied without restarting rotation
    /// unless something actually changed, so a routine fetch never resets the
    /// clock on the quote currently showing.
    private func applyAmbientSettings(from record: BoardRecord) {
        if ambient.policy.isAmbientEnabled != record.ambientEnabled {
            ambient.policy.isAmbientEnabled = record.ambientEnabled
        }
        let interval = TimeInterval(record.rotationMinutes * 60)
        if ambient.policy.rotationInterval != interval {
            ambient.policy.rotationInterval = interval
        }
        if ambient.categories != record.ambientCategories, !record.ambientCategories.isEmpty {
            ambient.categories = record.ambientCategories
        }
        if ambient.pinBehavior != record.pinBehavior {
            ambient.pinBehavior = record.pinBehavior
        }
    }

    /// A message the user sent. This pins the board — ambient rotation will not
    /// take it back until the pin expires or the user clears it.
    private func show(_ text: String) {
        let formatted = formatter.format(text, options: formatOptions)
        // Identical content is not news: don't animate, don't re-sound, and
        // don't disturb the screen-care idle clock. Still refresh the pin, so
        // resending the same message renews its hold on the board.
        ambient.pinUserMessage()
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
