# chipfab.py <out.mp4> <cubes.txt> <skins.txt> [audio] [audio_start_s] — "Advanced cPro and Visualization Cube
# Technology": cPro skins are tossed into a fab and melt into a silicon wafer on its chuck, a lithography beam prints the dies, a dicing saw cuts the streets, and every
# die pops up as a live, turning cube. cubes.txt holds one "clip.mov start_s" per die: an alpha clip of the real
# cPro-Cube or Viz Cube window (marketing/tools/sckrec.swift) and a second where the cube rests face-on, so the printed
# die is the face the cube shows when it pops. skins.txt is white-framed sweep shots, as in the hippo promo. Each stage
# lands on a downbeat of the track (BARS, measured after the cut); the cubes then turn on to the end, each clip playing
# forward and then back, so none runs out. Logo + url and finale caption as in the other promos.
# Media (lists, track, output) lives in ~/Documents/shots/promo-kit/chipfab, not in the repo.
import math, os, random, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from promo_common import HN, brand, ease, fade, paste, smooth

OUT, CUBES, SKINS = sys.argv[1], sys.argv[2], sys.argv[3]
AUDIO = sys.argv[4] if len(sys.argv) > 4 else None
ASTART = float(sys.argv[5]) if len(sys.argv) > 5 else 0
W, H, FPS, SECS = 1920, 1080, 50, 20
T0 = float(os.environ.get("START", 0))           # render from this second on (stills for checking a beat)
N = min(int(os.environ.get("FRAMES", FPS * SECS)), int((SECS - T0) * FPS))
rng = random.Random(36)

BARS = [0.0, 2.12, 4.27, 6.44, 8.59, 10.76, 12.89]   # the track's downbeats from the audio start
BEAT = 0.539
FEED, LITHO, DICE, POP, FINALE = BARS[0], BARS[1], BARS[2], BARS[3], BARS[5]
VERSION = "0.36.0"

WC, R = (W / 2, 655), 370                        # wafer centre and radius
P, DIE = 128, 114                                # die pitch and size; streets are P - DIE wide
WX0, WY0 = int(WC[0] - R), int(WC[1] - R)
DIES = [(i, j) for j in range(-2, 3) for i in range(-2, 3) if not (abs(i) == 2 and abs(j) == 2)]
STREETS = [-192, -64, 64, 192]                   # offsets of the cut lines from the centre, both axes
CUT = BEAT / 2                                   # one street per half beat
GRID_DX, GRID_DY, GRID_ZOOM = 470, 50, 1.15      # where the cubes slide at the finale, and how much they grow

# The clips are 1504x1130 windows with the resting cube's 756 px face centred at (752, 565). Each pipe crops the
# 1130 px square round it and scales so that face lands on the die.
CS = 170
FACE = round(CS * 756 / 1130)
CROP = "crop=1130:1130:187:0"

# --- logo: the shared card, its soft plate stacked three deep so the url reads on the dark room
card, BRAND_XY = brand(W, url_y=350)
brand = Image.new("RGBA", card.size)
for _ in range(3):
    brand.alpha_composite(card)

# --- background: a dark cleanroom, a dot grid and a cool glow behind the wafer
bg = Image.new("RGBA", (W, H))
bd = ImageDraw.Draw(bg)
for y in range(H):
    k = y / H
    bd.line([(0, y), (W, y)], fill=(int(10 + 8 * k), int(13 + 11 * k), int(22 + 16 * k), 255))
for x in range(24, W, 48):
    for y in range(24, H, 48):
        bd.ellipse((x - 1, y - 1, x + 1, y + 1), fill=(38, 50, 70, 255))
glow = Image.new("RGBA", (W, H))
ImageDraw.Draw(glow).ellipse((WC[0] - R - 160, WC[1] - R - 160, WC[0] + R + 160, WC[1] + R + 160), fill=(40, 100, 150, 70))
bg.alpha_composite(glow.filter(ImageFilter.GaussianBlur(120)))

