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
    private var decorationTask: Task<Void, Never>?
    private var decoration = BlankTileDecoration.standard
    private var decorationStep = 0
    private var decorationLastChange: Date?
    private var schedule = Schedule.empty
    private var scheduleApplication = ScheduleApplication()
    private var reconcileTask: Task<Void, Never>?
    private let refreshPolicy = RefreshPolicy.standard
    /// When a fetch was last *attempted* — successful or not. Debouncing on
    /// attempts rather than successes stops a failing network from turning
    /// every duplicate notification into another doomed request.
    private var lastFetchAttempt: Date?
    /// Diagnostics for how updates are arriving — instantly via push, or on the
    /// reconcile timer. Without this it's guesswork whether push works at all.
    private(set) var liveUpdatesRegistered = false
    private(set) var liveUpdatesError: SyncError?
    private(set) var pushReceivedCount = 0
    /// When settings were last changed on this TV.
    private var settingsChangedLocallyAt: Date?
    /// How long a local settings change outranks incoming ones.
    private static let localSettingsGrace: TimeInterval = 20
    private let repository: BoardRepository
    private let cache: BoardCache
    let screenCare = ScreenCarePolicy.standard
    let coordinator = BoardTransitionCoordinator()
    private let sound = SoundEngine()

    /// The revision of the last CloudKit record applied.
    ///
    /// Only ever set from a record or the cache. It deliberately does *not*
    /// count local ambient rotations: doing so used to inflate it past the
    /// server's revision, after which every incoming message compared as stale
    /// and was silently discarded. A board rotating every 30 seconds outran the
    /// server within minutes and simply stopped accepting messages.
    private var serverRevision: Int64 = 0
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
    /// A `.show` or `.blank` rule holds the board until the next transition,
    /// or ambient rotation would replace it within a minute.
    private var isScheduledMessageShowing = false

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
            self?.publishStatus()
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
        restoreLocalAmbientSettings()

        if let cached = cache.load(), let cells = cached.cells() {
            coordinator.setImmediately(cells)
            accessibilityText = BoardConfiguration.standard.readableText(from: cells)
            serverRevision = cached.revision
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
        // A TV switched on mid-window (e.g. during a `.blank` overnight rule)
        // must land in the right state immediately, not wait for the first
        // rotation tick.
        evaluateSchedule()
        startRotation()
        startDecoration()
        startReconciliation()
        registerForChanges()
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
                self.evaluateSchedule()
                // A `.show` or `.blank` rule holds the board; ambient rotation
                // would otherwise replace it within a minute.
                guard !self.isScheduledMessageShowing else { continue }
                if let quote = self.ambient.rotationDue(isTransitionInFlight: self.coordinator.isAnimating) {
                    self.showAmbient(quote)
                }
            }
        }
    }

    /// Decoration runs on its own clock and deliberately touches nothing else.
    ///
    /// It does not update `lastContentChange`, so dimming still happens on
    /// schedule; it does not touch the rotation clock, so the next quote still
    /// arrives when it was due; and it never runs while a real transition is in
    /// flight, so it can't interleave with a message.
    private func startDecoration() {
        decorationTask?.cancel()
        decorationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                guard self.decoration.isEnabled else { continue }
                guard !self.coordinator.isAnimating else { continue }
                guard self.decoration.shouldAdvance(
                    lastChange: self.decorationLastChange, now: Date()
                ) else { continue }

                self.decorationStep += 1
                self.decorationLastChange = Date()
                self.coordinator.applyDecoration(
                    self.decoration.selection(
                        blankIndices: self.coordinator.blankTileIndices,
                        step: self.decorationStep
                    )
                )
            }
        }
    }

    var isDecorationEnabled: Bool { decoration.isEnabled }

    func setDecorationEnabled(_ enabled: Bool) {
        decoration.isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "blankTileDecoration")
        if enabled {
            decorationLastChange = nil
        } else {
            // Clear what's already on screen, still silently.
            coordinator.applyDecoration([:])
        }
    }

    private func showAmbient(_ quote: Quote) {
        let board = formatter.format(quote.boardText, options: formatOptions)
        guard board.flatCells != coordinator.currentCells else { return }
        coordinator.apply(board)
        accessibilityText = board.accessibilityText
        isShowingCachedBoard = false
        lastContentChange = Date()
    }

    /// A change notification arrived. Debounced, because CloudKit can deliver
    /// the same change more than once and replaying a transition looks broken.
    func handleChangeNotification() async {
        pushReceivedCount += 1
        guard refreshPolicy.shouldFetchForNotification(lastFetch: lastFetchAttempt, now: Date()) else {
            return
        }
        await refresh()
        evaluateSchedule()
    }

    /// Tell the phone what this TV is showing and when it next changes.
    /// Best-effort: a failure here must never disturb the board.
    private func publishStatus() {
        Task { [repository, ambient, coordinator] in
            let status = BoardStatus(
                displayedText: BoardConfiguration.standard.readableText(from: coordinator.currentCells),
                isPinned: ambient.isPinned,
                pinExpiresAt: ambient.pinExpiresAt,
                lastRotationAt: ambient.lastRotationAt,
                nextRotationAt: ambient.nextRotationAt,
                ambientEnabled: ambient.policy.isAmbientEnabled,
                updatedAt: Date()
            )
            try? await repository.publishStatus(status)
        }
    }

    /// The safety net for pushes that were delayed, dropped, or never sent.
    /// Runs only while the board is frontmost.
    private func startReconciliation() {
        reconcileTask?.cancel()
        reconcileTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                guard self.refreshPolicy.shouldReconcile(lastFetch: self.lastFetchAttempt, now: Date())
                else { continue }
                await self.refresh()
            }
        }
    }

    /// Register for change notifications. Failure is not fatal — it only means
    /// updates arrive on the reconcile interval instead of instantly — but it
    /// is recorded so the diagnostics can say which mode is actually in use.
    private func registerForChanges() {
        guard let cloud = repository as? CloudBoardRepository else { return }
        Task { [weak self] in
            do {
                try await cloud.ensureSubscription()
                self?.liveUpdatesError = nil
                self?.liveUpdatesRegistered = true
            } catch let error as SyncError {
                self?.liveUpdatesError = error
                self?.liveUpdatesRegistered = false
            } catch {
                self?.liveUpdatesError = .unknown(error.localizedDescription)
                self?.liveUpdatesRegistered = false
            }
        }
    }

    /// How updates are reaching this TV, for the diagnostics row.
    var liveUpdatesDescription: String {
        if let liveUpdatesError { return "Checking every \(reconcileSeconds)s — \(liveUpdatesError.shortReason)" }
        if !liveUpdatesRegistered { return "Registering…" }
        if pushReceivedCount > 0 { return "Instant (\(pushReceivedCount) received)" }
        return "Registered — also checking every \(reconcileSeconds)s"
    }

    private var reconcileSeconds: Int { Int(refreshPolicy.activeReconcileInterval) }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        lastFetchAttempt = Date()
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
        schedule = record.schedule

        // Strictly newer only. An equal revision means we have already applied
        // this record, and re-applying would drag a pinned message back over
        // whatever ambient rotated to since.
        guard record.revision > serverRevision else { return }
        serverRevision = record.revision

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
        // A local change made moments ago wins: a fetch already in flight when
        // the viewer pressed a button carries the values they just replaced.
        if let changedAt = settingsChangedLocallyAt,
           Date().timeIntervalSince(changedAt) < Self.localSettingsGrace {
            return
        }
        if ambient.policy.isAmbientEnabled != record.ambientEnabled {
            ambient.policy.isAmbientEnabled = record.ambientEnabled
        }
        let interval = TimeInterval(record.rotationSeconds)
        if ambient.policy.rotationInterval != interval {
            ambient.policy.rotationInterval = interval
        }
        if ambient.categories != record.ambientCategories, !record.ambientCategories.isEmpty {
            ambient.categories = record.ambientCategories
        }
        if ambient.pinBehavior != record.pinBehavior {
            ambient.pinBehavior = record.pinBehavior
        }
        if coordinator.coloring.scheme != record.tileColorScheme {
            coordinator.coloring.scheme = record.tileColorScheme
        }
        if coordinator.coloring.blankTileColor != record.blankTileColor {
            coordinator.coloring.blankTileColor = record.blankTileColor
        }
    }

    /// A message shown on the board: a hand-sent message by default, which
    /// pins — ambient rotation will not take it back until the pin expires or
    /// the user clears it.
    ///
    /// `pinning: false` is for the schedule's own `.show` rule. The pin means
    /// "a human sent this, so let it stand" — a scheduled message is the
    /// schedule doing its job, not a human sending anything, and claiming the
    /// pin anyway would be actively harmful: under `.forever` (the default
    /// pin behaviour) it would never release, silently freezing the schedule
    /// after its first `.show`. `isScheduledMessageShowing` is what holds a
    /// scheduled message instead, and it is released by the next scheduled
    /// transition rather than a timer.
    private func show(_ text: String, pinning: Bool = true) {
        let formatted = formatter.format(text, options: formatOptions)
        if pinning {
            // A real hand-sent message always wins, even over a scheduled
            // message currently on screen — nothing should be left claiming
            // to be "the scheduled message" once a human has spoken.
            isScheduledMessageShowing = false
            // Identical content is not news: don't animate, don't re-sound, and
            // don't disturb the screen-care idle clock. Still refresh the pin, so
            // resending the same message renews its hold on the board.
            ambient.pinUserMessage()
        }
        guard formatted.flatCells != coordinator.currentCells else { return }
        coordinator.apply(formatted)
        accessibilityText = formatted.accessibilityText
        isShowingCachedBoard = false
        lastContentChange = Date()
    }

    /// Re-evaluated on the rotation tick, on record change, and on foreground.
    /// Never fires like an alarm — it asks what should be showing now, which is
    /// why a TV switched on mid-window lands in the right state.
    private func evaluateSchedule(now: Date = Date()) {
        guard let decision = scheduleApplication.decide(
            schedule: schedule, now: now, isPinned: ambient.isPinned
        ) else { return }

        guard case .apply(let rule, let occurrence) = decision else { return }
        scheduleApplication.lastAppliedOccurrence = occurrence

        switch rule.action {
        case .show(let text):
            // Displayed, not written to `content`: the schedule must not edit
            // the record that stores it, and the phone must not report a
            // scheduled message as one someone sent. Not pinned either — see
            // `show(_:pinning:)` — only `isScheduledMessageShowing` holds it.
            ambient.scheduledCategories = nil
            isScheduledMessageShowing = true
            show(text, pinning: false)

        case .ambient(let categories):
            ambient.scheduledCategories = categories
            isScheduledMessageShowing = false
            ambient.rotateSoon(now: now)

        case .blank:
            ambient.scheduledCategories = nil
            isScheduledMessageShowing = true
            // Silent: a board clacking to black at 11pm is the wrong behaviour,
            // and going dark is the one action whose purpose is getting out of
            // the way. Uses the silent path added in Step 5 — `applyDecoration`
            // is for colour and deliberately skips message tiles.
            coordinator.apply(
                Array(repeating: Character(" "), count: coordinator.configuration.cellCount),
                silent: true
            )
        }
        publishStatus()
    }

    /// Writes what is currently on screen. Called on transition completion, so
    /// a relaunch restores the settled board rather than a mid-flip state.
    private func persistCurrentBoard() {
        let state = CachedBoardState(
            content: String(coordinator.currentCells),
            revision: serverRevision,
            updatedAt: Date()
        )
        // The cache is an optimisation; tvOS may purge it at any time and a
        // failed write must never surface to the viewer.
        try? cache.save(state)
    }

    // MARK: - Settings changed on the TV itself

    /// These take effect immediately, persist locally, **and** are pushed to
    /// CloudKit so the phone agrees. Settings changed in either place win in
    /// both — a setting that silently reverted on the next fetch was worse than
    /// either device being authoritative.

    func setAmbientEnabled(_ enabled: Bool) {
        ambient.policy.isAmbientEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "tvAmbientEnabled")
        if enabled { ambient.rotateSoon() }
        pushSettings()
    }

    /// Tile colour scheme. TV-local: which board looks best is a per-room
    /// judgement, and it doesn't change what the board says.
    var tileColorScheme: TileColorScheme {
        coordinator.coloring.scheme
    }

    func setTileColorScheme(_ scheme: TileColorScheme) {
        coordinator.coloring.scheme = scheme
        UserDefaults.standard.set(scheme.rawValue, forKey: "tileColorScheme")
        pushSettings()
    }

    var blankTileColor: TileColor? { coordinator.coloring.blankTileColor }

    func setBlankTileColor(_ color: TileColor?) {
        coordinator.coloring.blankTileColor = color
        UserDefaults.standard.set(color?.rawValue, forKey: "blankTileColor")
        pushSettings()
    }

    func setRotationInterval(seconds: Int) {
        ambient.policy.rotationInterval = TimeInterval(seconds)
        UserDefaults.standard.set(seconds, forKey: "tvRotationSeconds")
        pushSettings()
    }

    func toggleCategory(_ category: QuoteCategory) {
        var categories = ambient.categories
        if categories.contains(category) {
            categories.remove(category)
        } else {
            categories.insert(category)
        }
        ambient.categories = categories
        UserDefaults.standard.set(categories.map(\.rawValue), forKey: "tvAmbientCategories")
        // Show something from the new selection rather than waiting out the
        // current interval.
        if !categories.isEmpty { ambient.rotateSoon() }
        pushSettings()
    }

    /// Publish this TV's settings, and hold off applying remote settings
    /// briefly. Without that pause an in-flight fetch carrying the old values
    /// would land a moment later and undo what the viewer just chose.
    private func pushSettings() {
        settingsChangedLocallyAt = Date()
        Task { [repository, ambient] in
            try? await repository.updateAmbientSettings(
                pinBehavior: ambient.pinBehavior,
                ambientEnabled: ambient.policy.isAmbientEnabled,
                ambientCategories: ambient.categories,
                rotationSeconds: Int(ambient.policy.rotationInterval),
                tileColorScheme: coordinator.coloring.scheme,
                blankTileColor: coordinator.coloring.blankTileColor
            )
        }
    }

    private func restoreLocalAmbientSettings() {
        let defaults = UserDefaults.standard
        if let enabled = defaults.object(forKey: "tvAmbientEnabled") as? Bool {
            ambient.policy.isAmbientEnabled = enabled
        }
        if let seconds = defaults.object(forKey: "tvRotationSeconds") as? Int, seconds > 0 {
            ambient.policy.rotationInterval = TimeInterval(seconds)
        }
        if let raw = defaults.string(forKey: "tileColorScheme"),
           let scheme = TileColorScheme(rawValue: raw) {
            coordinator.coloring.scheme = scheme
        }
        coordinator.coloring.blankTileColor = defaults.string(forKey: "blankTileColor")
            .flatMap(TileColor.init(rawValue:))
        if let enabled = defaults.object(forKey: "blankTileDecoration") as? Bool {
            decoration.isEnabled = enabled
        }
        if let raw = defaults.stringArray(forKey: "tvAmbientCategories") {
            let restored = Set(raw.compactMap(QuoteCategory.init(rawValue:)))
            if !restored.isEmpty { ambient.categories = restored }
        }
    }

    /// Audio follows the app's lifecycle: released when backgrounded, restarted
    /// when the board returns to the foreground.
    func handleScenePhaseActive() {
        sound.resumeAfterInterruption()
    }

    func handleScenePhaseBackground() {
        // Deliberately does not tear the audio engine down. tvOS suspends a
        // background app anyway, and stopping/restarting around every trip to
        // the Home screen is what made the board come back silent.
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
