# cube.py <out.mp4> <clips.txt> [audio] [audio_start_s] — a pickaxe strikes a rock three times, it bursts and three
# spinning cubes rise out of it, every face a live recording of the player on a different ClassicPro skin (clips.txt:
# 18 videos, six per cube); logo + url and finale caption as in the cake, piñata and hippo promos.
# Media (clips, list, audio, output) lives in ~/Documents/shots/promo-kit/cube, not in the repo.
import math, os, random, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from promo_common import HN, brand, ease, fade, paste, plate, smooth

OUT, LIST = sys.argv[1], sys.argv[2]
AUDIO = sys.argv[3] if len(sys.argv) > 3 else None
ASTART = float(sys.argv[4]) if len(sys.argv) > 4 else 0
W, H, FPS, SECS = 1920, 1080, 50, 10
N = int(os.environ.get("FRAMES", FPS * SECS))
VERSION = "0.35.4"
rng = random.Random(35)

HITS, FINALE = (0.9, 1.4, 1.9), 6.8             # seconds; the last hit bursts the rock
BREAK = HITS[-1]
RX, RY = W // 2, 850                           # rock centre
FACE = 400                                     # px, each clip decoded square at this size

# --- background + logo (same look as cake.py)
bg = Image.new("RGBA", (W, H))
d = ImageDraw.Draw(bg)
for y in range(H):
    c = int(212 - 30 * y / H)
    d.line([(0, y), (W, y)], fill=(c - 8, c - 2, c + 10, 255))
brand, BRAND_XY = brand(W)

# --- the rock: a low-poly dome (rim, inner ring, top), each facet shaded by its 3D normal against a top-left light
def ring(n, rx, ry, dy, z, j):
    return [(RX + rx * rng.uniform(1 - j, 1 + j) * math.cos(2 * math.pi * (i + 0.5 * (z > 0)) / n),
             RY + dy + ry * rng.uniform(1 - j, 1 + j) * math.sin(2 * math.pi * (i + 0.5 * (z > 0)) / n), z) for i in range(n)]
rim, mid = ring(12, 290, 120, 40, 0, 0.08), ring(12, 200, 80, -40, 0.6, 0.1)
top = [(RX - 20, RY - 110, 1.0)]
tris = []
for i in range(12):
    tris += [(rim[i], rim[(i + 1) % 12], mid[i]), (rim[(i + 1) % 12], mid[(i + 1) % 12], mid[i]), (mid[i], mid[(i + 1) % 12], top[0])]
LV = np.array([-0.5, -0.6, 0.62]); LV /= np.linalg.norm(LV)
wedges = []
for tri in tris:
    p = [np.array([x, y, -z * 260]) for x, y, z in tri]       # z up out of the screen, so the dome bulges toward the light
    nrm = np.cross(p[1] - p[0], p[2] - p[0])
    nrm = nrm / np.linalg.norm(nrm) * (1 if nrm[2] < 0 else -1)
    g = int(52 + 120 * max(0.0, -(nrm @ LV) * 0.5 + 0.5) ** 1.8)
    pts = [(x, y) for x, y, _ in tri]
    wedges.append(dict(pts=pts, c=(g + 6, g, g - 6, 255), cx=sum(x for x, _ in pts) / 3, cy=sum(y for _, y in pts) / 3))
wedges.sort(key=lambda w: w["cy"])             # back facets first
for w in wedges:                               # each wedge flies off as a shard when the rock bursts
    a = math.atan2(w["cy"] - RY + 60, w["cx"] - RX)
    v = rng.uniform(700, 1300)
    w.update(vx=v * math.cos(a), vy=v * math.sin(a) - 500, vr=rng.uniform(-7, 7))
ROCK_EDGE = (44, 40, 38, 255)
shadow = Image.new("RGBA", (800, 200))
ImageDraw.Draw(shadow).ellipse((100, 60, 700, 140), fill=(40, 40, 60, 110))
shadow = shadow.filter(ImageFilter.GaussianBlur(22))

CONTACT = (RX - 150, RY - 95)                  # where the pick's point meets the rock
def crack(x, y, a, n):
    pts = [(x, y)]
    for _ in range(n):
        a += rng.uniform(-0.6, 0.6)
        x, y = x + 34 * math.cos(a), y + 34 * math.sin(a)
        pts.append((x, y))
    return pts
CRACKS = [[crack(*CONTACT, math.radians(40), 4)],
          [crack(*CONTACT, math.radians(70), 6), crack(*CONTACT, math.radians(10), 5)],
          [crack(*CONTACT, math.radians(30), 9), crack(CONTACT[0] + 90, CONTACT[1] + 70, math.radians(110), 5)]]

def shake(t):
    s = 0
    for h in HITS[:-1]:
        if t > h:
            s += 9 * math.exp(-(t - h) * 14) * math.sin((t - h) * 70)
    return s

