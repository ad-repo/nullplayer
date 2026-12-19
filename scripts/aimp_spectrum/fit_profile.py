"""Fit the dB window against AIMP 5.40's per-column mean heights (7themes: two 30-column displays,
the left one flipped, left and right channel). usage: python3 -I fit_profile.py <aimp rec.mkv> <track.mp3>

The recording is cropped to the two displays, so each half of its width is one display: a silent
channel is kept as zero-valued columns. The model maps the track's audio as AIMPSkinAnalyzer does
(meter.band_db, column_levels), so the candidate scores describe the shipped mapping.

The frequency range was fitted the same way first (log 60..16000 Hz won, correlation 0.965, against
linear axes and other ranges); this version keeps it fixed and searches floor/ceiling.
"""
import subprocess, sys, itertools
import numpy as np
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meter import frames, heights, band_db, column_levels
rec, track = sys.argv[1], sys.argv[2]
h = heights(frames(rec))                      # frames x pixel columns, fraction of height
prof = h.mean(axis=0); w = len(prof); half = w // 2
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
        out.append(np.abs(np.fft.rfft(pcm[s:s + N, ch] * win)) * 4 / N)
    return np.array(out)                     # frames x bins, 1.0 = 0 dBFS (a Hann window's gain of 0.5 undone)
DBL, DBR = band_db(specs(0), sr, N), band_db(specs(1), sr, N)
best = []
for floor, ceil in itertools.product([-48, -54, -60, -66, -72, -78], [0, -3, -6, -9, -12, -15]):
    mL = column_levels(DBL, floor, ceil).mean(axis=0)
    mR = column_levels(DBR, floor, ceil).mean(axis=0)
    err = np.sqrt(((mL - left) ** 2).mean() + ((mR - right) ** 2).mean())
    best.append((err, np.corrcoef(np.r_[mL, mR], np.r_[left, right])[0, 1], floor, ceil))
best.sort()
for b in best[:6]: print("rms %.3f corr %.3f  floor %d ceiling %d" % b)
