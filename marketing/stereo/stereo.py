# stereo.py <out.mp4> <clips-dir> <shots.txt> [audio] [audio_start_s] — "Nutty Null's", a late-night 80s TV ad for a hi-fi store. A wall
# of AIMP decks (clips-dir: one alpha clip per skin from marketing/tools/aimp_looks.sh) sits dark behind padlocks; a
# pitchman in a pink blazer shouts, eight hero decks pop off the shelf one a beat with a paid-music-app price tag, and a
# NULL stamp unlocks each one: it lights up and plays. On the chorus the unlock sweeps the whole wall, a register rings up
# $0.00, and the neon signs relight with the end message either side of the logo, over the whole live store. Bunting across the store hangs the other
# families' skins as cards (shots.txt: one sweep shot per line, framed or transparent); a .mov line there is an alpha
# clip of the cPro cube turning (marketing/tools/cube_looks.sh), shown on a display plinth in the corner. The clips start at the track's audio start, so
# the meters move to the music. Media (clips, track, output) lives in ~/Documents/shots/promo-kit/stereo, not in the repo.
import math, os, random, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from promo_common import HN, brand, ease, fade, paste, smooth

OUT, CLIPS, SHOTS = sys.argv[1], os.path.expanduser(sys.argv[2]), sys.argv[3]
AUDIO = sys.argv[4] if len(sys.argv) > 4 else None
ASTART = float(sys.argv[5]) if len(sys.argv) > 5 else 0
W, H, FPS, SECS = 1920, 1080, 50, 25
T0 = float(os.environ.get("START", 0))           # render from this second on (stills for checking a beat)
N = min(int(os.environ.get("FRAMES", FPS * SECS)), int((SECS - T0) * FPS))
rng = random.Random(80)

BEAT = 0.4992                                    # Electric Avenue, 120.2 BPM, measured from the 30.38 s break
BAR = 4 * BEAT
def B(bar, beat=0):
    return bar * BAR + beat * BEAT
HERO0 = B(0, 2)
TURNS = {"Hitachi_DA-1000": 6, "Akai_GX-635D": 3, "Sony_Media_Tower_Reborn": 3}   # beats out front; the rest get 2

def hero_t0(i):
    """Hero i's turn starts here: out, stamped a beat later, back on the shelf by the next one's. Whole beats, so every
    pop and stamp is on the beat; the Hitachi gets the long turn."""
    return HERO0 + sum(TURNS.get(h[0], 2) for h in HEROES[:i]) * BEAT
WAVE1, REG, FINALE = B(9, 1), B(9, 2), B(11)
CFPS = 25                                        # clip frames kept a second (the skins draw at 30)
MONO = "/System/Library/Fonts/Menlo.ttc"
SKIP = {"Saturn_AIO_v1.0"}                       # recorded its playlist, not a deck
HEROES = [("Akai_GX-635D", "PRO", "$4.99/MONTH", "MONTHLY?\nNULL!"),
          ("AIMP-Cassette", "REMOVE ADS", "$2.99", "ADS?\nNEVER!"),
          ("Nakamichi_BX", "$29.99/YEAR", "BILLED ANNUALLY", "YEARLY?\nNULL!"),
          ("ORBITA-107S", "SKIN PACK", "$2.99", "SKIN PACKS?\nFREE!"),
          ("Romantik-201", "GAPLESS PLAYBACK", "PRO ONLY", "GAPLESS?\nFREE!"),
          ("28_Kenwood_KX-800", "FREE VERSION:", "3 SKINS", "3 SKINS?\nTAKE 'EM ALL!"),
          ("Technics_SL-1200", "10-BAND EQ", "PREMIUM ONLY", "THE EQ?\nFREE!"),
          ("Olimp-004", "VISUALIZER PACK", "$1.99", "VISUALS?\nFREE!"),
          ("Pioneer_RT-707", "FLAC / HI-RES", "PRO ONLY", "HI-RES?\nFREE!"),
          ("Teac_CD-RW890", "PLEX STREAMING", "UPGRADE", "PLEX?\nFREE!"),
          ("Hitachi_DA-1000", "SLEEP TIMER", "PREMIUM", "SLEEP TIMER?\nFREE!"),
          ("Sony_Media_Tower_Reborn", "LIFETIME LICENSE", "$49.99", "LIFETIME?\nNULL!"),
          ("Tascam_32", "CASTING", "PRO FEATURE", "CASTING?\nFREE!")]
WAVE0 = hero_t0(len(HEROES))                     # the wall's unlock follows the last hero's turn
HERO_BOX = (960, 620)                            # the most a hero grows to

