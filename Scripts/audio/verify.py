"""Verify extracted one-shots: single clean transient, sharp attack, clean decay."""
import sys
import wave
from pathlib import Path

import numpy as np

outdir = Path(sys.argv[1])
ok = True

for path in sorted(outdir.glob("flap_*.wav")):
    with wave.open(str(path), "rb") as w:
        rate = w.getframerate()
        x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float64) / 32768.0

    win = 128
    n = len(x) // win
    env = np.sqrt(np.array([np.mean(x[i * win:(i + 1) * win] ** 2) for i in range(n)]) + 1e-12)
    edb = 20 * np.log10(env + 1e-12)
    peak_i = int(np.argmax(edb))
    peak_db = edb[peak_i]

    # Attack time: envelope peak should arrive early.
    attack_ms = peak_i * win / rate * 1000

    # Secondary transient: any later rise of >6 dB after decaying 12 dB.
    secondary = None
    decayed = False
    trough = peak_db
    for i in range(peak_i + 1, n):
        trough = min(trough, edb[i])
        if peak_db - trough > 12:
            decayed = True
        if decayed and edb[i] - trough > 6.0:
            secondary = i * win / rate * 1000
            break

    # Edge check: must start and end near zero (no click).
    head = np.abs(x[:8]).max()
    tail = np.abs(x[-8:]).max()

    dur_ms = len(x) / rate * 1000
    end_db = 20 * np.log10(np.sqrt(np.mean(x[-int(0.005 * rate):] ** 2)) + 1e-12)

    status = []
    if attack_ms > 12:
        status.append(f"SLOW-ATTACK({attack_ms:.1f}ms)")
    if secondary is not None:
        status.append(f"SECOND-TRANSIENT@{secondary:.0f}ms")
    if head > 0.02 or tail > 0.02:
        status.append(f"EDGE-CLICK(h={head:.3f},t={tail:.3f})")
    if end_db > peak_db - 30:
        status.append(f"NOISY-TAIL({end_db:.0f}dB)")
    verdict = "OK" if not status else " ".join(status)
    if status:
        ok = False

    print(f"{path.name}: dur={dur_ms:6.1f}ms attack={attack_ms:5.1f}ms "
          f"peak={peak_db:6.1f}dB tail={end_db:6.1f}dB  {verdict}")

print("\nALL CLEAN" if ok else "\nISSUES FOUND")
