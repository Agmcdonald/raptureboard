import Foundation
import RaptureBoardCore
import SwiftUI

/// Drives the composer. Every sync state is explicit and nameable — the guide
/// is specific that vague "something went wrong" alerts are not acceptable.
@Observable
@MainActor
final class ComposerViewModel {

    /// What the Send button and status row are doing right now.
    enum SendState: Equatable {
        case idle
        case saving
        case saved(at: Date)
        case failed(SyncError)

        var isBusy: Bool { self == .saving }
    }

    private let repository: BoardRepository

    var text: String = "" {
        didSet { if text != oldValue { sendState = .idle } }
    }

    private(set) var sendState: SendState = .idle
    private(set) var accountError: SyncError?

    /// Ambient settings the composer owns until Milestone 9 syncs them.
    var pinBehavior: PinBehavior {
        didSet { UserDefaults.standard.set(pinBehavior.rawValue, forKey: "pinBehavior") }
    }
    var ambientEnabled: Bool {
        didSet { UserDefaults.standard.set(ambientEnabled, forKey: "ambientEnabled") }
    }
    var rotationSeconds: Int {
        didSet { UserDefaults.standard.set(rotationSeconds, forKey: "rotationSeconds") }
    }
    var tileColorScheme: TileColorScheme {
        didSet { UserDefaults.standard.set(tileColorScheme.rawValue, forKey: "tileColorScheme") }
    }
    var blankTileColor: TileColor? {
        didSet { UserDefaults.standard.set(blankTileColor?.rawValue, forKey: "blankTileColor") }
    }
    var categories: Set<QuoteCategory> {
        didSet {
            UserDefaults.standard.set(categories.map(\.rawValue), forKey: "ambientCategories")
        }
    }

    init(repository: BoardRepository = CloudBoardRepository()) {
        self.repository = repository
        let defaults = UserDefaults.standard
        pinBehavior = (defaults.string(forKey: "pinBehavior").flatMap(PinBehavior.init(rawValue:))) ?? .defaultBehavior
        ambientEnabled = defaults.object(forKey: "ambientEnabled") as? Bool ?? true
        rotationSeconds = defaults.object(forKey: "rotationSeconds") as? Int ?? 15 * 60
        tileColorScheme = defaults.string(forKey: "tileColorScheme")
            .flatMap(TileColorScheme.init(rawValue:)) ?? .charcoal
        blankTileColor = defaults.string(forKey: "blankTileColor").flatMap(TileColor.init(rawValue:))
        let stored = defaults.stringArray(forKey: "ambientCategories")?.compactMap(QuoteCategory.init(rawValue:))
        // Film and TV ship with no quotes (see Design/QUOTE-POLICY.md), so the
        // default selection is the categories that actually have content.
        categories = Set(stored ?? [.books, .people, .proverbs])
    }

    /// Live analysis of what's typed: layout, capacity, and anything the user
    /// should be told before sending.
    var draft: MessageDraft { MessageDraft(text: text) }

    var canSend: Bool { draft.isSendable && !sendState.isBusy }

    /// Colouring for the preview, seeded from the text so the preview matches
    /// what the TV will show for this exact message.
    var previewColoring: TileColoring {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for cell in draft.board.flatCells {
            for scalar in String(cell).unicodeScalars {
                hash = (hash ^ UInt64(scalar.value)) &* 0x1000_0000_01B3
            }
        }
        return TileColoring(
            scheme: tileColorScheme,
            seed: hash,
            blankTileColor: blankTileColor
        )
    }

    var isConnected: Bool { accountError == nil }

    /// Short status for the header. Always specific.
    var connectionLabel: String {
        if let accountError { return accountError.shortLabel }
        return "Connected"
    }

    /// What the TV reports it is showing. Nil when it has never reported.
    private(set) var boardStatus: BoardStatus?
    private(set) var settingsSyncState: SendState = .idle

    func refreshAccountStatus() async {
        accountError = await repository.accountStatus()
    }

    func refreshBoardStatus() async {
        boardStatus = try? await repository.fetchStatus()
    }

