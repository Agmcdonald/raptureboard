import Foundation

/// Decides *what* the board should sound like; the platform engine only obeys.
/// Pure and deterministic so the mixing rules are unit-testable without audio
/// hardware — the same split used for `ScreenCarePolicy`.
///
/// Two jobs: keep a dense transition from becoming a machine-gun of identical
/// clicks, and keep every click slightly different so the board sounds
/// mechanical rather than sampled.
public struct SoundPolicy: Equatable, Sendable {

    /// How a transition should be voiced.
    ///
    /// Clicks are always on: each one is fired by a real flap impact, so the
    /// audio necessarily lasts exactly as long as the tiles keep moving. A
    /// transition can run anywhere from a fraction of a second to nearly eight
    /// (a tile may reel most of the way around the wheel), which no
    /// fixed-length recording can track — so the bed only ever *layers under*
    /// clicks to add body on dense changes. It must never replace them.
    public struct Voicing: Equatable, Sendable {
        /// Per-flap clicks. Always true; kept explicit so the guarantee is
        /// visible and testable rather than implied.
        public let playsClicks: Bool
        /// Whether the dense-board bed layers underneath.
        public let playsBed: Bool
    }

    /// One click's parameters.
    public struct Strike: Equatable, Sendable {
        /// Index into the available one-shot samples.
        public let sampleIndex: Int
        /// Playback rate multiplier (pitch variation).
        public let rate: Float
        /// Linear gain multiplier.
        public let gain: Float
    }

    /// Changed-tile count at or above which the bed replaces per-step clicks.
    public var bedThreshold: Int
    /// Hard cap on simultaneously sounding clicks.
    public var maxVoices: Int
    /// Number of distinct one-shot samples available.
    public var sampleCount: Int
    /// Playback-rate variation, ± this fraction (0.06 ≈ ±1 semitone).
    public var rateVariation: Float
    /// Gain variation, ± this fraction below unity.
    public var gainVariation: Float

    public init(
        bedThreshold: Int = 56,
        maxVoices: Int = 12,
        sampleCount: Int = 5,
        rateVariation: Float = 0.06,
        gainVariation: Float = 0.22
    ) {
        self.bedThreshold = bedThreshold
        self.maxVoices = maxVoices
        self.sampleCount = sampleCount
        self.rateVariation = rateVariation
        self.gainVariation = gainVariation
    }

    public static let standard = SoundPolicy()

    /// Whether a transition touching `changedTiles` tiles is voiced per-step or
    /// as one bed.
    public func voicing(changedTiles: Int) -> Voicing {
        Voicing(playsClicks: true, playsBed: changedTiles >= bedThreshold)
    }

    /// Deterministic per-strike variation. `step` is a monotonically
    /// increasing impact counter, so the same board transition always sounds
    /// the same while consecutive clicks always differ.
    public func strike(step: Int) -> Strike {
        let noise = Self.hash(step)

        // Walk the sample list by a stride coprime with its length: every
        // sample gets used, and consecutive strikes never repeat one. The
        // walk stays deterministic — variation comes from rate and gain.
        let count = max(1, sampleCount)
        let stride = count > 1 ? Self.coprimeStride(for: count) : 1
        let index = Self.mod(step * stride, count)

        // Two independent fractions in -1...1 from separate hash bits.
        let rateUnit = Self.signedUnit(noise >> 8)
        let gainUnit = Self.signedUnit(noise >> 40)

        return Strike(
            sampleIndex: index,
            rate: 1 + rateVariation * rateUnit,
            // Gain only ever cuts, so a strike never clips the normalised sample.
            gain: 1 - gainVariation * abs(gainUnit)
        )
    }

    /// Whether a new click may start given how many are already sounding.
    public func canStartVoice(active: Int) -> Bool {
        active < maxVoices
    }

    // MARK: - Deterministic variation helpers

    /// SplitMix64 finalizer — cheap, well-distributed, and stable across
    /// platforms so a given transition always sounds identical.
    private static func hash(_ step: Int) -> UInt64 {
        var z = UInt64(bitPattern: Int64(step)) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Smallest stride > 1 coprime with `count`, so stepping by it cycles
    /// through every sample without landing on the same one twice in a row.
    private static func coprimeStride(for count: Int) -> Int {
        for candidate in 2..<max(3, count) where gcd(candidate, count) == 1 {
            return candidate
        }
        return 1
    }

    /// Always-positive modulo; Swift's `%` keeps the sign of the dividend, so
    /// a negative impact counter would otherwise index out of bounds.
    private static func mod(_ value: Int, _ modulus: Int) -> Int {
        let r = value % modulus
        return r < 0 ? r + modulus : r
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var (a, b) = (a, b)
        while b != 0 { (a, b) = (b, a % b) }
        return abs(a)
    }

    /// Maps hash bits to a Float in -1...1.
    private static func signedUnit(_ bits: UInt64) -> Float {
        Float(Double(bits & 0xFFFF) / 65535.0) * 2 - 1
    }
}
