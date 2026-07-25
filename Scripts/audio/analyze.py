"""Find the most isolated single-flap transients in the CC0 source recording.

A usable one-shot needs: a sharp onset, and quiet either side so the sample
doesn't carry a neighbouring flap's tail into the voice pool.
"""
import sys
import wave

import numpy as np

path = sys.argv[1]
with wave.open(path, "rb") as w:
    rate = w.getframerate()
    frames = w.getnframes()
    raw = w.readframes(frames)

x = np.frombuffer(raw, dtype="<i2").astype(np.float32) / 32768.0
x -= x.mean()  # strip DC offset
print(f"samples={len(x)} rate={rate} dur={len(x)/rate:.2f}s")

# Short-window RMS envelope (~2 ms hop).
hop = 64
win = 256
n = (len(x) - win) // hop
env = np.sqrt(np.array([np.mean(x[i * hop:i * hop + win] ** 2) for i in range(n)]) + 1e-12)
env_db = 20 * np.log10(env + 1e-12)
print(f"envelope frames={n} median={np.median(env_db):.1f}dB max={env_db.max():.1f}dB")

# Onsets: local maxima well above the running noise floor.
floor = np.percentile(env_db, 20)
thresh = floor + 18.0
print(f"noise floor(p20)={floor:.1f}dB onset threshold={thresh:.1f}dB")

peaks = []
i = 1
min_gap = int(0.040 * rate / hop)  # 40 ms minimum between onsets
while i < n - 1:
    if env_db[i] > thresh and env_db[i] >= env_db[i - 1] and env_db[i] > env_db[i + 1]:
        if not peaks or (i - peaks[-1]) >= min_gap:
            peaks.append(i)
            i += min_gap
            continue
    i += 1
print(f"onsets detected={len(peaks)}")

if len(peaks) < 2:
    sys.exit("not enough onsets")

# Isolation score: how quiet it is before the onset and after the decay,
# relative to the onset's own peak.
pre_ms, post_start_ms, post_ms = 60, 90, 90
pre = int(pre_ms / 1000 * rate / hop)
post_s = int(post_start_ms / 1000 * rate / hop)
post_e = int((post_start_ms + post_ms) / 1000 * rate / hop)

rows = []
for p in peaks:
    if p - pre < 0 or p + post_e >= n:
        continue
    peak_db = env_db[p]
    pre_db = env_db[p - pre:p - 2].max()
    post_db = env_db[p + post_s:p + post_e].max()
    # Want: high peak, low neighbours.
    score = min(peak_db - pre_db, peak_db - post_db)
    rows.append((score, p, peak_db, pre_db, post_db))

rows.sort(reverse=True)
print(f"\nscored={len(rows)}  top isolated candidates:")
print(f"{'t(s)':>9} {'score':>7} {'peak':>7} {'pre':>7} {'post':>7}")
for score, p, pk, pre_db, post_db in rows[:18]:
    t = p * hop / rate
    print(f"{t:9.3f} {score:7.1f} {pk:7.1f} {pre_db:7.1f} {post_db:7.1f}")

# Densest region: most onsets per second, for the dense-transition bed.
times = np.array([p * hop / rate for p in peaks])
best_c, best_t = 0, 0.0
for t0 in np.arange(0, times[-1] - 3.0, 0.25):
    c = int(((times >= t0) & (times < t0 + 3.0)).sum())
    if c > best_c:
        best_c, best_t = c, t0
print(f"\ndensest 3s window: t={best_t:.2f}s with {best_c} onsets ({best_c/3:.1f}/s)")