# --- pickaxe: canvas centred on its pivot, handle along +x, the head's point hanging off the +y side
S = 2
PIVOT = (RX - 760, H + 160)
REACH = math.dist(PIVOT, CONTACT)
P = 150                                        # the point's offset from the handle's axis
LH = math.sqrt(REACH ** 2 - P ** 2) + 55       # handle length, pivot to head (the point sits 55 px back, see bend)
A_HIT = math.degrees(math.atan2(CONTACT[1] - PIVOT[1], CONTACT[0] - PIVOT[0]) - math.atan2(P, LH - 55))
PC = int(LH + 140)
pick = Image.new("RGBA", (2 * PC * S, 2 * PC * S))
pd = ImageDraw.Draw(pick)
def Q(x, y):
    return ((PC + x) * S, (PC + y) * S)
pd.rounded_rectangle((*Q(LH - 520, -16), *Q(LH + 26, 16)), 16 * S, fill=(150, 100, 55, 255))           # handle
pd.line((*Q(LH - 515, -7), *Q(LH + 10, -7)), fill=(185, 135, 80, 255), width=6 * S)
pd.rounded_rectangle((*Q(LH - 520, -19), *Q(LH - 400, 19)), 12 * S, fill=(60, 40, 30, 255))             # grip
def bend(y):                                   # the head curves back toward the handle at both ends
    return -55 * (y / P) ** 2
head = [Q(LH + bend(y) - 24 * (1 - abs(y) / P) ** 0.7, y) for y in range(-P, P + 1, 6)]               # inner edge
head += [Q(LH + bend(y) + 24 * (1 - abs(y) / P) ** 0.7, y) for y in range(P, -P - 1, -6)]             # outer edge, both ends to a point
pd.polygon(head, fill=(110, 116, 128, 255), outline=(60, 64, 74, 255), width=3 * S)
pd.line([Q(LH + bend(y) + 8 * (1 - abs(y) / P), y) for y in range(-P + 20, P - 19, 6)], fill=(175, 180, 192, 255), width=5 * S)
pd.rounded_rectangle((*Q(LH - 30, -36), *Q(LH + 30, 36)), 8 * S, fill=(80, 84, 96, 255))                # eye
pick = pick.resize((2 * PC, 2 * PC), Image.LANCZOS)
KEYS = [(0.2, 95), (0.6, 40), (HITS[0], 0), (1.05, 34), (1.25, 48), (HITS[1], 0), (1.55, 36), (1.75, 62), (HITS[2], 0),
        (2.15, 22), (2.7, 100)]                # (time, degrees raised away from the rock); a segment ending in a hit accelerates into it

def pick_angle(t):
    for (t0, a0), (t1, a1) in zip(KEYS, KEYS[1:]):
        if t0 <= t < t1:
            x = (t - t0) / (t1 - t0)
            return a0 + (a1 - a0) * (x * x if a1 == 0 else smooth(x))
    return 100