    /// Push settings to the board. Called when the settings sheet is dismissed
    /// rather than on every toggle, so dragging a picker doesn't write once per
    /// intermediate value.
    func commitAmbientSettings() async {
        settingsSyncState = .saving
        do {
            try await repository.updateAmbientSettings(
                pinBehavior: pinBehavior,
                ambientEnabled: ambientEnabled,
                ambientCategories: categories,
                rotationSeconds: rotationSeconds,
                tileColorScheme: tileColorScheme,
                blankTileColor: blankTileColor
            )
            settingsSyncState = .saved(at: Date())
            await refreshBoardStatus()
        } catch let error as SyncError {
            settingsSyncState = .failed(error)
        } catch {
            settingsSyncState = .failed(.unknown(error.localizedDescription))
        }
    }

    /// Pull settings the TV may have changed, so the sheet opens showing what
    /// is actually in force rather than this phone's last known values.
    func loadRemoteSettings() async {
        guard let record = try? await repository.fetchActiveBoard() else { return }
        pinBehavior = record.pinBehavior
        ambientEnabled = record.ambientEnabled
        rotationSeconds = record.rotationSeconds
        tileColorScheme = record.tileColorScheme
        blankTileColor = record.blankTileColor
        if !record.ambientCategories.isEmpty { categories = record.ambientCategories }
    }

    /// Poll the TV's status while the composer is on screen, so "next quote in
    /// 12m" counts down instead of going stale.
    func pollBoardStatus() async {
        while !Task.isCancelled {
            await refreshBoardStatus()
            try? await Task.sleep(for: .seconds(15))
        }
    }

    func send() async {
        guard canSend else { return }
        sendState = .saving
        do {
            // CloudKit first, then local state: the board is the source of
            // truth, so we never claim "sent" for something that didn't land.
            try await repository.saveActiveBoard(
                content: text,
                pinBehavior: pinBehavior,
                ambientEnabled: ambientEnabled,
                ambientCategories: categories,
                rotationSeconds: rotationSeconds
            )
            sendState = .saved(at: Date())
        } catch let error as SyncError {
            sendState = .failed(error)
        } catch {
            sendState = .failed(.unknown(error.localizedDescription))
        }
    }

    func clearBoard() async {
        sendState = .saving
        do {
            try await repository.clearActiveBoard()
            text = ""
            sendState = .saved(at: Date())
        } catch let error as SyncError {
            sendState = .failed(error)
        } catch {
            sendState = .failed(.unknown(error.localizedDescription))
        }
    }

    func apply(_ preset: Preset) {
        text = preset.text
    }

    /// The synced schedule. Loaded with the rest of the record, not separately,
    /// so it cannot drift from what the TV is evaluating.
    private(set) var schedule = Schedule.empty
    private(set) var scheduleError: SyncError?

    func loadSchedule() async {
        guard let record = try? await repository.fetchActiveBoard() else { return }
        schedule = record.schedule
    }

    /// Mutate locally first so the list reacts immediately, then persist. On
    /// failure the local copy is rolled back rather than left lying about what
    /// the TV will actually do.
    private func mutate(_ change: (inout Schedule) -> Void) async {
        let previous = schedule
        var updated = schedule
        change(&updated)
        schedule = updated
        do {
            try await repository.updateSchedule(updated)
            scheduleError = nil
        } catch let error as SyncError {
            schedule = previous
            scheduleError = error
        } catch {
            schedule = previous
            scheduleError = .unknown(error.localizedDescription)
        }
    }

    func addRule(_ rule: ScheduleRule) async {
        await mutate { $0.rules.append(rule) }
    }

    func updateRule(_ rule: ScheduleRule) async {
        await mutate { schedule in
            guard let index = schedule.rules.firstIndex(where: { $0.id == rule.id }) else { return }
            schedule.rules[index] = rule
        }
    }

    func deleteRule(_ id: UUID) async {
        await mutate { $0.rules.removeAll { $0.id == id } }
    }

    func setRuleEnabled(_ id: UUID, _ enabled: Bool) async {
        await mutate { schedule in
            guard let index = schedule.rules.firstIndex(where: { $0.id == id }) else { return }
            schedule.rules[index].isEnabled = enabled
        }
    }
}

extension SyncError {
    /// Terse form for the header chip; `userGuidance` carries the full advice.
    var shortLabel: String {
        switch self {
        case .noAccount: return "Not signed in"
        case .restricted: return "iCloud restricted"
        case .accountTemporarilyUnavailable: return "iCloud unavailable"
        case .networkUnavailable: return "Offline"
        case .serviceUnavailable: return "iCloud unavailable"
        case .quotaExceeded: return "iCloud storage full"
        case .noBoardYet: return "No board yet"
        case .unknown: return "Sync problem"
        }
    }
}
