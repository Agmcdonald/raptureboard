# Audio asset extraction

Reproduces the shipped samples in `RaptureBoardTV/AudioAssets/` from the CC0
source recording. Provenance and licensing: see
[`AudioAssetLicense.md`](../../RaptureBoardTV/AudioAssets/AudioAssetLicense.md).

These scripts are **build-time tooling, not shipped code** — nothing in the app
depends on them. They exist so the derivation from source to asset is auditable
and repeatable rather than a one-off manual edit.

## Prerequisites

`ffmpeg` and Python with `numpy`:

```bash
python3 -m venv .venv && ./.venv/bin/pip install numpy
```

## Steps

Download the source (Freesound requires an account) from
<https://freesound.org/people/ngruber/sounds/261244/>, then:

```bash
ffmpeg -y -i 261244__ngruber__split-flap-display.aiff -ac 1 -ar 44100 -c:a pcm_s16le source_mono.wav
```

```bash
./.venv/bin/python Scripts/audio/analyze.py source_mono.wav
```

`analyze.py` reports the noise floor, detects flap onsets, and ranks them by how
cleanly each one decays before the next flap. Its candidate list feeds
`CANDIDATES` in `extract.py`; the densest-window figure feeds `START` in
`bed.py`.

```bash
./.venv/bin/python Scripts/audio/extract.py source_mono.wav out/
./.venv/bin/python Scripts/audio/verify.py out/
./.venv/bin/python Scripts/audio/bed.py source_mono.wav out/board_transition_bed.wav
```

`extract.py` cuts each candidate, truncates it before any second transient, and
**rejects** anything with a slow attack, an edge click, or a noisy tail —
keeping the first five that pass. `verify.py` re-checks the written files
independently, so a sample that survives extraction is validated twice by
separate code.

Expect roughly a third of candidates to be rejected; that is the tool working,
not a failure. The source is a continuously cycling board, so most flaps have a
neighbour bleeding into their tail.
