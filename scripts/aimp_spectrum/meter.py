"""Spectrum metrics from a 60 fps cropped recording of a teal-bar AIMP spectrum (7themes).

usage: python3 -I meter.py <rec.mkv> [<rec2.mkv> ...]
Per recording: distinct frames/s, bar height (fraction of the crop) median / p90, share of
bar-frames within 5% of the top, and the per-column mean-height profile; with two or more
recordings, the profiles' correlation with the first, after resampling to 32 columns.
"""
import json, subprocess, sys
import numpy as np


def frames(path):
    info = json.loads(subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                                      "stream=width,height", "-of", "json", path],
                                     capture_output=True, text=True, check=True).stdout)["streams"][0]
    w, h = info["width"], info["height"]
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, h, w, 3)


SEGMENT_GAP = 4  # rows between a bar's segments; a larger gap means a detached peak


def heights(f):
    # Teal: green and blue high, red low.
    r, g, b = (f[..., i].astype(int) for i in range(3))
    lit = (g > 120) & (b > 120) & (r < 90)
    n, h, w = lit.shape
    # The baseline: the lowest lit row of any frame. A bar stands on it; a peak floats above a bar
    # that has fallen to zero, so a column whose lowest lit row is clear of the baseline has no bar.
    rows = np.nonzero(lit.any(axis=(0, 2)))[0]
    baseline = rows[-1] if len(rows) else 0
    out = np.zeros((n, w))
    for k in range(n):
        col = lit[k]
        for x in range(w):
            ys = np.nonzero(col[:, x])[0]
            if len(ys) == 0 or ys[-1] < baseline - SEGMENT_GAP:
                continue
            # The bar: lit runs climbing from the baseline, gaps of up to SEGMENT_GAP rows.
            top = ys[-1]
            for y in ys[::-1]:
                if top - y > SEGMENT_GAP:
                    break
                top = y
            out[k, x] = (ys[-1] - top + 1) / h
    return out


# AIMPSkinAnalyzer's bands and the display's columns, as the shipped code maps a spectrum (N-point linear
# magnitudes, 1.0 = 0 dBFS): 128 log bands over 60..16000 Hz, then each display column is the loudest of
# its share of the bands (AIMPSkinPainter.band).
BANDS, LOW_HZ, HIGH_HZ = 128, 60.0, 16_000.0


def band_db(S, sample_rate, n):
    """dB per band (frames x 128) from linear magnitudes S (frames x bins of an n-point FFT)."""
    bin_hz = sample_rate / n
    last = S.shape[1] - 1
    def edge(e):
        return LOW_HZ * (HIGH_HZ / LOW_HZ) ** (e / BANDS)
    out = np.empty((S.shape[0], BANDS))
    for b in range(BANDS):
        first = max(1, int(np.ceil(edge(b) / bin_hz)))
        top = min(last, int(np.floor(edge(b + 1) / bin_hz)))
        if first <= top:
            peak = S[:, first:top + 1].max(axis=1)
        else:
            # Narrower than a bin: the spectrum interpolated at the band's centre.
            pos = min(max(edge(b + 0.5) / bin_hz, 1), last)
            low = int(pos); high = min(low + 1, last); frac = pos - low
            peak = S[:, low] + (S[:, high] - S[:, low]) * frac
        out[:, b] = 20 * np.log10(np.maximum(peak, 1e-12))
    return out


def column_levels(db, floor, ceil, columns=30):
    """Display columns (frames x columns), each band mapped across floor..ceil and clipped to 0..1."""
    levels = np.clip((db - floor) / (ceil - floor), 0, 1)
    n = levels.shape[1]
    spans = [(i * n // columns, max(i * n // columns + 1, (i + 1) * n // columns)) for i in range(columns)]
    return np.stack([levels[:, lo:hi].max(axis=1) for lo, hi in spans], axis=1)


def report(path):
    f = frames(path)
    diff = np.abs(f[1:].astype(int) - f[:-1].astype(int)).sum(axis=(1, 2, 3))
    distinct = (diff > 0).sum() / (len(f) / 60.0)
    hgt = heights(f)
    lit_cols = hgt.max(axis=0) > 0.02
    vals = hgt[:, lit_cols].ravel()
    vals = vals[vals > 0.01]
    prof = hgt[:, lit_cols].mean(axis=0)
    prof32 = np.interp(np.linspace(0, len(prof) - 1, 32), np.arange(len(prof)), prof)
    print(f"{path.split('/')[-1]}: frames {len(f)}, distinct/s {distinct:.1f}, height median {np.median(vals):.2f}"
          f" p90 {np.percentile(vals, 90):.2f}, at top {100 * (vals > 0.95).mean():.1f}%")
    print("  profile32 " + " ".join(f"{v:.2f}" for v in prof32))
    return prof32


if __name__ == "__main__":
  profiles = [report(p) for p in sys.argv[1:]]
  for p, prof in zip(sys.argv[2:], profiles[1:]):
    print(f"corr({sys.argv[1].split('/')[-1]}, {p.split('/')[-1]}) = {np.corrcoef(profiles[0], prof)[0, 1]:.2f}")
