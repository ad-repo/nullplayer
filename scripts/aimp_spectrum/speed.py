"""Fall speed over fixed 1/6 s windows (rate-independent). usage: python3 -I speed.py <rec>..."""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meter import frames, heights

for rec in sys.argv[1:]:
    h = heights(frames(rec))
    lit = h.max(axis=0) > 0.02
    h = h[:, lit]
    # Change over 1/6 s (10 frames at 60 fps).
    d = (h[10:] - h[:-10]) / (10 / 60)
    falls = -d[d < -0.05]
    rises = d[d > 0.05]
    name = rec.split("/")[-1]
    print(f"{name}: fall p50 {np.median(falls):.2f}/s p90 {np.percentile(falls, 90):.2f}/s"
          f" | rise p50 {np.median(rises):.2f}/s p90 {np.percentile(rises, 90):.2f}/s")
