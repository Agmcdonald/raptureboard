# ADR-002: Screen sleep and OLED burn-in policy (tvOS)

Status: Accepted — Milestone 2
Date: 2026-07-24

## Context

The board is designed to stay on screen for hours. Two risks: the device
sleeping mid-session, and OLED burn-in from a long-static, high-contrast grid.

## Decision

1. **Idle timer disabled while the board is frontmost.**
   `UIApplication.isIdleTimerDisabled = true` on appear, restored on
   disappear. We cannot override system sleep settings, and we never promise
   an always-on display — the app keeps the screen awake only within what the
   user's own tvOS settings allow.
2. **Post-idle dimming.** After 10 minutes without a content change, board
   luminance eases down over 60 seconds to 82 % and stays there until the next
   content change restores full brightness. Subtle enough that the room's
   ambience doesn't visibly change; enough to reduce sustained pixel load.
3. **Continuous luminance drift.** A deterministic ±2 % sine drift with a
   4-minute period runs at all times, so no pixel parks at one exact value for
   hours. Invisible in practice.
4. Implementation is pure math in `RaptureBoardCore/ScreenCarePolicy` (unit
   tested); the tvOS app samples it on a 15-second `TimelineView` clock and
   applies it as whole-board opacity over the near-black background.

## Consequences

- Multi-hour ambient sessions have a defined, tested mitigation behavior.
- The warm-ivory-on-charcoal palette (Design/DESIGN.md) is itself burn-in
  friendly: most of the screen sits near black.
- Marketing/App Review language must describe the sleep behavior honestly
  (see ADR-001 consequence on no auto-launch promises).