# --- the clips, decoded square and looped, one pipe each
clips = [l.strip() for l in open(LIST) if l.strip()]
assert len(clips) == 18, "clips.txt needs 18 videos, six faces for each of three cubes"
pipes = [subprocess.Popen(["ffmpeg", "-v", "error", "-stream_loop", "-1", "-i", os.path.expanduser(f), "-vf",
                           f"fps={FPS},crop='min(iw,ih)':'min(iw,ih)',scale={FACE}:{FACE}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                          stdout=subprocess.PIPE) for f in clips]

def frame(i):
    return Image.frombytes("RGB", (FACE, FACE), pipes[i].stdout.read(FACE * FACE * 3)).convert("RGBA")

# --- cubes: each face = (normal, right, down) so its image reads the right way round from outside
FACES = [((0, 0, -1), (1, 0, 0), (0, 1, 0)), ((1, 0, 0), (0, 0, 1), (0, 1, 0)), ((0, 0, 1), (-1, 0, 0), (0, 1, 0)),
         ((-1, 0, 0), (0, 0, -1), (0, 1, 0)), ((0, -1, 0), (1, 0, 0), (0, 0, -1)), ((0, 1, 0), (1, 0, 0), (0, 0, 1))]
FACES = [tuple(np.array(v, float) for v in f) for f in FACES]
L = np.array([-0.45, -0.7, -0.55]); L /= np.linalg.norm(L)
CAM, SIDE = 1700, 340
cubes = [dict(x=W / 2 + dx, born=BREAK + 0.06 + 0.16 * k, ph=rng.uniform(0, 6.3), w=rng.choice((-1, 1)) * rng.uniform(0.9, 1.2))
         for k, dx in enumerate((0, -580, 580))]

def rot(ax, ay, az):
    cx, sx, cy, sy, cz, sz = math.cos(ax), math.sin(ax), math.cos(ay), math.sin(ay), math.cos(az), math.sin(az)
    return (np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
            @ np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]))

def coeffs(dst, src):
    """PIL PERSPECTIVE coefficients mapping output points `dst` back to input points `src`."""
    A, b = [], []
    for (x, y), (u, v) in zip(dst, src):
        A += [[x, y, 1, 0, 0, 0, -u * x, -u * y], [0, 0, 0, x, y, 1, -v * x, -v * y]]
        b += [u, v]
    return np.linalg.solve(np.array(A, float), np.array(b, float))

def draw_cube(fr, cx, cy, size, R, faces):
    h = size / 2
    src = [(0, 0), (FACE, 0), (FACE, FACE), (0, FACE)]
    for (n, r, dn), im in zip(FACES, faces):
        n2 = R @ n
        centre = R @ (n * h) + np.array([0, 0, CAM])
        if n2 @ centre >= 0:                   # facing away from the camera
            continue
        pts = []
        for sr, sd in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            p = R @ (h * (n + sr * r + sd * dn)) + np.array([0, 0, CAM])
            pts.append((cx + CAM * p[0] / p[2], cy + CAM * p[1] / p[2]))
        x0, y0 = int(min(p[0] for p in pts)), int(min(p[1] for p in pts))
        x1, y1 = int(max(p[0] for p in pts)) + 1, int(max(p[1] for p in pts)) + 1
        k = 0.5 + 0.5 * max(0.0, -(n2 @ L))
        lit = Image.blend(Image.new("RGBA", im.size, (10, 12, 20, 255)), im, k)
        warped = lit.transform((x1 - x0, y1 - y0), Image.PERSPECTIVE,
                               tuple(coeffs([(x - x0, y - y0) for x, y in pts], src)), Image.BILINEAR)
        paste(fr, warped, x0 + warped.width / 2, y0 + warped.height / 2)
        ImageDraw.Draw(fr).line(pts + pts[:1], fill=(30, 32, 40, 255), width=max(1, int(3 * size / SIDE)), joint="curve")

def back_out(x):
    x = min(max(x, 0), 1) - 1
    return 1 + 2.4 * x ** 3 + 1.4 * x ** 2

def cube_pose(c, t):
    """Where cube `c` is, how big, and its rotation at time t."""
    dt = t - c["born"]
    e = back_out(dt / 1.2)
    fin = smooth((t - FINALE) / 0.9)
    x = RX + (c["x"] - RX) * ease(dt / 1.2)
    y = RY - 40 + (630 - RY + 40) * e + 14 * math.sin(t * 1.6 + c["ph"])
    y += (880 - 630) * fin
    size = SIDE * (0.15 + 0.85 * e) * (1 - 0.4 * fin)
    spin = c["ph"] + c["w"] * (0.9 * dt + 5 * (1 - ease(dt / 2.0)))
    return x, y, size, rot(0.42 + 0.25 * math.sin(t * 0.7 + c["ph"]), spin, 0.12 * math.sin(t * 0.5 + c["ph"]))

# --- dust and chips: (time, count, origin, speed, colours)
GREYS = [(150, 148, 156), (120, 118, 126), (175, 172, 180), (95, 94, 102)]
SPARK = [(255, 214, 64), (90, 200, 250), (120, 220, 140), (190, 130, 250), (255, 140, 70), (236, 72, 140)]
bits = []
for t0, n, (ox, oy), sp, cols, a0, a1 in [(h, 40, CONTACT, 0.5, GREYS, -170, -60) for h in HITS[:-1]] + [
        (BREAK, 260, (RX, RY - 30), 1.0, GREYS, 0, 360), (FINALE, 220, (W / 2, 510), 0.85, SPARK, -170, -10)]:
    for _ in range(n):
        a = math.radians(rng.uniform(a0, a1))
        v = rng.uniform(500, 1500) * sp
        bits.append(dict(t0=t0, x=ox + rng.uniform(-40, 40), y=oy, vx=v * math.cos(a), vy=v * math.sin(a), c=rng.choice(cols),
                         sz=rng.uniform(5, 12), rot=rng.uniform(0, 6.3), vr=rng.uniform(-9, 9), flip=rng.uniform(5, 12),
                         fall=140 if cols is SPARK else 900))

# --- finale caption
cap = Image.new("RGBA", (1900, 440))
cd = ImageDraw.Draw(cap)
big = ImageFont.truetype(HN, 110, index=1)
cd.text((950, 70), "ClassicPro skins:", font=big, fill=(28, 30, 38, 255), anchor="mm")
cd.text((950, 190), "emergency performance patch", font=big, fill=(28, 30, 38, 255), anchor="mm")
cd.text((950, 315), "CPU 125% down to 24% while the music plays", font=ImageFont.truetype(HN, 62, index=0), fill=(45, 48, 60, 255), anchor="mm")
cd.text((950, 395), f"version {VERSION}", font=ImageFont.truetype(HN, 46, index=0), fill=(70, 74, 88, 255), anchor="mm")
cap = cap.crop(cap.getbbox())
caption = plate(cap.size, 120, 100, 200, 55)
caption.alpha_composite(cap, (120, 120))

glow = Image.new("RGBA", (1400, 1400))
ImageDraw.Draw(glow).ellipse((400, 400, 1000, 1000), fill=(255, 250, 230, 255))
glow = glow.filter(ImageFilter.GaussianBlur(110))

ff = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{W}x{H}",
                       "-r", str(FPS), "-i", "-"]
                      + (["-ss", str(ASTART), "-t", str(SECS), "-i", AUDIO,
                          "-af", f"afade=in:d=0.1,afade=out:st={SECS - 2}:d=2", "-c:a", "aac", "-b:a", "256k"] if AUDIO else [])
                      + ["-c:v", "libx264", "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
                         "-t", str(SECS), OUT], stdin=subprocess.PIPE)

