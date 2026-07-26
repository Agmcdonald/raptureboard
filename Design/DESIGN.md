# RaptureBoard design language

Directional mockups: [`concepts/raptureboard-tvos-concept.png`](concepts/raptureboard-tvos-concept.png),
[`concepts/raptureboard-ios-concept.png`](concepts/raptureboard-ios-concept.png).
The mockups are directional only — the SwiftUI implementation enforces the exact
22×6 geometry and production copy.

## Principles

- **The TV is an ambient physical object, not an app.** Matte charcoal tile
  field, visible blank cells, fine hinge seams, recessed gaps, restrained depth.
  Almost no persistent interface chrome.
- **Warm ivory typography** — bright enough for couch distance, never glowing
  like neon.
- **The iPhone is the practical control surface.** Composer first, exact board
  preview immediately after, one dominant action (Send to Board). Presets
  secondary and compact. Inline status — never vague modal errors.
- **Color is meaning.** Ember orange only for mechanical/action emphasis;
  muted sage only for connected/success states.

## Color tokens

| Token | Hex | Use |
|---|---|---|
| Background | `#090B0D` | App/screen background, both platforms |
| Surface | `#15191C` | Cards, editor, overlays |
| Tile | `#202428` | Board tile faces |
| Glyph | `#F2E9D8` | Flap characters, warm ivory accents |
| Primary action | `#D8753E` | Ember orange — Send button, mechanical emphasis |
| Connected / success | `#7FA38A` | Muted sage — fills and larger elements |
| Connected indicator | `#5FD98D` | The same sage brought up, for elements too small to carry the muted tone (the 8pt status dot, the sent-confirmation glyph) |
| Informational | `#6E9DAA` | Info banners, hints |
| Warning | warm amber (see iOS concept "Low Capacity") | capacity/normalization warnings |

Define these once as asset-catalog colors / a shared `BoardPalette` and reuse on
both platforms.

## Tile colour

The default board is matte charcoal. Two extras exist:

- **Colour schemes** (`charcoal`, random per tile, random per message) tint
  occupied tiles from a set of three primaries and three secondaries. Card-stock
  colours, not gradients — a split-flap's colours come from printed stock, so a
  small saturated set reads right where a smooth ramp would not. Glyphs flip to
  near-black on bright tiles; ivory on yellow is unreadable at couch distance.
- **Colour chips** are the coloured-square emoji (🟥 🟧 🟨 🟩 🟦 🟪). Typed into
  a message, each becomes a solid colour tile with no glyph, which is what makes
  flags and simple pictures possible without a bespoke editor. Explicit chips
  always outrank the decorative scheme.
- **Empty-tile colour** is separate from the letter scheme, because it is the
  board's background rather than a decoration of the text.

## Motion (Milestones 3–4 starting values)

- **90–140 ms per character-wheel step** (tune on hardware). Current default:
  **138 ms** — tuned up from 110 ms on 2026-07-24 review (flips read too fast).
- **20–35 ms stagger between tile groups**, with a strict concurrency cap.
- **Impact sound at the flap midpoint** — when the top flap strikes the bottom —
  not at transition start (Milestone 5 hooks onto this callback).
- Tile anatomy states from the tvOS concept: REST → IMPACT (top flap mid-fall,
  next glyph half-revealed) → SETTLED.

## tvOS specifics

- 22×6 tile field fills the safe area; blank cells rendered as visible empty
  tiles, subtly distinct.
- Quote layout: horizontally centered lines, vertically centered block,
  attribution as its own trailing line (e.g. `- ELEANOR ROOSEVELT`).
- Status overlay (remote-invoked, compact card on Surface color): iCloud state,
  last update, Sound toggle, Refresh. Nothing else persistent on screen.

## iOS specifics

- Composer: monospaced ivory text on Surface, quiet capacity counter inside the
  editor (`27 / 132` style), warm cursor.
- Exact 22×6 preview using the shared formatter — same geometry as the TV.
- Send to Board: full-width ember orange, leading paper-plane glyph.
  Clear: quiet secondary.
- Presets: compact horizontal cards with glyph icon + char count.
- Ambient Mode screen: toggle + explanation, large selectable category chips
  (selected = ember fill), Rotation and Pin behavior as normal settings rows,
  informational banner in `#6E9DAA`.
- Statuses inline: Connected dot (sage), Low Capacity (amber), offline/iCloud
  states as rows or banners — never bare alerts.
