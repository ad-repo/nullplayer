#!/usr/bin/env python3
"""Where each cell of a 110 by 92 point reference skin (`l35-nodes`, `l35-fixes`) is drawn in a capture, in skin points from the
cell's corner: left, top, right, bottom.

    oracle_ink.py <skin.json> <capture at 960x640.png>"""
import json, sys
from PIL import Image
# cells wrap in 1200-pt wide window: 110 wide, gap 4, left 8, top 40, 92 tall; capture is 1.6 px/pt
skin, png = sys.argv[1:3]
im = Image.open(png).convert("RGB"); px = im.load(); k = 1.6
print(im.size)
cells = [c["as"] for c in json.load(open(skin))["root"]["children"]]
per = (1200 - 8 + 4) // 114
for i, name in enumerate(cells):
    x0, y0 = 8 + (i % per) * 114, 40 + (i // per) * 96
    l, t = round(x0 * k), round(y0 * k); xs, ys = [], []
    for y in range(int(17.5 * k), int(92 * k) - 2):
        for x in range(2, int(110 * k) - 2):
            p = px[l + x, t + y]
            if any(abs(a - 0xd8) > 24 for a in p): xs.append(x); ys.append(y)
    print(name, [round(v / k, 1) for v in (min(xs), min(ys), max(xs) + 1, max(ys) + 1)] if xs else None)
