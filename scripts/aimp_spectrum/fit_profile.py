"""Fit the dB window against AIMP 5.40's per-column mean heights (7themes: two 30-column displays,
the left one flipped, left and right channel). usage: python3 -I fit_profile.py <aimp rec.mkv> <track.mp3>

The frequency range was fitted the same way first (log 60..16000 Hz won, correlation 0.965, against
linear axes and other ranges); this version keeps it fixed and searches floor/ceiling.
"""
import subprocess, sys, itertools
import numpy as np
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meter import frames, heights
rec, track = sys.argv[1], sys.argv[2]
h = heights(frames(rec))                      # frames x pixel columns, fraction of height
lit = np.nonzero(h.max(axis=0) > 0.02)[0]; x0, x1 = lit[0], lit[-1] + 1
prof = h[:, x0:x1].mean(axis=0); w = len(prof); half = w // 2
cols = 30
def per_col(p): return np.array([p[int(i * len(p) / cols):int((i + 1) * len(p) / cols)].mean() for i in range(cols)])
left = per_col(prof[:half])[::-1]            # flipped: column 0 = lowest band, at the centre
right = per_col(prof[w - half:])
print("AIMP left  (low->high):", " ".join(f"{v:.2f}" for v in left))
print("AIMP right (low->high):", " ".join(f"{v:.2f}" for v in right))
sr = 44100
pcm = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", track, "-t", "60", "-f", "f32le", "-ac", "2", "-ar", str(sr), "-"],
                                   capture_output=True, check=True).stdout, np.float32).reshape(-1, 2)
N = 2048; win = np.hanning(N)
def specs(ch):
    out = []
    for s in range(0, len(pcm) - N, N // 2):
        out.append(np.abs(np.fft.rfft(pcm[s:s + N, ch] * win)) * 2 / N)
    return np.array(out)                     # frames x bins, 1.0 = 0 dBFS
SL, SR = specs(0), specs(1)
freqs = np.fft.rfftfreq(N, 1 / sr)
def model(S, lo, hi, floor, axis, ceil=0):
    edges = (lo * (hi / lo) ** (np.arange(cols + 1) / cols)) if axis == "log" else np.linspace(lo, hi, cols + 1)
    lv = []
    for i in range(cols):
        m = (freqs >= edges[i]) & (freqs < edges[i + 1])
        mag = S[:, m].max(axis=1) if m.any() else S[:, np.argmin(abs(freqs - (edges[i] + edges[i + 1]) / 2))]
        db = 20 * np.log10(np.maximum(mag, 1e-12))
        lv.append(np.clip((db - floor) / (ceil - floor), 0, 1).mean())
    return np.array(lv)
best = []
for floor, ceil in itertools.product([-48, -54, -60, -66, -72, -78], [0, -3, -6, -9, -12, -15]):
    mL, mR = model(SL, 60, 16000, floor, "log", ceil), model(SR, 60, 16000, floor, "log", ceil)
    err = np.sqrt(((mL - left) ** 2).mean() + ((mR - right) ** 2).mean())
    best.append((err, np.corrcoef(np.r_[mL, mR], np.r_[left, right])[0, 1], floor, ceil))
best.sort()
for b in best[:6]: print("rms %.3f corr %.3f  floor %d ceiling %d" % b)