# --- the wafer, drawn at 2x and brought down for a clean edge
def disc_mask(r, s=2):
    m = Image.new("L", (2 * r * s, 2 * r * s))
    md = ImageDraw.Draw(m)
    md.ellipse((0, 0, 2 * r * s - 1, 2 * r * s - 1), fill=255)
    md.ellipse((r * s - 14 * s, 2 * r * s - 12 * s, r * s + 14 * s, 2 * r * s + 16 * s), fill=0)   # the orientation notch
    return m.resize((2 * r, 2 * r), Image.LANCZOS)

MASK = disc_mask(R)

def silicon():
    """A polished wafer: a mirror lit from the top left, diffraction rainbows from its die pattern, a laser-scribed ID."""
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    dx, dy = (xx - R) / R, (yy - R) / R
    d = np.clip(np.hypot(dx, dy), 0, 1)
    h = (np.arctan2(dy, dx) / np.pi * 2 + d * 2.2) % 1             # seamless: two whole bands round the disc
    spec = np.exp(-((dx + dy + 0.15) / 0.22) ** 2) * (1 - d ** 4)   # a specular streak across the diagonal
    base = 64 + 46 * (1 - d) ** 1.2
    rgb = np.stack([base * f + 46 * (0.5 + 0.5 * np.cos(2 * np.pi * (h - o))) * (0.35 + 0.65 * d) + 110 * spec
                    for f, o in ((0.92, 0), (1.0, 1 / 3), (1.12, 2 / 3))], -1)
    im = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    dr = ImageDraw.Draw(im)
    dr.ellipse((2, 2, 2 * R - 3, 2 * R - 3), outline=(200, 215, 235, 160), width=3)
    im.putalpha(MASK)
    return im

SILICON = silicon()

def molten():
    im = Image.new("RGBA", (2 * R, 2 * R))
    d = ImageDraw.Draw(im)
    for k in range(R, 0, -2):
        u = k / R
        d.ellipse((R - k, R - k, R + k, R + k), fill=(255, int(250 - 150 * u), int(200 - 190 * u), 255))
    im.putalpha(MASK)
    return im

MOLTEN = molten()
HEAT = Image.new("RGBA", (2 * R + 240, 2 * R + 240))                 # the pool's glow
ImageDraw.Draw(HEAT).ellipse((120, 120, 2 * R + 120, 2 * R + 120), fill=(255, 120, 30, 170))
HEAT = HEAT.filter(ImageFilter.GaussianBlur(60))

# Every die is a chip: a seal ring and gold bond pads round its core. The 21 cube dies print their cube's face there;
# the partial dies round the edge, which no cube comes from, print circuitry, as an edge die on a real wafer does.
CORE = DIE - 14
PADS = Image.new("RGBA", (DIE, DIE))
pdd = ImageDraw.Draw(PADS)
pdd.rectangle((1, 1, DIE - 2, DIE - 2), outline=(170, 182, 205, 255), width=1)
for k in range(7):
    q = 16 + k * (DIE - 32) / 6
    for box in [(q - 2, 3, q + 1, 5), (q - 2, DIE - 6, q + 1, DIE - 4), (3, q - 2, 5, q + 1), (DIE - 6, q - 2, DIE - 4, q + 1)]:
        pdd.rectangle(box, fill=(196, 168, 104, 255))

def chip(core):
    im = Image.new("RGBA", (DIE, DIE), (34, 40, 54, 255))
    im.alpha_composite(core.resize((CORE, CORE), Image.LANCZOS), (7, 7))
    im.alpha_composite(PADS)
    return im

crng = random.Random(5)
circuit = Image.new("RGBA", (CORE, CORE), (52, 60, 78, 255))
cdr = ImageDraw.Draw(circuit)
for _ in range(70):
    x, y = crng.uniform(0, CORE), crng.uniform(0, CORE)
    g = crng.randint(80, 150)
    cdr.rectangle((x, y, x + crng.uniform(4, 26), y + crng.uniform(3, 16)), fill=(g, g + 8, g + 26, 255))
for _ in range(40):
    if crng.random() < 0.5:
        y = crng.uniform(0, CORE); cdr.line([(crng.uniform(0, CORE / 2), y), (crng.uniform(CORE / 2, CORE), y)], fill=(150, 170, 200, 255))
    else:
        x = crng.uniform(0, CORE); cdr.line([(x, crng.uniform(0, CORE / 2)), (x, crng.uniform(CORE / 2, CORE))], fill=(150, 170, 200, 255))
