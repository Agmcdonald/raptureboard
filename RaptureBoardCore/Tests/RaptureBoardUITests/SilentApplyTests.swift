import Foundation
import Testing
@testable import RaptureBoardUI

@MainActor
struct SilentApplyTests {

    @Test func silentApplyDoesNotReportATransition() {
        let coordinator = BoardTransitionCoordinator()
        var reported = 0
        coordinator.onTransitionStart = { _ in reported += 1 }

        coordinator.apply(Array(repeating: Character("A"), count: 132), silent: true)
        #expect(reported == 0)
    }

    @Test func ordinaryApplyStillReportsATransition() {
        let coordinator = BoardTransitionCoordinator()
        var reported = 0
        coordinator.onTransitionStart = { _ in reported += 1 }

        coordinator.apply(Array(repeating: Character("A"), count: 132))
        #expect(reported == 1)
    }

    @Test func silentApplyStillChangesWhatTheTilesShow() {
        let coordinator = BoardTransitionCoordinator()
        let target = Array(repeating: Character("B"), count: 132)
        coordinator.apply(target, silent: true)
        #expect(coordinator.tiles.map(\.target) == target)
    }
}
