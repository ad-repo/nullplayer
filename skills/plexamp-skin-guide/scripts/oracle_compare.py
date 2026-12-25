#!/usr/bin/env python3
"""Pairs oracle captures with NullPlayer's (plexamp-skin-guide reference/harness.md § The oracle).

    python3 -I oracle_compare.py <oracle dir> <nullplayer dir> <out dir>

For each <skin>@<size>.png in both, writes <out>/<skin>@<size>.png (oracle | NullPlayer | difference)
and prints one TSV row: skin, size, mean difference (0-255 per channel), share of pixels off by more
than 24, ranked worst first. Images are compared at the oracle's pixel size.
"""
import os, sys
import numpy as np
from PIL import Image

oracle, ours, out = sys.argv[1:4]
os.makedirs(out, exist_ok=True)
rows = []
for name in sorted(os.listdir(oracle)):
    if not name.endswith('.png') or not os.path.exists(os.path.join(ours, name)):
        continue
    a = Image.open(os.path.join(oracle, name)).convert('RGB')
    b = Image.open(os.path.join(ours, name)).convert('RGB').resize(a.size, Image.LANCZOS)
    x, y = np.asarray(a, dtype=np.int16), np.asarray(b, dtype=np.int16)
    d = np.abs(x - y).max(axis=2)
    rows.append((name[:-4].split('@')[0], name[:-4].split('@')[1], float(np.abs(x - y).mean()), float((d > 24).mean())))
    heat = Image.fromarray(np.clip(d * 3, 0, 255).astype(np.uint8)).convert('RGB')
    w, h = a.size
    sheet = Image.new('RGB', (w * 3 + 20, h), (60, 60, 60))
    for i, im in enumerate((a, b, heat)):
        sheet.paste(im, (i * (w + 10), 0))
    sheet.thumbnail((2400, 1200))
    sheet.save(os.path.join(out, name))
rows.sort(key=lambda r: -r[2])
print('skin\tsize\tmean\toff')
for r in rows:
    print(f'{r[0]}\t{r[1]}\t{r[2]:.1f}\t{r[3]:.3f}')
