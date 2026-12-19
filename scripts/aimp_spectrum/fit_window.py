"""Fit the AIMP analyzer's dB window (floorDB, ceilingDB) to AIMP 5.40's bar-height spread, from the track's
own audio. usage: python3 -I fit_window.py <track.mp3>

The targets (median, p90, share at full height) are what `meter.py` reports on the AIMP recording of
that track; edit `target` and the err line for another track or skin. Bands: 30 log columns over
60 Hz..16 kHz, max over each column's bins, as `AIMPSkinAnalyzer` maps them.
"""
import subprocess, sys, itertools, numpy as np
sr = 44100; N = 2048
pcm = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", sys.argv[1], "-t", "60", "-f", "f32le", "-ac", "2", "-ar", str(sr), "-"],
                                   capture_output=True, check=True).stdout, np.float32).reshape(-1, 2)
win = np.hanning(N); freqs = np.fft.rfftfreq(N, 1 / sr)
S = np.array([np.abs(np.fft.rfft(pcm[s:s + N, 0] * win)) * 2 / N for s in range(0, len(pcm) - N, N // 2)])
edges = 60 * (16000 / 60) ** (np.arange(31) / 30)
mags = np.stack([S[:, (freqs >= edges[i]) & (freqs < edges[i + 1])].max(axis=1) if ((freqs >= edges[i]) & (freqs < edges[i + 1])).any()
                 else S[:, np.argmin(abs(freqs - (edges[i] + edges[i + 1]) / 2))] for i in range(30)], axis=1)
db = 20 * np.log10(np.maximum(mags, 1e-12))
target = dict(median=0.30, p90=0.81, top=0.047)
res = []
for floor, ceil in itertools.product(range(-84, -35, 3), range(-21, 1, 3)):
    lv = np.clip((db - floor) / (ceil - floor), 0, 1).ravel(); v = lv[lv > 0.01]
    m = dict(median=np.median(v), p90=np.percentile(v, 90), top=(v > 0.95).mean())
    err = abs(m["median"] - .30) + abs(m["p90"] - .81) + 3 * abs(m["top"] - .047)
    res.append((err, floor, ceil, m))
res.sort(key=lambda r: r[0])
for e, f, c, m in res[:6]: print(f"err {e:.3f} floor {f} ceiling {c}: median {m['median']:.2f} p90 {m['p90']:.2f} top {100*m['top']:.1f}%")
for f, c in [(-72, 0)]:
    lv = np.clip((db - f) / (c - f), 0, 1).ravel(); v = lv[lv > 0.01]
    print(f"current floor {f} ceiling {c}: median {np.median(v):.2f} p90 {np.percentile(v,90):.2f} top {100*(v>0.95).mean():.1f}%")