EDGE_DIE = fade(chip(circuit), 0.8)

PRINT_LAYER = Image.new("RGBA", (2 * R, 2 * R))                       # what the beam prints: edge dies and streets
pld = ImageDraw.Draw(PRINT_LAYER)
for j in range(-3, 4):
    for i in range(-3, 4):
        if (i, j) in DIES:
            continue
        nx = min(max(0, abs(i * P) - DIE / 2), abs(i * P) + DIE / 2)
        ny = min(max(0, abs(j * P) - DIE / 2), abs(j * P) + DIE / 2)
        if math.hypot(nx, ny) < R - 4:
            PRINT_LAYER.alpha_composite(EDGE_DIE, (int(R + i * P - DIE / 2), int(R + j * P - DIE / 2)))
for o in [-320] + STREETS + [320]:
    pld.line([(R + o, 0), (R + o, 2 * R)], fill=(120, 200, 240, 60), width=2)
    pld.line([(0, R + o), (2 * R, R + o)], fill=(120, 200, 240, 60), width=2)
PRINT_LAYER.putalpha(Image.composite(PRINT_LAYER.getchannel("A"), Image.new("L", MASK.size), MASK))

# The laser-scribed wafer ID, in its clear patch above the notch, drawn over whatever the beam printed there.
WAFER_ID = Image.new("RGBA", (190, 26))
wid = ImageDraw.Draw(WAFER_ID)
wid.rounded_rectangle((0, 0, 189, 25), 6, fill=(58, 66, 84, 255))
wid.text((95, 13), "NP-0360-CPRO-W01", font=ImageFont.truetype(HN, 15, index=0), fill=(225, 232, 245, 220), anchor="mm")

# The vacuum chuck the wafer sits on: machined rings, alignment crosshairs, the tool's label.
CR = R + 44
CHUCK = Image.new("RGBA", (2 * CR + 40, 2 * CR + 40))
chd = ImageDraw.Draw(CHUCK)
c0 = CR + 20
for k in range(CR, R - 10, -1):
    v = 30 + 22 * (CR - k) / (CR - R + 10)
    chd.ellipse((c0 - k, c0 - k, c0 + k, c0 + k), fill=(int(v), int(v + 6), int(v + 18), 255))
chd.ellipse((c0 - CR, c0 - CR, c0 + CR, c0 + CR), outline=(110, 124, 150, 255), width=2)
for k in (R + 14, R + 28):
    chd.ellipse((c0 - k, c0 - k, c0 + k, c0 + k), outline=(20, 24, 34, 255), width=2)
for a in (45, 135, 225, 315):
    x, y = c0 + (R + 21) * math.cos(math.radians(a)), c0 + (R + 21) * math.sin(math.radians(a))
    chd.ellipse((x - 7, y - 7, x + 7, y + 7), outline=(120, 210, 250, 230), width=2)
    chd.line([(x - 12, y), (x + 12, y)], fill=(120, 210, 250, 230), width=2)
    chd.line([(x, y - 12), (x, y + 12)], fill=(120, 210, 250, 230), width=2)
CHUCK_LABEL = Image.new("RGBA", (420, 30))
ImageDraw.Draw(CHUCK_LABEL).text((0, 15), "CUBE FAB 06  ·  300 mm  ·  6-FACE PROCESS", font=ImageFont.truetype(HN, 17, index=0), fill=(120, 160, 200, 255), anchor="lm")

def die_xy(i, j):
    return WC[0] + i * P, WC[1] + j * P

# --- the cubes: one ffmpeg pipe per die, its first frame the printed face
lines = [l.split() for l in open(CUBES) if l.strip()]
rng.shuffle(lines)

