# Audio asset provenance and license

All shipped audio in this directory derives from a single Creative Commons Zero
(public domain) source recording. No rights are reserved against RaptureBoard's
use, modification, or redistribution of these files, including commercially.

## Source

| Field | Value |
|---|---|
| Title | Split Flap Display |
| Author | ngruber |
| Source | https://freesound.org/people/ngruber/sounds/261244/ |
| License | **Creative Commons 0 1.0 Universal (CC0) — Public Domain Dedication** |
| License text | https://creativecommons.org/publicdomain/zero/1.0/ |
| Original format | AIFF, 44.1 kHz, 16-bit, stereo, 124.05 s |
| Uploaded | 15 January 2015 |
| Retrieved | 24 July 2026 |
| Description | A split-flap display of the kind found at a train station for arrivals and departures. |

CC0 imposes no attribution requirement. Credit is given here and in
`THIRD_PARTY_NOTICES.md` as a courtesy and to keep provenance auditable.

## Derivation

The source is a continuous 2-minute recording of a cycling board, not a set of
isolated hits. The shipped samples were cut from it programmatically:

1. Downmixed to mono (a single tile's click needs no stereo image; mono halves
   buffer memory across the voice pool and lets the engine pan per tile if we
   ever want that).
2. DC offset removed — the source carries a +0.018 offset.
3. Onset detection over a short-window RMS envelope located 1693 flap
   transients; candidates were ranked by how far their tail decayed before the
   next flap.
4. Each candidate was cut from ~5 ms before its true attack to the point where
   its tail reached the noise floor, and **rejected automatically** if it
   contained a second transient, started mid-attack, or had a noisy tail.
   Candidates too quiet to normalise without lifting room tone were excluded.
5. Survivors were de-clicked (1.5 ms fade-in, shaped fade-out) and peak
   normalised to −3 dBFS.

Five of sixteen candidates passed validation. The extraction and validation
scripts are reproducible; see the Milestone 5 commit.

## Shipped files

| File | Duration | Peak | Role |
|---|---|---|---|
| `flap_1.wav` | 77.6 ms | −3 dBFS | Single flap step |
| `flap_2.wav` | 68.8 ms | −3 dBFS | Single flap step |
| `flap_3.wav` | 77.6 ms | −3 dBFS | Single flap step |
| `flap_4.wav` | 80.5 ms | −3 dBFS | Single flap step |
| `flap_5.wav` | 54.3 ms | −3 dBFS | Single flap step |
| `board_transition_bed.wav` | 2.60 s | −6 dBFS | Dense-board transition bed |

All are mono, 44.1 kHz, 16-bit PCM WAV. The bed is cut from the densest passage
of the source (~23 flaps/second) and sits 3 dB below the one-shots so it reads
as a texture underneath, not a competing layer.
