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

5. **Pixel shifting.** The whole board traces a slow ellipse of ±12 pt over
   7 minutes. This is the single most effective mitigation available to an
   app, and it is what TV manufacturers themselves do: a tile edge that never
   sits on the same pixel twice cannot burn a tile edge into the panel. The
   path is an ellipse rather than a circle, and the vertical component runs at
   a different rate to the horizontal, so pixels don't all return to their
   starting positions together each cycle. At 7 minutes per orbit the motion
   is far too slow to notice.

## Techniques considered and their standing

| Technique | Status | Notes |
|---|---|---|
| Dark palette | **Shipped** (Design/DESIGN.md) | Most of the board sits near black. The best mitigation is not lighting the pixel in the first place. |
| Content rotation | **Shipped** (Milestone 7) | Ambient rotation changes what's lit. A shorter rotation interval is genuinely protective, not just decorative. |
| Post-idle dimming | **Shipped** | Lowers sustained load without the room noticing. |
| Luminance drift | **Shipped** | ±2 % so no pixel holds one exact value for hours. |
| Pixel shifting | **Shipped** | Highest-value technique; see above. |
| Cap peak white | Partly | The ivory glyph is `#F2E9D8`, not pure white, which already helps. Could be capped further if a panel proves sensitive. |
| Long-idle blackout | **Not shipped** | After several hours untouched, fade to black entirely. Effective, but it converts an ambient display into a blank screen, which is the opposite of the product. Better handled by the TV's own sleep timer. |
| Periodic full-board reflip | **Not shipped** | Flipping every tile exercises pixels, but it makes noise and motion for no informational reason. Rotation already achieves this where it matters. |
| Colouring the unused tiles | **Shipped** (off by default) | Silently flips a scattering of the empty tiles to colour every 45 s, moving the load on exactly the pixels most at risk of holding one value for days. Deliberately makes **no sound** — the click means the board is telling you something, and decoration that clicked would make the audio meaningless — and deliberately counts as **no activity**, so dimming still happens on schedule and the next quote still arrives when it was due. |
| Vary vertical alignment between messages | **Candidate** | Cheap, and would move the text block rather than only nudging it. Worth adding if long pinned messages prove to be the risk. |

The honest summary: a pinned message left on screen for days is the real risk,
and no in-app technique fully removes it. Shifting, dimming and drift reduce it
substantially; a rotation interval that actually rotates removes most of what's
left.

## Consequences

- Multi-hour ambient sessions have a defined, tested mitigation behavior.
- The warm-ivory-on-charcoal palette (Design/DESIGN.md) is itself burn-in
  friendly: most of the screen sits near black.
- Marketing/App Review language must describe the sleep behavior honestly
  (see ADR-001 consequence on no auto-launch promises).