class Cube:
    def __init__(self, ij, path, start):
        self.ij, self.xy = ij, die_xy(*ij)
        ring = max(abs(ij[0]), abs(ij[1]))
        same = [d for d in DIES if max(abs(d[0]), abs(d[1])) == ring]
        same.sort(key=lambda d: math.atan2(d[1], d[0]))
        self.pop = POP + ring * BEAT + (BEAT / 4) * same.index(ij) / max(1, len(same))   # rings on the beat, rippling
        self.ff = subprocess.Popen(["ffmpeg", "-v", "error", "-ss", start, "-i", os.path.expanduser(path),
                                    "-filter_complex", f"[0:v]{CROP},scale={CS}:{CS}:flags=lanczos,split[f][b];[b]reverse[r];[f][r]concat=n=2:v=1[o]",
                                    "-map", "[o]", "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
                                   stdout=subprocess.PIPE)
        self.n, self.frame = 0, None
        self.read()
        m = (CS - FACE) // 2
        self.face = self.frame.crop((m, m, m + FACE, m + FACE)).resize((DIE, DIE), Image.LANCZOS)
        g = ImageOps.colorize(ImageOps.grayscale(self.face.convert("RGB")), (0, 24, 44), (150, 235, 255)).convert("RGBA")
        self.face, self.printed = chip(self.face), chip(g)

    def read(self):
        b = self.ff.stdout.read(CS * CS * 4)
        if len(b) == CS * CS * 4:                 # past the clip's end the last frame holds
            self.frame = Image.frombytes("RGBA", (CS, CS), b)
        self.n += 1

    def at(self, t):
        k = int((t - self.pop) * FPS) + 1
        while self.n <= k:
            self.read()
        return self.frame

cubes = [Cube(ij, l[0], l[1] if len(l) > 1 else "0") for ij, l in zip(DIES, lines * 2)]

# --- skins are tossed in from both sides and melt into the pool
paths = [l.strip() for l in open(SKINS) if l.strip()]
rng.shuffle(paths)
skins = []
for k, f in enumerate(paths[:24]):
    im = Image.open(os.path.expanduser(f)).convert("RGBA")
    for c in [(0, 0), (im.width - 1, 0), (0, im.height - 1), (im.width - 1, im.height - 1)]:
        if min(im.getpixel(c)) > 240:             # white-framed sweep shot
            ImageDraw.floodfill(im, c, (0, 0, 0, 0), thresh=14)
    im = im.crop(im.getchannel("A").getbbox())
    s = rng.uniform(260, 340) / max(im.size)
    im = im.resize((max(1, int(im.width * s)), max(1, int(im.height * s))), Image.LANCZOS)
    hot = Image.new("RGBA", im.size, (255, 140, 40, 255))
    hot.putalpha(im.getchannel("A"))
    birth = FEED + 0.02 + 1.28 * (k / 23) ** 0.8
    skins.append(dict(im=im, hot=hot, birth=birth, land=birth + 0.8, x0=-200 if k % 2 else W + 200, y0=rng.uniform(380, 760),
                      x1=WC[0] + rng.uniform(-0.55, 0.55) * R, y1=WC[1] + rng.uniform(-0.4, 0.4) * R, rot=rng.uniform(-25, 25)))

# --- the lithography beam: a cyan line across the wafer with its gantry at both ends
BW = 2 * R + 220
beam = Image.new("RGBA", (BW, 140))
bmd = ImageDraw.Draw(beam)
bmd.line([(80, 70), (BW - 80, 70)], fill=(90, 200, 255, 220), width=16)
beam = beam.filter(ImageFilter.GaussianBlur(14))
bmd = ImageDraw.Draw(beam)
bmd.line([(80, 70), (BW - 80, 70)], fill=(235, 252, 255, 255), width=4)
for x0 in (10, BW - 70):
    bmd.rounded_rectangle((x0, 52, x0 + 60, 88), 6, fill=(54, 62, 80, 255), outline=(110, 124, 150, 255), width=2)
    bmd.ellipse((x0 + 24, 64, x0 + 36, 76), fill=(120, 230, 255, 255))
BEAM_Y0, BEAM_Y1 = WC[1] - R - 30, WC[1] + R + 30

def beam_y(t):
    return BEAM_Y0 + (BEAM_Y1 - BEAM_Y0) * min(max((t - LITHO - 0.1) / 1.8, 0), 1)

def beam_pass(y):
    return LITHO + 0.1 + 1.8 * (y - BEAM_Y0) / (BEAM_Y1 - BEAM_Y0)

# --- the dicing saw: eight cuts, horizontals then verticals, zig-zagging
cuts = []
for k, o in enumerate(STREETS + STREETS):
    half = math.sqrt(R * R - o * o)
    a, b = -half - 70, half + 70
    if k % 2:
        a, b = b, a
    cuts.append(dict(t0=DICE + k * CUT, vert=k >= 4, o=o, a=a, b=b, half=half))

def cut_point(c, s):
    return (WC[0] + c["o"], WC[1] + s) if c["vert"] else (WC[0] + s, WC[1] + c["o"])

sparks = []
for c in cuts:
    d = 1 if c["b"] > c["a"] else -1
    for _ in range(45):
        b = c["t0"] + rng.uniform(0, CUT)
        s = c["a"] + (c["b"] - c["a"]) * (b - c["t0"]) / CUT
        if abs(s) > c["half"]:
            continue
        ang = math.radians(rng.uniform(-60, 60)) + (math.pi if d > 0 else 0)
        v = rng.uniform(300, 900)
        vx, vy = v * math.cos(ang), v * math.sin(ang) - rng.uniform(100, 400)
        if c["vert"]:
            vx, vy = vy * 0.6, vx
        sparks.append(dict(b=b, x=cut_point(c, s)[0], y=cut_point(c, s)[1], vx=vx, vy=vy, life=rng.uniform(0.25, 0.45)))

blade = Image.new("RGBA", (140, 140))
bld = ImageDraw.Draw(blade)
for k in range(36):
    a0, a1 = 2 * math.pi * k / 36, 2 * math.pi * (k + 0.6) / 36
    bld.polygon([(70 + 56 * math.cos(a0), 70 + 56 * math.sin(a0)), (70 + 68 * math.cos(a1), 70 + 68 * math.sin(a1)),
                 (70 + 56 * math.cos(a1), 70 + 56 * math.sin(a1))], fill=(200, 208, 222, 255))
bld.ellipse((14, 14, 126, 126), fill=(168, 176, 192, 235), outline=(225, 232, 244, 255), width=3)
bld.ellipse((46, 46, 94, 94), fill=(70, 78, 96, 255))
bld.ellipse((62, 62, 78, 78), fill=(190, 200, 215, 255))
for k in range(3):
    a = 2 * math.pi * k / 3
    bld.line([(70 + 26 * math.cos(a), 70 + 26 * math.sin(a)), (70 + 50 * math.cos(a), 70 + 50 * math.sin(a))], fill=(120, 128, 146, 255), width=5)

# --- under each live cube a soft cyan glow
cglow = Image.new("RGBA", (CS + 80, CS + 80))
ImageDraw.Draw(cglow).rounded_rectangle((60, 60, CS + 20, CS + 20), 16, fill=(70, 190, 255, 90))
cglow = cglow.filter(ImageFilter.GaussianBlur(22))

# --- finale caption, on the left while the cubes slide right: light text on the dark room, a soft shadow under it
cap = Image.new("RGBA", (1100, 530))
cd = ImageDraw.Draw(cap)
title = ImageFont.truetype(HN, 92, index=1)
for k, line in enumerate(("Advanced cPro and", "Visualization Cube", "Technology")):
    cd.text((550, 70 + 110 * k), line, font=title, fill=(255, 255, 255, 255), anchor="mm")
cd.text((550, 410), f"version {VERSION}", font=ImageFont.truetype(HN, 50, index=0), fill=(170, 200, 230, 255), anchor="mm")
cap = cap.crop(cap.getbbox())
caption = Image.new("RGBA", (cap.width + 120, cap.height + 120))
shadow = Image.new("RGBA", caption.size, (0, 0, 0, 0))
shadow.paste((0, 0, 0, 200), (60, 66), cap.getchannel("A"))
caption.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(14)))
caption.alpha_composite(cap, (60, 60))
CAP_XY = (510, 600)

