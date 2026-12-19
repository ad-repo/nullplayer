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


def heights(f):
    # Teal: green and blue high, red low.
    r, g, b = (f[..., i].astype(int) for i in range(3))
    lit = (g > 120) & (b > 120) & (r < 90)
    n, h, w = lit.shape
    out = np.zeros((n, w))
    for k in range(n):
        col = lit[k]
        for x in range(w):
            ys = np.nonzero(col[:, x])[0]
            if len(ys) == 0:
                continue
            # The bar: lit runs climbing from the lowest lit row, gaps of up to 4 rows (segments);
            # a detached peak dash sits past a larger gap.
            top = ys[-1]
            for y in ys[::-1]:
                if top - y > 4:
                    break
                top = y
            out[k, x] = (ys[-1] - top + 1) / h
    return out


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