# --- clips: probed, laid out on the shelves, decoded once at the size they are drawn
def probe(f):
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
                          "-of", "csv=p=0", f], capture_output=True, text=True).stdout
    return tuple(int(v) for v in out.strip().split(","))

def decode(f, w, h, keep=None):
    """Every frame, or (keep: frame numbers) just those, the rest None: a hero is out front for a second, and all of a
    big clip's frames would hold gigabytes."""
    p = subprocess.Popen(["ffmpeg", "-v", "error", "-i", f, "-vf", f"fps={CFPS},scale={w}:{h}:flags=lanczos",
                          "-f", "rawvideo", "-pix_fmt", "rgba", "-"], stdout=subprocess.PIPE)
    n, out = w * h * 4, []
    while True:
        b = p.stdout.read(n)
        if len(b) < n:
            break
        out.append(Image.frombuffer("RGBA", (w, h), b, "raw", "RGBA", 0, 1) if keep is None or len(out) in keep else None)
    p.wait()
    return out

HERO_DIR = CLIPS + "-hero" if os.path.isdir(CLIPS + "-hero") else CLIPS   # the heroes recorded big, if they were
names = sorted(f[:-4] for f in os.listdir(CLIPS) if f.endswith(".mov") and f[:-4] not in SKIP)
hero_names = [h[0] for h in HEROES]
assert all(h in names for h in hero_names), "a hero clip is missing"
others = [n for n in names if n not in hero_names]
rng.shuffle(others)
order = []                                       # three heroes to one other, so every hero makes the three shelves
for i, h in enumerate(hero_names):
    order.append(h)
    if i % 3 == 2:
        order.append(others[i // 3])
order += others[len(hero_names) // 3:]

ROWS, WALL_Y, PITCH, MAXH, MAXW, GAP, X0, X1 = 3, 464, 202, 168, 360, 18, 24, W - 24
with ThreadPoolExecutor(8) as ex:
    dims = dict(zip(order, ex.map(lambda n: probe(f"{CLIPS}/{n}.mov"), order)))
rows, row = [], []
for n in order:                                  # greedy: fill a shelf left to right, then the next
    w0, h0 = dims[n]
    s = min(MAXH / h0, MAXW / w0)
    w, h = int(w0 * s) // 2 * 2, int(h0 * s) // 2 * 2
    if row and sum(r[1] for r in row) + GAP * len(row) + w > X1 - X0:
        rows.append(row); row = []
        if len(rows) == ROWS:
            break
    row.append((n, w, h))
if row and len(rows) < ROWS:
    rows.append(row)
decks = []
for r, row in enumerate(rows):
    rng.shuffle(row)
    spare = (X1 - X0) - sum(w for _, w, _ in row)
    gap = spare / (len(row) + 1)
    x = X0 + gap
    base = WALL_Y + (r + 1) * PITCH - 16         # the shelf's top
    for n, w, h in row:
        decks.append(dict(name=n, w=w, h=h, cx=x + w / 2, cy=base - h / 2))
        x += w + gap
placed = {d["name"] for d in decks}
missing = [h for h in hero_names if h not in placed]
assert not missing, f"heroes off the wall: {missing}"

def hero_file(n):
    """The big recording if there is one, else the wall clip, which is grown no more than 1.6x so it stays sharp."""
    big = f"{HERO_DIR}/{n}.mov"
    return (big, 99) if os.path.exists(big) else (f"{CLIPS}/{n}.mov", 1.6)

def hero_size(n):
    w0, h0 = dims[n]
    s = min(HERO_BOX[0] / w0, HERO_BOX[1] / h0, hero_file(n)[1])
    return int(w0 * s) // 2 * 2, int(h0 * s) // 2 * 2

with ThreadPoolExecutor(8) as ex:
    walls = list(ex.map(lambda d: decode(f"{CLIPS}/{d['name']}.mov", d["w"], d["h"]), decks))
    def hero_frames(i):
        t0 = hero_t0(i)                          # out front from t0 until the next turn
        f, size = hero_file(hero_names[i])[0], hero_size(hero_names[i])
        n = 100                                  # a 4 s clip; decoded again with its own count if it is not
        while True:
            keep = {0} | {int((t0 + k / FPS) * CFPS) % n for k in range(int((hero_t0(i + 1) - t0) * FPS) + 2)}
            frames = decode(f, *size, keep)
            if len(frames) == n:
                return frames
            n = len(frames)
    heroes = list(ex.map(hero_frames, range(len(hero_names))))
print(f"{len(decks)} decks on {len(rows)} shelves", file=sys.stderr)

def live(frames, t):
    return frames[int(t * CFPS) % len(frames)]   # frame 0 is the audio start, so the meters keep time with the track

def locked(im):
    g = ImageOps.grayscale(im.convert("RGB")).point(lambda v: int(v * 0.4))
    return Image.merge("RGBA", (g, g, g.point(lambda v: min(255, int(v * 1.25))), im.getchannel("A")))

def silhouette(im):
    s = Image.new("RGBA", im.size, (255, 255, 240, 255))
    s.putalpha(im.getchannel("A"))
    return s

def padlock(size):
    k = 4
    s = size * k
    im = Image.new("RGBA", (s, int(s * 1.3)))
    d = ImageDraw.Draw(im)
    d.arc((s * 0.2, 0, s * 0.8, s * 0.62), 180, 360, fill=(170, 172, 180, 255), width=int(s * 0.11))
    d.line((s * 0.255, s * 0.31, s * 0.255, s * 0.62), fill=(170, 172, 180, 255), width=int(s * 0.11))
    d.line((s * 0.745, s * 0.31, s * 0.745, s * 0.62), fill=(170, 172, 180, 255), width=int(s * 0.11))
    d.rounded_rectangle((0, s * 0.52, s, s * 1.3), int(s * 0.12), fill=(236, 182, 52, 255), outline=(150, 100, 20, 255), width=int(s * 0.04))
    d.ellipse((s * 0.42, s * 0.78, s * 0.58, s * 0.94), fill=(60, 40, 10, 255))
    d.polygon([(s * 0.46, s * 0.9), (s * 0.54, s * 0.9), (s * 0.57, s * 1.12), (s * 0.43, s * 1.12)], fill=(60, 40, 10, 255))
    return im.resize((size, int(size * 1.3)), Image.LANCZOS)

for d, fr in zip(decks, walls):
    d.update(frames=fr, dark=locked(fr[0]), flash=silhouette(fr[0]), lock=padlock(max(16, int(min(d["h"] * 0.5, 46)))),
             ph=rng.uniform(0, 6.3))
    d["hero"] = hero_names.index(d["name"]) if d["name"] in hero_names else None
    d["unlock"] = (hero_t0(d["hero"]) + BEAT) if d["hero"] is not None else \
        WAVE0 + (WAVE1 - WAVE0) * (d["cx"] / W) + rng.uniform(-0.06, 0.06)
hero_dark = [locked(f[0]) for f in heroes]
hero_slot = {d["hero"]: d for d in decks if d["hero"] is not None}

# --- the store: a dusky back wall with a neon grid, five shelves, two neon signs flanking the logo
bg = Image.new("RGBA", (W, H))
bd = ImageDraw.Draw(bg)
for y in range(H):
    c = y / H
    bd.line([(0, y), (W, y)], fill=(int(30 + 22 * c), int(16 + 10 * c), int(50 + 14 * c), 255))
grid = Image.new("RGBA", (W, H))
gd = ImageDraw.Draw(grid)
for x in range(0, W + 1, 96):
    gd.line([(x, 0), (x, H)], fill=(200, 60, 200, 30), width=2)
for y in range(0, H + 1, 96):
    gd.line([(0, y), (W, y)], fill=(200, 60, 200, 30), width=2)
bg.alpha_composite(grid)
for r in range(len(rows)):
    y = WALL_Y + (r + 1) * PITCH - 16
    bd.rectangle((0, y, W, y + 16), fill=(58, 34, 26, 255))
    bd.line([(0, y), (W, y)], fill=(120, 80, 56, 255), width=3)
    bd.rectangle((0, y + 16, W, y + 24), fill=(20, 10, 14, 180))

def neon(lines, size, color, width):
    font = ImageFont.truetype(HN, size, index=1)
    while max(font.getlength(l) for l in lines) > width - 50:   # shrunk to fit its spot beside the logo
        size -= 2
        font = ImageFont.truetype(HN, size, index=1)
    im = Image.new("RGBA", (width, int(size * 1.15 * len(lines)) + 80))
    d = ImageDraw.Draw(im)
    for i, l in enumerate(lines):
        d.text((width / 2, 40 + size * 0.55 + i * size * 1.1), l, font=font, fill=color + (255,), anchor="mm")
    glow = im.filter(ImageFilter.GaussianBlur(14))
    core = Image.new("RGBA", im.size)
    cd = ImageDraw.Draw(core)
    for i, l in enumerate(lines):
        cd.text((width / 2, 40 + size * 0.55 + i * size * 1.1), l, font=font, fill=(255, 236, 250, 255), anchor="mm",
                stroke_width=3, stroke_fill=color + (255,))
    out = Image.new("RGBA", im.size)
    for _ in range(2):
        out.alpha_composite(glow)
    out.alpha_composite(core)
    return out
# a lit sign-box behind the logo card, so it reads on the dark store as it does on the other promos' light skies
box = Image.new("RGBA", (900, 300))
xd = ImageDraw.Draw(box)
xd.rounded_rectangle((10, 10, 890, 290), 30, fill=(248, 242, 232, 255), outline=(255, 60, 180, 255), width=8)
boxglow = Image.new("RGBA", (1000, 400))
ImageDraw.Draw(boxglow).rounded_rectangle((50, 50, 950, 350), 40, outline=(255, 60, 180, 200), width=26)
boxglow = boxglow.filter(ImageFilter.GaussianBlur(18))
# a " macOS" sticker on the sign-box's corner: what NullPlayer runs on (the Apple glyph, as the holiday promo draws it)
SF = "/System/Library/Fonts/SFNS.ttf"
mac = Image.new("RGBA", (250, 74))
md_ = ImageDraw.Draw(mac)
md_.rounded_rectangle((0, 0, 249, 73), 18, fill=(28, 28, 32, 255), outline=(255, 255, 255, 255), width=3)
md_.text((48, 38), "\uf8ff", font=ImageFont.truetype(SF, 46), fill=(255, 255, 255, 255), anchor="mm")
md_.text((152, 38), "macOS", font=ImageFont.truetype(SF, 42), fill=(255, 255, 255, 255), anchor="mm")
MAC = mac.rotate(-7, Image.BICUBIC, expand=True)
SIGN_L = neon(["NUTTY", "NULL'S"], 92, (255, 60, 180), 520)
SIGN_R = neon(["HI-FI", "STEREO"], 80, (40, 220, 255), 480)
# the end message: at the finale the signs relight with it, either side of the logo, so it covers none of the decks
END_L = neon(["AIMP SKINS", "NOW SUPPORTED", "v1.0.0"], 64, (255, 60, 180), 520)
END_R = neon(["NO ADS", "NO PAYMENTS", "NO TIERS"], 64, (40, 220, 255), 500)

# --- bunting: the other families' skins as cards pegged to a sagging rope under the logo
def card(path):
    im = Image.open(os.path.expanduser(path)).convert("RGBA")
    if im.getchannel("A").getextrema()[0] == 255:   # a white-framed sweep shot: trim the frame
        box = ImageChops.difference(im.convert("RGB"), Image.new("RGB", im.size, (255, 255, 255))).point(lambda v: 255 if v > 12 else 0).getbbox()
    else:
        box = im.getchannel("A").getbbox()
    im = im.crop(box) if box else im
    im.thumbnail((104, 80), Image.LANCZOS)
    c = Image.new("RGBA", (im.width + 16, im.height + 26))
    d = ImageDraw.Draw(c)
    d.rectangle((0, 10, c.width - 1, c.height - 1), fill=(250, 246, 236, 255), outline=(70, 44, 70, 255), width=2)
    c.alpha_composite(im, (8, 18))
    for px in (c.width * 0.25, c.width * 0.75):     # pegs
        d.rectangle((px - 4, 0, px + 4, 22), fill=(206, 164, 96, 255), outline=(120, 80, 40, 255))
    return c
shot_lines = [l.strip() for l in open(SHOTS) if l.strip()]
CARDS = [card(l) for l in shot_lines if not l.endswith(".mov")][:15]
CUBE_CLIP = next((l for l in shot_lines if l.endswith(".mov")), None)
ROPE_Y, SAG = 300, 96
def rope_y(x):
    u = (x - W / 2) / (W / 2)
    return ROPE_Y + SAG * (1 - u * u)
CARD_X = [W * (i + 0.5) / len(CARDS) for i in range(len(CARDS))]

def bunting(fr, t):
    rd = ImageDraw.Draw(fr, "RGBA")
    rd.line([(x, rope_y(x)) for x in range(-20, W + 21, 20)], fill=(160, 116, 72, 255), width=5)
    flutter = 1 + 3 * math.exp(-((t - (WAVE0 + 1.2)) / 1.4) ** 2)   # the wave rattles them
    for i, (c, x) in enumerate(zip(CARDS, CARD_X)):
        a = 4 * flutter * math.sin(t * 1.7 + i * 1.3)
        r = c.rotate(a, Image.BICUBIC, expand=True)
        th = math.radians(a)
        y = rope_y(x) - 4
        paste(fr, r, x + c.height / 2 * math.sin(th), y + c.height / 2 * math.cos(th))

# --- the cPro cube turning on a plinth in the bottom-right corner, its clip trimmed to the cube's own extent
CUBE_C, cube_frames = (W - 170, 860), []
if CUBE_CLIP:
    cw, ch = probe(os.path.expanduser(CUBE_CLIP))
    cube_frames = decode(os.path.expanduser(CUBE_CLIP), 480, int(480 * ch / cw) // 2 * 2)
    extent = None
    for f in cube_frames[::10]:
        b = f.getchannel("A").getbbox()
        if b:
            extent = b if extent is None else (min(extent[0], b[0]), min(extent[1], b[1]), max(extent[2], b[2]), max(extent[3], b[3]))
    if extent:
        cube_frames = [f.crop(extent) for f in cube_frames]
plinth = Image.new("RGBA", (300, 260))
pd_ = ImageDraw.Draw(plinth)
pd_.polygon([(30, 30), (270, 30), (250, 260), (50, 260)], fill=(96, 62, 120, 255), outline=(255, 60, 180, 255))
pd_.rectangle((14, 10, 286, 40), fill=(64, 44, 80, 255), outline=(255, 60, 180, 255), width=4)

def neon_on(t, seed):
    if t < 0.6:
        return 0
    if t < 1.2:
        return 1 if math.sin(t * 61 + seed) > 0.1 else 0.15
    return 0.9 + 0.1 * math.sin(t * 23 + seed)

# --- the pitchman: big hair, pink blazer, loud tie; two arm poses x mouth open/shut
def pitchman(arms, mouth):
    k = 2
    im = Image.new("RGBA", (560 * k, 600 * k))
    d = ImageDraw.Draw(im)
    P = lambda x, y: (x * k, y * k)
    Bx = lambda x0, y0, x1, y1: (x0 * k, y0 * k, x1 * k, y1 * k)
    SKIN, PINK, PINK_D, HAIR = (238, 186, 146, 255), (255, 140, 196, 255), (214, 90, 152, 255), (34, 22, 20, 255)
    hands = [(70, 150), (490, 150)] if arms == 0 else [(40, 330), (520, 250)]
    for sx, (hx, hy) in zip((180, 380), hands):   # arms, behind the body
        d.line([P(sx, 390), P(hx, hy)], fill=PINK_D, width=70 * k)
        d.ellipse(Bx(hx - 34, hy - 34, hx + 34, hy + 34), fill=SKIN)
    d.polygon([P(120, 600), P(160, 380), P(400, 380), P(440, 600)], fill=PINK)               # blazer
    d.polygon([P(230, 380), P(330, 380), P(300, 600), P(260, 600)], fill=(250, 250, 250, 255))  # shirt
    d.polygon([P(270, 400), P(290, 400), P(312, 560), P(280, 600), P(250, 560)], fill=(40, 200, 230, 255))  # tie
    for y in range(420, 590, 34):
        d.line([P(262, y), P(305, y + 16)], fill=(255, 226, 60, 255), width=8 * k)
    d.polygon([P(230, 380), P(200, 470), P(265, 560)], fill=PINK_D)                          # lapels
    d.polygon([P(330, 380), P(360, 470), P(295, 560)], fill=PINK_D)
    for i in range(16):                                                                     # hair
        a = math.pi * (1.05 + 0.9 * i / 15)
        cx, cy = 280 + 118 * math.cos(a), 210 + 108 * math.sin(a)
        d.ellipse(Bx(cx - 52, cy - 52, cx + 52, cy + 52), fill=HAIR)
    d.ellipse(Bx(182, 112, 378, 330), fill=SKIN)                                             # head
    d.ellipse(Bx(166, 200, 200, 250), fill=SKIN); d.ellipse(Bx(360, 200, 394, 250), fill=SKIN)  # ears
    for ex in (238, 322):                                                                    # eyes, brows
        d.ellipse(Bx(ex - 28, 172, ex + 28, 230), fill=(255, 255, 255, 255), outline=(30, 20, 20, 255), width=3 * k)
        d.ellipse(Bx(ex - 10, 192, ex + 10, 214), fill=(20, 20, 20, 255))
        d.line([P(ex - 30, 150), P(ex + 26, 140 if ex < 280 else 160)], fill=HAIR, width=10 * k)
    d.polygon([P(280, 214), P(266, 256), P(294, 256)], fill=(220, 160, 124, 255))           # nose
    d.ellipse(Bx(226, 252, 334, 284), fill=HAIR)                                             # moustache
    if mouth:
        d.ellipse(Bx(240, 268, 320, 326), fill=(90, 20, 30, 255))
        d.ellipse(Bx(258, 298, 304, 324), fill=(230, 90, 110, 255))
    else:
        d.arc(Bx(236, 250, 324, 306), 20, 160, fill=(90, 20, 30, 255), width=8 * k)
    return im.resize((560, 600), Image.LANCZOS)
MAN = {(a, m): pitchman(a, m) for a in (0, 1) for m in (0, 1)}
MAN_XY = (250, H - 300 + 40)

SPEECH = [(0.3, HERO0 + BEAT - 0.05, "NUTTY NULL'S\nHAS GONE NUTS!")]
SPEECH += [(hero_t0(i) + BEAT, hero_t0(i + 1) + BEAT - 0.05, h[3]) for i, h in enumerate(HEROES[:-1])]
SPEECH += [(hero_t0(len(HEROES) - 1) + BEAT, WAVE0 - 0.05, HEROES[-1][3]), (WAVE0, REG - 0.05, "EVERYTHING\nMUST GO!"),
           (REG, SECS + 1, "OUR PRICES\nARE NULL!")]

def burst(text):
    font = ImageFont.truetype(HN, 54, index=1)
    lines = text.split("\n")
    tw = max(font.getlength(l) for l in lines)
    R = int(max(tw / 2 + 70, 150))
    im = Image.new("RGBA", (2 * R + 20, int(1.5 * R) + 20))
    d = ImageDraw.Draw(im)
    cx, cy = im.width / 2, im.height / 2
    pts = []
    for i in range(32):
        a = 2 * math.pi * i / 32
        r = (1 if i % 2 == 0 else 0.8) * (1 + 0.06 * math.sin(i * 2.3))
        pts.append((cx + R * r * math.cos(a), cy + R * 0.7 * r * math.sin(a)))
    d.polygon(pts, fill=(255, 232, 40, 255), outline=(220, 30, 50, 255), width=6)
    for i, l in enumerate(lines):
        d.text((cx, cy + (i - (len(lines) - 1) / 2) * 60), l, font=font, fill=(220, 30, 50, 255), anchor="mm")
    return im
BURSTS = [burst(s[2]) for s in SPEECH]

# --- hero props: the price tag and the NULL stamp
def tag(l1, l2):
    im = Image.new("RGBA", (330, 200))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((4, 4, 326, 196), 18, fill=(250, 242, 216, 255), outline=(200, 40, 50, 255), width=5)
    d.ellipse((22, 86, 46, 110), fill=(60, 40, 40, 255))
    f1, f2 = ImageFont.truetype(HN, 36, index=1), ImageFont.truetype(HN, 44, index=1)
    while f2.getlength(l2) > 250:
        f2 = ImageFont.truetype(HN, f2.size - 2, index=1)
    while f1.getlength(l1) > 250:
        f1 = ImageFont.truetype(HN, f1.size - 2, index=1)
    d.text((185, 72), l1, font=f1, fill=(30, 30, 36, 255), anchor="mm")
    d.text((185, 132), l2, font=f2, fill=(200, 30, 40, 255), anchor="mm")
    return im
TAGS = [tag(h[1], h[2]) for h in HEROES]
CUBE_TAG = tag("cPro CUBE", "$0.00").resize((231, 140), Image.LANCZOS)   # on the plinth: the one thing already free

st = Image.new("RGBA", (420, 190))
sd = ImageDraw.Draw(st)
sd.rounded_rectangle((8, 8, 412, 182), 26, outline=(214, 24, 40, 255), width=14)
sd.text((210, 98), "NULL", font=ImageFont.truetype(HN, 132, index=1), fill=(214, 24, 40, 255), anchor="mm")
STAMP = st.rotate(14, Image.BICUBIC, expand=True)
STAMP = fade(STAMP, 0.92)

HERO_C = (W / 2 + 40, 660)                      # where a hero stands, out in front of the wall

def hero_pose(i, t):
    """How far hero i is out of its slot (0 on the shelf, 1 in front) and whether it is drawn out at all."""
    t0, end = hero_t0(i), hero_t0(i + 1)
    out = ease((t - t0) / 0.24)
    back = smooth((t - (end - 0.5 * BEAT)) / (0.5 * BEAT))
    return out * (1 - back), t0 <= t < end

# --- finale: the register's LED
LED = ImageFont.truetype(MONO, 128, index=1)
LED_S = ImageFont.truetype(MONO, 58, index=1)
def register(suffix):
    im = Image.new("RGBA", (700, 250))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((0, 0, 700, 250), 24, fill=(70, 72, 80, 255))
    d.rounded_rectangle((22, 22, 678, 228), 14, fill=(14, 10, 10, 255))
    d.text((350, 110), "$0.00", font=LED, fill=(255, 70, 40, 255), anchor="mm")
    d.text((350, 196), suffix, font=LED_S, fill=(255, 140, 60, 255), anchor="mm")
    return im
REGS = [(REG, register("/MONTH")), (REG + 2 * BEAT, register("/YEAR")), (REG + 4 * BEAT, register("FOREVER"))]

brand_img, BRAND_XY = brand(W)

# --- VHS: scanlines throughout, static and a rolling bar at the start, the PLAY readout
scan = Image.new("RGBA", (W, H))
sc = ImageDraw.Draw(scan)
for y in range(0, H, 3):
    sc.line([(0, y), (W, y)], fill=(0, 0, 0, 34))
noise = []
for _ in range(4):
    n = Image.effect_noise((W // 4, H // 4), 90).convert("RGBA").resize((W, H), Image.NEAREST)
    noise.append(n)
OSD = ImageFont.truetype(MONO, 46, index=1)

ff = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{W}x{H}",
                       "-r", str(FPS), "-i", "-"]
                      + (["-ss", str(ASTART + T0), "-t", str(N / FPS), "-i", AUDIO,
                          "-af", f"afade=in:d=0.1,afade=out:st={max(0.0, SECS - T0 - 2)}:d=2", "-c:a", "aac", "-b:a", "256k"] if AUDIO else [])
                      + ["-c:v", "libx264", "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
                         "-t", str(N / FPS), OUT], stdin=subprocess.PIPE)

for fn in range(N):
    t = T0 + fn / FPS
    fr = bg.copy()
    if t < FINALE + 0.3:                          # the store's signs, flickering out at the finale
        off = 1 if t < FINALE else (0.2 if math.sin(t * 61) > 0.2 else 1) * (1 - (t - FINALE) / 0.3)
        fr.alpha_composite(fade(SIGN_L, neon_on(t, 0) * off), (30, 40))
        fr.alpha_composite(fade(SIGN_R, neon_on(t - 0.15, 2) * off), (W - 30 - SIGN_R.width, 50))
    if t >= FINALE:                               # … and relighting with the end message
        fr.alpha_composite(fade(END_L, neon_on(t - FINALE - 0.1, 0)), (10, 22))
        fr.alpha_composite(fade(END_R, neon_on(t - FINALE - 0.25, 2)), (W - 10 - END_R.width, 22))

    out_now = [(i, *hero_pose(i, t)) for i in range(len(HEROES))]
    away = {i for i, _, drawn in out_now if drawn}
    for d in decks:
        if d["hero"] in away:
            continue
        dt = t - d["unlock"]
        if dt < 0:
            paste(fr, d["dark"], d["cx"], d["cy"])
            paste(fr, d["lock"], d["cx"], d["cy"] + 4 * math.sin(t * 3 + d["ph"]) * (t > WAVE0 - 0.6))
            continue
        im = live(d["frames"], t)
        if dt < 0.25:                            # pops a little as it lights
            k = 1 + 0.12 * math.sin(math.pi * dt / 0.25)
            im = im.resize((int(im.width * k), int(im.height * k)), Image.BILINEAR)
        paste(fr, im, d["cx"], d["cy"])
        if dt < 0.18:
            paste(fr, fade(d["flash"], 0.8 * (1 - dt / 0.18)), d["cx"], d["cy"])
        if dt < 0.6:                             # the padlock flies off
            lk = d["lock"].rotate(-260 * dt, Image.BICUBIC, expand=True)
            paste(fr, fade(lk, 1 - dt / 0.6), d["cx"] + 160 * dt, d["cy"] - 300 * dt + 600 * dt * dt)

    bunting(fr, t)
    if cube_frames:
        paste(fr, plinth, CUBE_C[0], H - 110)
        cf = cube_frames[int(t * CFPS * 2) % len(cube_frames)]   # double speed: the recording rests on each face 1.5 s
        paste(fr, cf, CUBE_C[0], H - 240 - cf.height / 2 + 30 + 6 * math.sin(t * 2))
        paste(fr, CUBE_TAG.rotate(-6 + 3 * math.sin(t * 1.5), Image.BICUBIC, expand=True), CUBE_C[0] + 10, H - 100)
    for i, k, drawn in out_now:                  # the hero out in front
        if not drawn:
            continue
        slot, frames = hero_slot[i], heroes[i]
        t0 = hero_t0(i)
        hit = t0 + BEAT
        fr.alpha_composite(Image.new("RGBA", (W, H - WALL_Y + 20), (8, 4, 16, int(120 * k))), (0, WALL_Y - 20))
        x = slot["cx"] + (HERO_C[0] - slot["cx"]) * k
        y = slot["cy"] + (HERO_C[1] - slot["cy"]) * k
        im = frames[0] if t < hit else live(frames, t)
        im = hero_dark[i] if t < hit else im
        s = (slot["w"] + (im.width - slot["w"]) * k) / im.width
        shake_ = 10 * math.exp(-(t - hit) * 18) * math.sin((t - hit) * 90) if t >= hit else 0
        if s < 0.999:
            im = im.resize((max(2, int(im.width * s)), max(2, int(im.height * s))), Image.BILINEAR)
        paste(fr, im, x + shake_, y)
        if t >= hit and t - hit < 0.18:
            fl = silhouette(im)
            paste(fr, fade(fl, 0.7 * (1 - (t - hit) / 0.18)), x + shake_, y)
        if t < hit:
            lk = padlock(int(60 + 30 * k))
            paste(fr, lk, x, y)
        elif t - hit < 0.6:
            dt = t - hit
            lk = padlock(90).rotate(-260 * dt, Image.BICUBIC, expand=True)
            paste(fr, fade(lk, 1 - dt / 0.6), x + 260 * dt, y - 500 * dt + 900 * dt * dt)
        if k > 0.05:                             # the price tag on its string, swinging in
            tx, ty = x + im.width / 2 + 210, y - 40
            sw = 10 * math.exp(-(t - t0) * 3) * math.sin((t - t0) * 9)
            ImageDraw.Draw(fr, "RGBA").line([(x + im.width / 2 - 20, y - im.height / 2 + 20), (tx - 130, ty)], fill=(230, 220, 200, int(255 * k)), width=3)
            tg = fade(TAGS[i].rotate(sw - 6, Image.BICUBIC, expand=True), k)
            paste(fr, tg, tx + shake_, ty)
            if t >= hit:
                dt = t - hit
                sk = 1 + 1.4 * (1 - ease(dt / 0.09))
                stp = STAMP.resize((int(STAMP.width * sk * 0.56), int(STAMP.height * sk * 0.56)), Image.BILINEAR)
                paste(fr, fade(stp, min(1, k * 1.2)), tx + 30 + shake_, ty + 44)

    if t >= REG:                                  # the register rings up nothing, three times
        j = max(i for i, (t1, _) in enumerate(REGS) if t >= t1)
        dt = t - REGS[j][0]
        go = 1 - smooth((t - FINALE) / 0.4)
        if go > 0:
            r = REGS[j][1]
            k = 1 + 0.12 * math.exp(-dt * 10)
            r = r.resize((int(r.width * k * (0.6 + 0.4 * ease((t - REG) / 0.3))), int(r.height * k * (0.6 + 0.4 * ease((t - REG) / 0.3)))), Image.LANCZOS)
            paste(fr, fade(r, go), W / 2 + 140, 620)

    talking = [j for j, (a, b, _) in enumerate(SPEECH) if a <= t < b]
    beat_n = int(t / BEAT)
    man = MAN[(beat_n % 2, int(bool(talking) and (t * 8) % 1 < 0.55))]
    bob = 10 * abs(math.sin(math.pi * t / BEAT))
    paste(fr, fade(man, ease((t - 0.3) / 0.4)), MAN_XY[0], MAN_XY[1] - bob)
    for j in talking:
        dt = t - SPEECH[j][0]
        k = ease(dt / 0.18) * (1 + 0.15 * math.exp(-dt * 8))
        b = BURSTS[j]
        b = b.resize((max(2, int(b.width * k)), max(2, int(b.height * k))), Image.BILINEAR).rotate(3 * math.sin(t * 6), Image.BICUBIC, expand=True)
        paste(fr, b, 330, 430)

    fr.alpha_composite(scan)
    if t < 0.55:                                  # tape static rolling into picture
        fr.alpha_composite(fade(noise[fn % len(noise)], 1 - smooth(t / 0.55)))
        yb = int((t / 0.55) * H)
        ImageDraw.Draw(fr, "RGBA").rectangle((0, yb - 40, W, yb + 40), fill=(255, 255, 255, 90))
    if t < 2.4 and int(t * 2) % 2 == 0:
        od = ImageDraw.Draw(fr, "RGBA")
        od.text((W - 260, H - 90), "PLAY ►", font=OSD, fill=(0, 0, 0, 200))
        od.text((W - 264, H - 94), "PLAY ►", font=OSD, fill=(240, 240, 240, 255))
    fr.alpha_composite(boxglow, (W // 2 - 500, -30))   # the logo is whole from the first frame, over the static
    fr.alpha_composite(box, (W // 2 - 450, 20))
    fr.alpha_composite(brand_img, BRAND_XY)
    paste(fr, MAC, W // 2 + 380, 300)
    ff.stdin.write(fr.tobytes())
    if fn % 100 == 0:
        print(f"{t:.1f}s", file=sys.stderr)
ff.stdin.close()
ff.wait()
if ff.returncode:
    sys.exit("ffmpeg failed")