ff = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{W}x{H}",
                       "-r", str(FPS), "-i", "-"]
                      + (["-ss", str(ASTART + T0), "-t", str(SECS - T0), "-i", AUDIO,
                          "-af", f"afade=out:st={SECS - T0 - 1.5}:d=1.5", "-c:a", "aac", "-b:a", "256k"] if AUDIO else [])
                      + ["-c:v", "libx264", "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
                         "-t", str(N / FPS), OUT], stdin=subprocess.PIPE)

for n in range(N):
    t = T0 + n / FPS
    fr = bg.copy()

    # the wafer: molten pool growing as skins land, cooling to silicon, then printed, cut and emptied
    wafer_a = 1 - smooth((t - 8.1) / 0.8)
    if wafer_a > 0:
        chuck_a = smooth(t / 0.4) * wafer_a
        paste(fr, fade(CHUCK, chuck_a), *WC)
        fr.alpha_composite(fade(CHUCK_LABEL, chuck_a), (int(WC[0] + R - 180), int(WC[1] + R + 22)))
        board = Image.new("RGBA", (2 * R, 2 * R))
        rm = int(R * ease((t - 0.55) / 1.5))
        cool = smooth((t - 1.85) / 0.5)
        if rm > 2 and cool < 1:
            heat = fade(HEAT.resize((max(1, int(HEAT.width * rm / R)),) * 2, Image.BILINEAR), (1 - cool) * min(1, rm / 60))
            paste(fr, heat, *WC)
            board.alpha_composite(MOLTEN.resize((2 * rm, 2 * rm), Image.BILINEAR), (R - rm, R - rm))
        if cool > 0:
            board.alpha_composite(fade(SILICON, cool))
        yb = beam_y(t) - WY0
        if yb > 0:
            board.alpha_composite(PRINT_LAYER.crop((0, 0, 2 * R, min(2 * R, int(yb)))))
        if cool > 0:
            board.alpha_composite(fade(WAFER_ID, cool), (R - 95, 2 * R - 52))
        bdr = ImageDraw.Draw(board)
        for c in cubes:
            lx, ly = int(c.xy[0] - WX0 - DIE / 2), int(c.xy[1] - WY0 - DIE / 2)
            if t >= c.pop:
                bdr.rounded_rectangle((lx, ly, lx + DIE, ly + DIE), 6, fill=(16, 18, 26, 255))   # the empty pocket
                continue
            tp = beam_pass(c.xy[1])
            a = min(max((t - tp + 0.06) / 0.12, 0), 1)
            if a <= 0:
                continue
            col = min(max((t - tp - 0.1) / 0.45, 0), 1)
            face = Image.blend(c.printed, c.face, col) if 0 < col < 1 else (c.face if col >= 1 else c.printed)
            board.alpha_composite(fade(face, a), (lx, ly))
        for c in cuts:
            if t < c["t0"]:
                continue
            s = c["a"] + (c["b"] - c["a"]) * min(1, (t - c["t0"]) / CUT)
            lo, hi = sorted((max(-c["half"], min(c["half"], c["a"])), max(-c["half"], min(c["half"], s))))
            p0, p1 = cut_point(c, lo), cut_point(c, hi)
            bdr.line([(p0[0] - WX0, p0[1] - WY0), (p1[0] - WX0, p1[1] - WY0)], fill=(10, 12, 18, 255), width=5)
        board.putalpha(Image.composite(board.getchannel("A"), Image.new("L", MASK.size), MASK))
        fr.alpha_composite(fade(board, wafer_a), (WX0, WY0))

    fd = ImageDraw.Draw(fr, "RGBA")
    for s in skins:                               # splashes where skins hit the pool
        dt = t - s["land"]
        if 0 <= dt < 0.4:
            r = 10 + 70 * ease(dt / 0.4)
            fd.ellipse((s["x1"] - r, s["y1"] - r * 0.6, s["x1"] + r, s["y1"] + r * 0.6), outline=(255, 230, 160, int(230 * (1 - dt / 0.4))), width=3)
    for s in skins:
        if not s["birth"] <= t < s["land"]:
            continue
        u = (t - s["birth"]) / (s["land"] - s["birth"])
        x = s["x0"] + (s["x1"] - s["x0"]) * u
        y = s["y0"] + (s["y1"] - s["y0"]) * u - 240 * math.sin(math.pi * u)   # tossed in from the side, on an arc
        h = min(max((u - 0.86) / 0.14, 0), 1)       # readable all the way down; heats only as it touches the pool
        im = Image.blend(s["im"], s["hot"], h * 0.8) if h > 0 else s["im"]
        sc = 1 - 0.45 * u
        im = im.resize((max(1, int(im.width * sc)), max(1, int(im.height * sc))), Image.BILINEAR).rotate(s["rot"] * (1 - u), Image.BICUBIC, expand=True)
        paste(fr, fade(im, 1 - smooth((u - 0.88) / 0.12)), x, y)

    if LITHO <= t < LITHO + 2.1:                  # the beam
        paste(fr, fade(beam, smooth((t - LITHO) / 0.1) * (1 - smooth((t - LITHO - 1.95) / 0.12))), WC[0], beam_y(t))

    for c in cuts:                                # the saw and its sparks
        if c["t0"] <= t < c["t0"] + CUT:
            s = c["a"] + (c["b"] - c["a"]) * (t - c["t0"]) / CUT
            bx, by = cut_point(c, s)
            spin = blade.rotate(-(t * 1440) % 360 * (1 if c["b"] > c["a"] else -1), Image.BICUBIC)
            paste(fr, spin, bx, by)
    for sp in sparks:
        dt = t - sp["b"]
        if not 0 <= dt < sp["life"]:
            continue
        x, y = sp["x"] + sp["vx"] * dt, sp["y"] + sp["vy"] * dt + 450 * dt * dt
        x2, y2 = sp["x"] + sp["vx"] * (dt - 0.02), sp["y"] + sp["vy"] * (dt - 0.02) + 450 * (dt - 0.02) ** 2
        k = dt / sp["life"]
        fd.line([(x2, y2), (x, y)], fill=(255, int(240 - 100 * k), int(200 - 160 * k), int(255 * (1 - k))), width=2)

    fk = ease((t - FINALE) / 0.9)                 # the dies, popped: live cubes, lowest row drawn last
    dx, zoom = GRID_DX * fk, 1 + (GRID_ZOOM - 1) * fk
    for c in sorted(cubes, key=lambda c: c.xy[1]):
        u = t - c.pop
        if u < 0:
            continue
        lift = 1 + 0.2 * math.sin(math.pi * min(u / 0.35, 1)) * (1 - min(u / 0.35, 1) * 0.3)
        x = WC[0] + dx + (c.xy[0] - WC[0]) * zoom
        y = WC[1] + GRID_DY * fk + (c.xy[1] - WC[1]) * zoom - 10 * math.sin(math.pi * min(u / 0.35, 1))
        lift *= zoom
        paste(fr, fade(cglow, min(1, u / 0.3)), x, y + 8)
        im = c.at(t)
        if abs(lift - 1) > 0.005:
            im = im.resize((int(CS * lift), int(CS * lift)), Image.BICUBIC)
        paste(fr, im, x, y)
        if u < 0.3:                               # the pop's flash
            k = u / 0.3
            r = DIE / 2 * (1 + 0.6 * k)
            fd = ImageDraw.Draw(fr, "RGBA")
            fd.rounded_rectangle((x - r, y - r, x + r, y + r), 8, outline=(180, 240, 255, int(220 * (1 - k))), width=3)

    fr.alpha_composite(brand, BRAND_XY)           # on screen from the first frame

    if t > FINALE + 0.2:
        k = ease((t - FINALE - 0.2) / 0.9)
        c = caption.resize((int(caption.width * (0.9 + 0.1 * k)), int(caption.height * (0.9 + 0.1 * k))), Image.LANCZOS)
        paste(fr, fade(c, k), *CAP_XY)

    ff.stdin.write(fr.tobytes())
    if n % 100 == 0:
        print(f"{t:.1f}s", file=sys.stderr)
ff.stdin.close()
for c in cubes:
    c.ff.kill()
if ff.wait():
    sys.exit("ffmpeg failed")
