import Foundation
import RaptureBoardCore
import SwiftUI

/// Drives the tvOS board: what the tiles show, iCloud status for the overlay,
/// and screen-care (dim/drift) state. CloudKit content currently comes from
/// the Milestone 0 spike record; Milestone 9 swaps in the real board record.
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
    let screenCare = ScreenCarePolicy.standard

    private(set) var board: BoardFormatter.Result
    private(set) var lastContentChange = Date()
    private(set) var lastUpdated: Date?
    private(set) var syncError: SyncError?
    private(set) var isRefreshing = false

    init() {
        board = formatter.format(
            Self.welcomeText,
            options: .init(horizontalAlignment: .center, verticalAlignment: .middle)
        )
    }

    var statusLine: String {
        if let syncError { return syncError.userGuidance }
        guard let lastUpdated else { return "Showing the welcome board" }
        return "Updated \(lastUpdated.formatted(date: .omitted, time: .shortened))"
    }

    var isConnected: Bool { syncError == nil && lastUpdated != nil }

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
        let formatted = formatter.format(
            text,
            options: .init(horizontalAlignment: .center, verticalAlignment: .middle)
        )
        guard formatted != board else { return }
        board = formatted
        lastContentChange = Date()
    }

    /// Whole-board luminance for burn-in mitigation (ADR-002).
    func boardLuminance(at now: Date) -> Double {
        screenCare.brightness(lastContentChange: lastContentChange, now: now)
            + screenCare.luminanceDrift(now: now)
    }
}
