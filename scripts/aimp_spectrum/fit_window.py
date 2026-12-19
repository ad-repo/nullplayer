"""Fit the AIMP analyzer's dB window (floorDB, ceilingDB) to AIMP 5.40's bar-height spread, from the track's
own audio. usage: python3 -I fit_window.py <track.mp3>

The targets (median, p90, share at full height) are what `meter.py` reports on the AIMP recording of
that track; edit `target` and the err line for another track or skin. The bands are AIMPSkinAnalyzer's
(128 log bands over 60 Hz..16 kHz, meter.band_db) grouped into 30 display columns (meter.column_levels),
pooled over both channels, as the two displays of the recording are.
"""
import subprocess, sys, os, itertools, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meter import band_db, column_levels
sr = 44_100; N = 2048
pcm = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", sys.argv[1], "-t", "60", "-f", "f32le", "-ac", "2", "-ar", str(sr), "-"],
                                   capture_output=True, check=True).stdout, np.float32).reshape(-1, 2)
win = np.hanning(N)
def specs(ch):
    return np.array([np.abs(np.fft.rfft(pcm[s:s + N, ch] * win)) * 4 / N for s in range(0, len(pcm) - N, N // 2)])
db = np.vstack([band_db(specs(0), sr, N), band_db(specs(1), sr, N)])
target = dict(median=0.30, p90=0.81, top=0.047)
def stats(lv):
    v = lv[lv > 0.01]
    return dict(median=np.median(v), p90=np.percentile(v, 90), top=(v > 0.95).mean())
res = []
for floor, ceil in itertools.product(range(-84, -35, 3), range(-21, 1, 3)):
    m = stats(column_levels(db, floor, ceil).ravel())
    err = abs(m["median"] - target["median"]) + abs(m["p90"] - target["p90"]) + 3 * abs(m["top"] - target["top"])
    res.append((err, floor, ceil, m))
res.sort(key=lambda r: r[0])
for e, f, c, m in res[:6]: print(f"err {e:.3f} floor {f} ceiling {c}: median {m['median']:.2f} p90 {m['p90']:.2f} top {100*m['top']:.1f}%")
m = stats(column_levels(db, -60, -12).ravel())
print(f"current floor -60 ceiling -12: median {m['median']:.2f} p90 {m['p90']:.2f} top {100*m['top']:.1f}%")
