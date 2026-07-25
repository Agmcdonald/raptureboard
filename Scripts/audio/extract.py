"""Cut and validate one-shot flap samples, keeping only those that pass.

Improvements over the first pass:
  * truncate before any secondary transient instead of letting it bleed in
  * enough lead-in that the cut starts in room tone, not mid-attack
  * reject candidates too quiet to normalise without lifting the noise floor
"""
import sys
import wave
from pathlib import Path

import numpy as np

src, outdir = sys.argv[1], Path(sys.argv[2])
outdir.mkdir(parents=True, exist_ok=True)
for old in outdir.glob("flap_*.wav"):
    old.unlink()

with wave.open(src, "rb") as w:
    rate = w.getframerate()
    x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float64) / 32768.0
x -= x.mean()

# Ranked by tail cleanliness from analyze.py; quiet outliers excluded because
# normalising a -30 dBFS peak would drag the room tone up with it.
CANDIDATES = [54.214, 103.893, 67.825, 112.789, 94.409, 13.203, 70.448, 31.774,
              13.488, 90.903, 110.064, 69.320, 12.456, 91.739, 90.187, 55.031]

PEAK_TARGET = 10 ** (-3.0 / 20)
WIN = 128
MIN_SRC_PEAK = 0.10   # ~-20 dBFS in the source
MIN_MS, MAX_MS = 45, 150


def env_db(seg):
    n = max(1, len(seg) // WIN)
    e = np.sqrt(np.array([np.mean(seg[i * WIN:(i + 1) * WIN] ** 2) for i in range(n)]) + 1e-12)
    return 20 * np.log10(e + 1e-12)


def build(t):
    centre = int(t * rate)
    local_max = np.abs(x[centre:centre + int(0.010 * rate)]).max()
    if local_max < MIN_SRC_PEAK:
        return None, f"too quiet in source ({20*np.log10(local_max+1e-12):.1f}dBFS)"

    # True attack = last quiet sample before the onset.
    look = int(0.030 * rate)
    lo = max(0, centre - look)
    pre = x[lo:centre]
    below = np.where(np.abs(pre) < local_max * 0.04)[0]
    attack = lo + below[-1] if len(below) else centre

    # Find a secondary transient after the decay and stop short of it.
    scan = x[attack:attack + int(MAX_MS / 1000 * rate)]
    e = env_db(scan)
    peak_db, trough, decayed, limit = e.max(), e.max(), False, len(e)
    for i in range(int(np.argmax(e)) + 1, len(e)):
        trough = min(trough, e[i])
        if peak_db - trough > 12:
            decayed = True
        if decayed and e[i] - trough > 5.0:
            limit = max(1, i - 2)  # stop before it
            break
    length = min(int(MAX_MS / 1000 * rate), max(int(MIN_MS / 1000 * rate), limit * WIN))

    lead = int(0.005 * rate)
    start = max(0, attack - lead)
    seg = x[start:attack + length].copy()
    seg -= seg.mean()

    fi = int(0.0015 * rate)                       # de-click without dulling the attack
    fo = max(int(0.010 * rate), int(len(seg) * 0.20))
    seg[:fi] *= np.linspace(0, 1, fi) ** 0.5
    seg[-fo:] *= np.linspace(1, 0, fo) ** 1.6
    seg *= PEAK_TARGET / np.abs(seg).max()
    return seg, None


def validate(seg):
    e = env_db(seg)
    peak_i, peak_db = int(np.argmax(e)), e.max()
    problems = []
    if peak_i * WIN / rate * 1000 > 14:
        problems.append("slow attack")
    trough, decayed = peak_db, False
    for i in range(peak_i + 1, len(e)):
        trough = min(trough, e[i])
        if peak_db - trough > 12:
            decayed = True
        if decayed and e[i] - trough > 6.0:
            problems.append("second transient")
            break
    if np.abs(seg[:8]).max() > 0.02 or np.abs(seg[-8:]).max() > 0.02:
        problems.append("edge click")
    tail_db = 20 * np.log10(np.sqrt(np.mean(seg[-int(0.005 * rate):] ** 2)) + 1e-12)
    if tail_db > peak_db - 30:
        problems.append("noisy tail")
    return problems, peak_i * WIN / rate * 1000, tail_db


kept = []
for t in CANDIDATES:
    seg, err = build(t)
    if seg is None:
        print(f"  t={t:7.3f}  REJECT: {err}")
        continue
    problems, attack_ms, tail_db = validate(seg)
    if problems:
        print(f"  t={t:7.3f}  REJECT: {', '.join(problems)}")
        continue
    kept.append((t, seg, attack_ms, tail_db))
    print(f"  t={t:7.3f}  keep    dur={len(seg)/rate*1000:6.1f}ms attack={attack_ms:4.1f}ms tail={tail_db:6.1f}dB")
    if len(kept) == 5:
        break

print()
for i, (t, seg, attack_ms, tail_db) in enumerate(kept, start=1):
    out = outdir / f"flap_{i}.wav"
    with wave.open(str(out), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes((seg * 32767).astype("<i2").tobytes())
    print(f"{out.name}  <- source t={t:.3f}s  {len(seg)/rate*1000:.1f}ms")

print(f"\nkept {len(kept)} validated one-shots")
