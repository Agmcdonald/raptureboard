# RaptureBoard

A split-flap display for the living room. An Apple TV shows a 22×6 board of
mechanical flip tiles; an iPhone writes to it.

Messages sync through the user's private iCloud database, so there is no server
and no account beyond the one already on the device. The TV also runs an ambient
mode that rotates through a quote catalog when nobody is sending anything.

## Platforms

| Target | Role |
|---|---|
| `RaptureBoardTV` | tvOS. The board itself: animation, sound, ambient rotation, screen care. |
| `RaptureBoard` | iOS. The control surface: composer, exact board preview, drawing, settings. |
| `RaptureBoardCore` | Swift package. All logic that isn't a view, plus the shared SwiftUI tile rendering. |

`RaptureBoardCore` has two products — `RaptureBoardCore` (pure, no SwiftUI) and
`RaptureBoardUI` (the tile and board views). Everything deterministic lives in
the pure target so it can be tested without a simulator: text normalization and
wrapping, the character wheel, transition choreography, quote scheduling,
conflict resolution, tile colour, and the drawing canvas.

## Building

Xcode 16 or later. Signing identity comes from an untracked config, so set that
up first:

```bash
cp Signing.xcconfig.example Signing.xcconfig
```

Put your Apple Developer Team ID in it, then open `RaptureBoard.xcodeproj` and
run either scheme.

```bash
swift test --package-path RaptureBoardCore
```

Both apps use CloudKit, so **runtime builds must be signed** — the container
traps at launch without entitlements. Building with `CODE_SIGNING_ALLOWED=NO`
compiles fine and then crashes on first run.

```bash
./Scripts/ci.sh
```

Before a CloudKit build will sync, the schema in
[`Architecture/CloudKitSchema.md`](Architecture/CloudKitSchema.md) has to exist
in the container.

## How it fits together

- [`Architecture/ADR-001-sync.md`](Architecture/ADR-001-sync.md) — why a single
  CloudKit record rather than a message log, and how conflicts resolve.
- [`Architecture/ADR-002-screen-policy.md`](Architecture/ADR-002-screen-policy.md)
  — OLED burn-in mitigation: dimming, luminance drift, pixel shift, and the
  silent decorative tile flips.
- [`Design/DESIGN.md`](Design/DESIGN.md) — locked colour tokens and motion
  values. Worth reading before touching anything visual.
- [`Design/QUOTE-POLICY.md`](Design/QUOTE-POLICY.md) — what may go in the quote
  catalog.

## Third-party assets

The flap samples in `RaptureBoardTV/AudioAssets/` derive from a CC0 recording by
ngruber on Freesound. Provenance, license, and the exact derivation are in
[`AudioAssetLicense.md`](RaptureBoardTV/AudioAssets/AudioAssetLicense.md); the
scripts that reproduce them are in [`Scripts/audio/`](Scripts/audio/).
