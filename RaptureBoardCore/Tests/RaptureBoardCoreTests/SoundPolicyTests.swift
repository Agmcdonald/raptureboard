import Foundation
import Testing
@testable import RaptureBoardCore

struct SoundPolicyTests {

    let policy = SoundPolicy.standard

    // MARK: Voicing

    /// The regression that matters: per-step clicks are what make audio last
    /// exactly as long as the tiles keep flipping, because each click is fired
    /// by a real flap impact. A fixed-length bed cannot track a transition
    /// whose duration varies from under a second to nearly eight, so the bed
    /// may only ever *layer under* clicks — never replace them.
    @Test func clicksAlwaysPlayAtEveryDensity() {
        for tiles in 0...132 {
            #expect(policy.voicing(changedTiles: tiles).playsClicks)
        }
    }

    @Test func sparseChangeUsesClicksAlone() {
        #expect(!policy.voicing(changedTiles: 1).playsBed)
        #expect(!policy.voicing(changedTiles: 20).playsBed)
    }

    @Test func denseChangeAddsTransitionBed() {
        #expect(policy.voicing(changedTiles: 132).playsBed)
        #expect(policy.voicing(changedTiles: policy.bedThreshold).playsBed)
    }

    @Test func thresholdBoundaryIsExact() {
        #expect(!policy.voicing(changedTiles: policy.bedThreshold - 1).playsBed)
        #expect(policy.voicing(changedTiles: policy.bedThreshold).playsBed)
    }

    @Test func noChangeAddsNoBed() {
        // Zero changed tiles means nothing plays; caller checks the count.
        #expect(!policy.voicing(changedTiles: 0).playsBed)
    }

    // MARK: Polyphony cap

    @Test func voicesAreCappedAtMax() {
        #expect(policy.canStartVoice(active: 0))
        #expect(policy.canStartVoice(active: policy.maxVoices - 1))
        #expect(!policy.canStartVoice(active: policy.maxVoices))
        #expect(!policy.canStartVoice(active: policy.maxVoices + 5))
    }

    // MARK: Strike variation

    @Test func strikeIsDeterministicForSameStep() {
        #expect(policy.strike(step: 17) == policy.strike(step: 17))
    }

    @Test func consecutiveStrikesUseDifferentSamples() {
        // A repeated sample back-to-back is the "sampled" giveaway we must avoid.
        for step in 0..<50 {
            #expect(policy.strike(step: step).sampleIndex != policy.strike(step: step + 1).sampleIndex)
        }
    }

    @Test func sampleIndexAlwaysInRange() {
        for step in 0..<500 {
            let index = policy.strike(step: step).sampleIndex
            #expect(index >= 0)
            #expect(index < policy.sampleCount)
        }
    }

    @Test func negativeStepsStayInRange() {
        for step in -50..<0 {
            let index = policy.strike(step: step).sampleIndex
            #expect(index >= 0)
            #expect(index < policy.sampleCount)
        }
    }

    @Test func allSamplesGetUsed() {
        let used = Set((0..<200).map { policy.strike(step: $0).sampleIndex })
        #expect(used.count == policy.sampleCount)
    }

    @Test func rateStaysWithinConfiguredVariation() {
        for step in 0..<500 {
            let rate = policy.strike(step: step).rate
            #expect(rate >= 1 - policy.rateVariation - 1e-5)
            #expect(rate <= 1 + policy.rateVariation + 1e-5)
        }
    }

    @Test func gainStaysWithinConfiguredVariationAndNeverExceedsUnity() {
        for step in 0..<500 {
            let gain = policy.strike(step: step).gain
            #expect(gain <= 1 + 1e-5)
            #expect(gain >= 1 - policy.gainVariation - 1e-5)
            #expect(gain > 0)
        }
    }

    @Test func variationActuallyVaries() {
        let rates = Set((0..<40).map { policy.strike(step: $0).rate })
        let gains = Set((0..<40).map { policy.strike(step: $0).gain })
        #expect(rates.count > 5)
        #expect(gains.count > 5)
    }

    @Test func singleSampleConfigurationDoesNotLoopForever() {
        // Degenerate case: with one sample the no-repeat rule cannot hold, and
        // must not trap the caller.
        let single = SoundPolicy(sampleCount: 1)
        #expect(single.strike(step: 3).sampleIndex == 0)
        #expect(single.strike(step: 4).sampleIndex == 0)
    }
}
