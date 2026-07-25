import Foundation
import Testing
@testable import RaptureBoardCore

struct BoardTransitionTests {

    let config = BoardConfiguration.standard

    private func grid(_ text: String) -> [Character] {
        // Pad/trim to exactly cellCount for direct control in tests.
        let chars = Array(text)
        if chars.count >= config.cellCount { return Array(chars.prefix(config.cellCount)) }
        return chars + Array(repeating: " ", count: config.cellCount - chars.count)
    }

    @Test func noChangesProducesNoSteps() {
        let cells = grid("HELLO")
        let transition = BoardTransition(from: cells, to: cells, configuration: config)
        #expect(transition.steps.isEmpty)
        #expect(transition.changedCount == 0)
    }

    @Test func onlyChangedTilesAreIncluded() {
        var target = grid("HELLO")
        target[0] = "J" // HELLO -> JELLO, one change
        let transition = BoardTransition(from: grid("HELLO"), to: target, configuration: config)
        #expect(transition.changedCount == 1)
        #expect(transition.steps.first?.index == 0)
        #expect(transition.steps.first?.from == "H")
        #expect(transition.steps.first?.to == "J")
    }

    @Test func stepCarriesRowAndColumn() {
        var target = grid(String(repeating: " ", count: config.cellCount))
        let index = config.columns + 3 // row 1, column 3
        target[index] = "X"
        let transition = BoardTransition(from: grid(""), to: target, configuration: config)
        let step = transition.steps.first
        #expect(step?.index == index)
        #expect(step?.row == 1)
        #expect(step?.column == 3)
    }

    @Test func leftToRightOrdersByReadingOrder() {
        var target = grid(String(repeating: " ", count: config.cellCount))
        let indices = [50, 2, 21, 0, 3]
        for i in indices { target[i] = "Z" }
        let transition = BoardTransition(from: grid(""), to: target, configuration: config, wave: .leftToRight)
        #expect(transition.steps.map(\.index) == indices.sorted())
        #expect(transition.steps.map(\.order) == Array(0..<indices.count))
    }

    @Test func allChangedTilesAnimateWhenEveryCellDiffers() {
        let target = grid(String(repeating: "A", count: config.cellCount))
        let transition = BoardTransition(from: grid(""), to: target, configuration: config)
        #expect(transition.changedCount == config.cellCount)
    }

    @Test func seededRandomIsDeterministicButNotReadingOrder() {
        var target = grid(String(repeating: " ", count: config.cellCount))
        for i in 0..<config.cellCount { target[i] = "A" }
        let a = BoardTransition(from: grid(""), to: target, configuration: config, wave: .seededRandom(42))
        let b = BoardTransition(from: grid(""), to: target, configuration: config, wave: .seededRandom(42))
        let c = BoardTransition(from: grid(""), to: target, configuration: config, wave: .seededRandom(7))
        #expect(a.steps.map(\.index) == b.steps.map(\.index))          // same seed -> same order
        #expect(a.steps.map(\.index) != Array(0..<config.cellCount))   // actually shuffled
        #expect(a.steps.map(\.index) != c.steps.map(\.index))          // different seed -> different
        #expect(Set(a.steps.map(\.index)) == Set(0..<config.cellCount)) // no tile lost
    }

    @Test func mismatchedInputLengthsAreNormalized() {
        // Short current, long target: still exactly cellCount comparison.
        let transition = BoardTransition(from: Array("AB"), to: grid("AB"), configuration: config)
        #expect(transition.changedCount == 0)
    }

    // MARK: Stagger

    @Test func startDelayGroupsTilesByGroupSize() {
        let t = BoardTransition(from: grid(""), to: grid(""), configuration: config)
        // groupSize 22 (a row), 30ms stagger: first row at 0, second row at 30ms.
        #expect(t.startDelay(forOrder: 0, stagger: 0.03, groupSize: 22) == 0)
        #expect(t.startDelay(forOrder: 21, stagger: 0.03, groupSize: 22) == 0)
        #expect(abs(t.startDelay(forOrder: 22, stagger: 0.03, groupSize: 22) - 0.03) < 1e-9)
        #expect(abs(t.startDelay(forOrder: 44, stagger: 0.03, groupSize: 22) - 0.06) < 1e-9)
    }

    @Test func startDelayHandlesGroupSizeOne() {
        let t = BoardTransition(from: grid(""), to: grid(""), configuration: config)
        #expect(abs(t.startDelay(forOrder: 3, stagger: 0.025, groupSize: 1) - 0.075) < 1e-9)
    }
}
