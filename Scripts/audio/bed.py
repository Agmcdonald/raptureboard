"""Cut the dense-flapping bed used when a transition changes many tiles at once."""
import sys
import wave
from pathlib import Path

import numpy as np

src, out = sys.argv[1], Path(sys.argv[2])
START, DUR = 11.25, 2.60  # densest window found by analyze.py (~23 onsets/s)

with wave.open(src, "rb") as w:
    rate = w.getframerate()
    x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float64) / 32768.0
x -= x.mean()

seg = x[int(START * rate):int((START + DUR) * rate)].copy()
seg -= seg.mean()

fade = int(0.035 * rate)
seg[:fade] *= np.linspace(0, 1, fade)
seg[-fade:] *= np.linspace(1, 0, fade)
seg *= 10 ** (-6.0 / 20) / np.abs(seg).max()  # -6 dBFS: sits under the one-shots

with wave.open(str(out), "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(rate)
    w.writeframes((seg * 32767).astype("<i2").tobytes())

rms = 20 * np.log10(np.sqrt(np.mean(seg ** 2)) + 1e-12)
print(f"{out.name}: {len(seg)/rate:.2f}s peak=-6.0dB rms={rms:.1f}dB")
