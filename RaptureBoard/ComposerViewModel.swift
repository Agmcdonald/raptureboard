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
    var categories: Set<QuoteCategory> {
        didSet {
            UserDefaults.standard.set(categories.map(\.rawValue), forKey: "ambientCategories")
        }
    }

    init(repository: BoardRepository = CloudBoardRepository()) {
        self.repository = repository
        let defaults = UserDefaults.standard
        pinBehavior = (defaults.string(forKey: "pinBehavior").flatMap(PinBehavior.init(rawValue:))) ?? .forever
        ambientEnabled = defaults.object(forKey: "ambientEnabled") as? Bool ?? true
        rotationSeconds = defaults.object(forKey: "rotationSeconds") as? Int ?? 15 * 60
        let stored = defaults.stringArray(forKey: "ambientCategories")?.compactMap(QuoteCategory.init(rawValue:))
        // Film and TV ship with no quotes (see Design/QUOTE-POLICY.md), so the
        // default selection is the categories that actually have content.
        categories = Set(stored ?? [.books, .people, .proverbs])
    }

    /// Live analysis of what's typed: layout, capacity, and anything the user
    /// should be told before sending.
    var draft: MessageDraft { MessageDraft(text: text) }

    var canSend: Bool { draft.isSendable && !sendState.isBusy }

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
                rotationSeconds: rotationSeconds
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
        case .unknown: return "Sync problem"
        }
    }
}
