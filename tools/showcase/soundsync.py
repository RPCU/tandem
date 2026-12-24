"""soundsync.py A.mkv B.mkv: where B's clip stands against A's, from their
sound (the two games hear the same shots, blasts and voices): the onsets of
each, cross-correlated. Prints the best lags: A's time = B's time + LAG, so
a split's IN_B is IN_A - LAG (boss-78: +4.8 s, checked by eye). A score
under 0.05 is no match (a clip without sound, or nothing heard by both).
Run by trailer.sh soundsync (ffmpeg and numpy from nixpkgs)."""
import os
import subprocess
import sys

import numpy as np

FF = os.environ["FFMPEG"]
def env(p):
    raw = subprocess.run([FF, "-v", "error", "-i", p, "-ac", "1", "-ar", "8000", "-f", "s16le", "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.int16).astype(np.float32)
    hop = 80  # 10 ms
    n = len(x) // hop
    e = np.sqrt((x[:n * hop].reshape(n, hop) ** 2).mean(1) + 1)
    e = np.log(e)
    d = np.maximum(np.diff(e, prepend=e[0]), 0)
    return (d - d.mean()) / (d.std() + 1e-6)
a, b = env(sys.argv[1]), env(sys.argv[2])
n = len(a) + len(b)
F = np.fft.rfft(a, 2 * n) * np.conj(np.fft.rfft(b, 2 * n))
c = np.fft.irfft(F)
lags = np.concatenate([np.arange(0, n), np.arange(-n, 0)])
c = np.concatenate([c[:n], c[-n:]])
order = np.argsort(c)[::-1][:5]
for i in order:
    print(f"lag {lags[i] / 100:+.2f} s (A time = B time {lags[i] / 100:+.2f}), score {c[i] / min(len(a), len(b)):.3f}")