for fn in range(N):
    t = fn / FPS
    fr = bg.copy()
    faces = [frame(i) for i in range(len(clips))]   # every pipe advances every frame, so each face plays in real time
    rd = ImageDraw.Draw(fr)
    if t < BREAK:
        drop = -900 * (1 - ease(t / 0.5))
        ox = shake(t)
        paste(fr, shadow, RX, RY + 150)
        for w in wedges:
            pts = [(x + ox, y + drop) for x, y in w["pts"]]
            rd.polygon(pts, fill=w["c"], outline=ROCK_EDGE, width=2)
        for i, h in enumerate(HITS[:-1]):
            if t >= h:
                for c in CRACKS[i]:
                    rd.line([(x + ox, y) for x, y in c], fill=(40, 38, 46, 255), width=5, joint="curve")
    else:
        dt = t - BREAK
        if dt < 0.5:
            paste(fr, fade(glow, 1 - dt / 0.5), RX, RY - 60)
        for w in wedges:                         # shards: fly out, tumble and fall off screen
            x, y = w["vx"] * dt, w["vy"] * dt + 1800 * dt * dt
            a = w["vr"] * dt
            pts = [(w["cx"] + x + (px - w["cx"]) * math.cos(a) - (py - w["cy"]) * math.sin(a),
                    w["cy"] + y + (px - w["cx"]) * math.sin(a) + (py - w["cy"]) * math.cos(a)) for px, py in w["pts"]]
            if min(p[1] for p in pts) < H + 20:
                rd.polygon(pts, fill=w["c"], outline=ROCK_EDGE, width=2)
        poses = sorted(((cube_pose(c, t), k) for k, c in enumerate(cubes) if t >= c["born"]), key=lambda p: p[0][2])
        for (x, y, size, R), k in poses:          # smallest first, so one rising behind another stays behind it
            sh = shadow.resize((int(shadow.width * size / 420), int(shadow.height * size / 420)))
            paste(fr, fade(sh, 0.6), x, y + size * 1.05)
            draw_cube(fr, x, y, size, R, faces[6 * k:6 * k + 6])
    a = pick_angle(t)
    if a < 99:
        paste(fr, pick.rotate(-(A_HIT - a), Image.BICUBIC), *PIVOT)
    fr.alpha_composite(fade(brand, ease((t - 0.1) / 0.6)), BRAND_XY)

    if t > FINALE:
        k = ease((t - FINALE) / 0.9)
        c = caption.resize((int(caption.width * (0.9 + 0.1 * k)), int(caption.height * (0.9 + 0.1 * k))), Image.LANCZOS)
        paste(fr, fade(c, k), W / 2, 510)

    bd = ImageDraw.Draw(fr)
    for c in bits:
        dt = t - c["t0"]
        if dt < 0:
            continue
        drag = 1 - math.exp(-dt * 2.2)
        x = c["x"] + c["vx"] / 2.2 * drag + 30 * math.sin(dt * 3 + c["rot"])
        y = c["y"] + c["vy"] / 2.2 * drag + c["fall"] * dt * (dt if c["fall"] > 200 else 1)
        if y > H + 20:
            continue
        rot_ = c["rot"] + c["vr"] * dt
        hw, hh = c["sz"], c["sz"] * 0.45 * abs(math.cos(dt * c["flip"]))
        bd.polygon([(x + px * math.cos(rot_) - py * math.sin(rot_), y + px * math.sin(rot_) + py * math.cos(rot_))
                    for px, py in [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)]], fill=c["c"])
    ff.stdin.write(fr.tobytes())
    if fn % 100 == 0:
        print(f"{t:.1f}s", file=sys.stderr)
ff.stdin.close()
ff.wait()
for p in pipes:
    p.kill()
