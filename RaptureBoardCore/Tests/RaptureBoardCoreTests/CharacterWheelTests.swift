import Foundation
import Testing
@testable import RaptureBoardCore

struct CharacterWheelTests {

    let wheel = CharacterWheel.standard

    @Test func wheelCoversStandardGlyphSetExactlyOnce() {
        #expect(Set(wheel.glyphs) == BoardConfiguration.standard.allowedGlyphs)
        #expect(wheel.glyphs.count == BoardConfiguration.standard.allowedGlyphs.count)
    }

    @Test func wheelRestsOnBlank() {
        #expect(wheel.glyphs.first == " ")
    }

    @Test func adjacentStepIsSingleFlip() {
        #expect(wheel.steps(from: "A", to: "B") == ["B"])
    }

    @Test func forwardTravelPassesIntermediateGlyphs() {
        #expect(wheel.steps(from: "A", to: "D") == ["B", "C", "D"])
    }

    @Test func samePositionNeedsNoSteps() {
        #expect(wheel.steps(from: "Q", to: "Q") == [])
    }

    @Test func travelWrapsPastEndOfWheel() {
        // "=" is the last glyph; one more step lands on blank, then A.
        #expect(wheel.steps(from: "=", to: "A") == [" ", "A"])
    }

    @Test func backwardTargetsWrapTheLongWayForward() {
        // A real wheel cannot reverse: B → A passes through the whole wheel.
        let steps = wheel.steps(from: "B", to: "A")
        #expect(steps.count == wheel.glyphs.count - 1)
        #expect(steps.last == "A")
        #expect(!steps.dropLast().contains("A"))
    }

    @Test func offWheelGlyphsFlipInASingleStep() {
        // Emoji aren't on the physical wheel, so they can't be reeled to.
        #expect(wheel.steps(from: "😀", to: "A") == ["A"])
        #expect(wheel.steps(from: "A", to: "😀") == ["😀"])
    }

    @Test func everyStepIsAdjacentOnTheWheel() {
        let steps = wheel.steps(from: "X", to: "5")
        var position = wheel.glyphs.firstIndex(of: "X")!
        for glyph in steps {
            position = (position + 1) % wheel.glyphs.count
            #expect(wheel.glyphs[position] == glyph)
        }
    }
}

struct TileTransitionPlanTests {

    @Test func planCarriesWheelSteps() {
        let plan = TileTransitionPlan(from: "A", to: "C")
        #expect(plan.steps == ["B", "C"])
    }

    @Test func planForNoChangeIsEmptyWithZeroDuration() {
        let plan = TileTransitionPlan(from: "K", to: "K")
        #expect(plan.steps.isEmpty)
        #expect(plan.totalDuration == 0)
    }

    @Test func totalDurationIsStepsTimesStepDuration() {
        let plan = TileTransitionPlan(from: "A", to: "D", stepDuration: 0.1)
        #expect(abs(plan.totalDuration - 0.3) < 1e-9)
    }

    @Test func stepDurationIsClampedToDesignRange() {
        #expect(TileTransitionPlan(from: "A", to: "B", stepDuration: 0.01).stepDuration == 0.090)
        #expect(TileTransitionPlan(from: "A", to: "B", stepDuration: 9).stepDuration == 0.140)
    }

    @Test func defaultStepDurationIsWithinDesignRange() {
        #expect(TileTransitionPlan.stepDurationRange.contains(TileTransitionPlan.defaultStepDuration))
    }
}
