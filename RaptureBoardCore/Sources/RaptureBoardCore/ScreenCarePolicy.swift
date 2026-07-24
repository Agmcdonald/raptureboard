import Foundation

/// OLED burn-in mitigation policy for long ambient sessions (ADR-002).
///
/// Pure time-based math so the exact behavior is unit-testable: the tvOS app
/// samples `brightness(lastContentChange:now:)` and multiplies it into the
/// board's rendered luminance. The subtle periodic drift keeps a multi-hour
/// static board from parking every pixel at one value, and the post-idle dim
/// lowers overall output without making the board feel "off".
public struct ScreenCarePolicy: Equatable, Sendable {
    /// Seconds of unchanged content before the board begins to dim.
    public var dimAfter: TimeInterval
    /// Seconds over which the dim eases in once it starts.
    public var dimRampDuration: TimeInterval
    /// Steady-state brightness multiplier after dimming (0...1).
    public var dimmedBrightness: Double
    /// Period of the always-on luminance drift cycle, in seconds.
    public var driftPeriod: TimeInterval
    /// Peak amplitude of the luminance drift (fraction of full brightness).
    public var driftAmplitude: Double

    public init(
        dimAfter: TimeInterval = 10 * 60,
        dimRampDuration: TimeInterval = 60,
        dimmedBrightness: Double = 0.82,
        driftPeriod: TimeInterval = 4 * 60,
        driftAmplitude: Double = 0.02
    ) {
        self.dimAfter = dimAfter
        self.dimRampDuration = dimRampDuration
        self.dimmedBrightness = dimmedBrightness
        self.driftPeriod = driftPeriod
        self.driftAmplitude = driftAmplitude
    }

    public static let standard = ScreenCarePolicy()

    /// Brightness multiplier for the whole board. 1.0 until `dimAfter` seconds
    /// have passed since the last content change, then easing down to
    /// `dimmedBrightness` over `dimRampDuration`.
    public func brightness(lastContentChange: Date, now: Date) -> Double {
        let idle = now.timeIntervalSince(lastContentChange)
        guard idle > dimAfter else { return 1.0 }
        let rampProgress = min(1.0, (idle - dimAfter) / dimRampDuration)
        return 1.0 - (1.0 - dimmedBrightness) * rampProgress
    }

    /// Small deterministic luminance offset that cycles with `driftPeriod`,
    /// always in `-driftAmplitude...driftAmplitude`, zero at phase start.
    public func luminanceDrift(now: Date) -> Double {
        let phase = now.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: driftPeriod) / driftPeriod
        return driftAmplitude * sin(2 * .pi * phase)
    }
}
