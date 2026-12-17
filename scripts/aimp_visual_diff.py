#!/usr/bin/env python3
"""One AIMP skin's main window as real AIMP draws it beside NullPlayer's, with the difference.

  scripts/aimp_visual_diff.py <out.png> <aimp windows.txt> <nullplayer main.png> --track <file> --screen <w>x<h>

<aimp windows.txt> is what scripts/aimp_oracle.sh printed for the skin, one line per AIMP window,
`<skin> <n> <w> x <h> at <x>,<y> <title>`, with the captures `<skin>_<n>.png` beside it; `<n>` is `-`
for one of Wine's 1 x 1 placeholder windows, which the oracle lists but does not capture. AIMP's
main window is the one captioned with the playing track: "artist - title" from --track's tags (read
by ffprobe, which must be installed), else the file name without its extension. A skin with no window
so captioned is not compared (`no-main`): guessing one would measure the wrong window.

A Wine window's capture takes in the windows that overlap it: the main window's capture is the
bounding box of it and every window touching it (an Equalizer docked to the deck), or within a few
points of it, or of every AIMP window, wherever it is (Redly's Skin options, moved off the deck by
the oracle). So the main window is cropped out of that box by the listed geometry, and the parts of
other windows lying over it (the playlist on some decks) are masked out of the difference. A capture
whose size is not that box at a whole backing scale, for exactly one gap, is not compared
(`unaligned`), nor is a main window more than half covered by others (`covered`), nor one reaching
past the screen (`offscreen`, --screen in points): Wine clips it there, so its capture is cut off
(the 4K decks, wider than a laptop screen).

The sheet is AIMP | NullPlayer | difference (red where a pixel differs by more than TOL on any
channel, masked areas grey); see-through pixels are composited over magenta on both sides first.
Prints one line, `ok <size match> <differing %> <difference bbox>`, where the size match is `same`
or `AIMPwxh/NPwxh` in pixels, or `<no-main|unaligned|covered|offscreen> <detail>`. Different sizes are compared over the shared top-left area, since a size
difference is itself the finding.
"""
import argparse, os, re, subprocess, sys
from PIL import Image, ImageChops

TOL = 48  # per channel: Wine's and AppKit's text antialiasing differ by less than this
LINE = re.compile(r'^(\d+|-) (\d+) x (\d+) at (-?\d+),(-?\d+) (.*)$')


def flat(img):
    """The image over magenta, so a see-through pixel compares as one colour on both sides."""
    img = img.convert('RGBA')
    return Image.alpha_composite(Image.new('RGBA', img.size, (255, 0, 255, 255)), img).convert('RGB')


def overlaps(a, b):
    """Positive-area overlap: a window that only touches another is not over it."""
    return a['x'] < b['x'] + b['w'] and b['x'] < a['x'] + a['w'] and a['y'] < b['y'] + b['h'] and b['y'] < a['y'] + a['h']


def touches(a, b, gap):
    """Overlap, edge contact or a gap of at most `gap` points: a window docked beside another is drawn
    in its capture box, and so is one a few points off it (Breeze's, AiREX's Equalizer, 2 and 4 pt)."""
    return (a['x'] <= b['x'] + b['w'] + gap and b['x'] <= a['x'] + a['w'] + gap
            and a['y'] <= b['y'] + b['h'] + gap and b['y'] <= a['y'] + a['h'] + gap)


def capture_box(wins, main, img):
    """(windows in main's capture, its box x, y, w, h, backing scale), or None when no set of windows
    (those within 0-8 points of main, or all of them) makes a box of the capture's size, or two
    different sets do: a match that is not unique may be a coincidence, so it is not compared."""
    boxes = {}
    # ponytail: how far off Wine still counts a window is measured to 4 pt, not known
    for touching in [[v for v in wins if v is main or touches(v, main, gap)] for gap in range(9)] + [wins]:
        ux, uy = min(v['x'] for v in touching), min(v['y'] for v in touching)
        uw = max(v['x'] + v['w'] for v in touching) - ux
        uh = max(v['y'] + v['h'] for v in touching) - uy
        scale = img.width // uw
        if scale >= 1 and img.size == (uw * scale, uh * scale):
            boxes[tuple(map(id, touching))] = (touching, ux, uy, uw, uh, scale)
    return next(iter(boxes.values())) if len(boxes) == 1 else None


def caption(track):
    """AIMP's caption for the track: "artist - title" from its tags, else the file name's stem."""
    def tag(name):
        return subprocess.run(['ffprobe', '-v', 'quiet', '-show_entries', f'format_tags={name}', '-of',
                               'default=nw=1:nk=1', track], capture_output=True, text=True, check=True).stdout.strip()
    artist, title = tag('artist'), tag('title')
    if artist and title:
        return f'{artist} - {title}'
    return title or os.path.splitext(os.path.basename(track))[0]


def aimp_main(listing, track, screen):
    """(main window's image, masks in its pixels); prints the reason and exits when it can't crop."""
    skin = os.path.basename(listing)[:-len('.txt')]
    wins = []
    for line in open(listing, encoding='utf-8', errors='replace'):
        line = line.rstrip('\n')
        if line.startswith(skin + ' ') and (m := LINE.match(line[len(skin) + 1:])):
            n, w, h, x, y, title = m.groups()
            # Wine's 1 x 1 placeholder windows are in no capture (one sits inside Redly's deck).
            if int(w) >= 2 and int(h) >= 2:
                wins.append(dict(n=n, w=int(w), h=int(h), x=int(x), y=int(y), title=title))
    if not wins:
        sys.exit(f'no windows listed in {listing}')
    main = next((v for v in wins if v['title'] == track), None)
    if main is None:
        print(f"no-main no-window-captioned-{track.replace(' ', '_')}")
        sys.exit(0)
    if main['n'] == '-':
        print(f"no-main main-not-captured-{main['w']}x{main['h']}pt")
        sys.exit(0)
    sw, sh = screen
    if main['x'] < 0 or main['y'] < 0 or main['x'] + main['w'] > sw or main['y'] + main['h'] > sh:
        print(f"offscreen {main['w']}x{main['h']}pt-at-{main['x']},{main['y']}")
        sys.exit(0)
    img = Image.open(os.path.join(os.path.dirname(listing), f"{skin}_{main['n']}.png"))
    box = capture_box(wins, main, img)
    if box is None:
        print(f"unaligned {img.width}x{img.height}px-vs-{main['w']}x{main['h']}pt")
        sys.exit(0)
    touching, ux, uy, uw, uh, scale = box
    ox, oy = (main['x'] - ux) * scale, (main['y'] - uy) * scale
    crop = img.crop((ox, oy, ox + main['w'] * scale, oy + main['h'] * scale))
    # Only windows listed before main are in front of it (the listing is front to back); a window
    # behind main is hidden where main is opaque, so masking it would hide main's own pixels.
    front = touching[:next(i for i, v in enumerate(touching) if v is main)]
    masks = []
    for v in front:
        if not overlaps(v, main):
            continue
        l, t = max(v['x'], main['x']), max(v['y'], main['y'])
        r, b = min(v['x'] + v['w'], main['x'] + main['w']), min(v['y'] + v['h'], main['y'] + main['h'])
        masks.append(((l - main['x']) * scale, (t - main['y']) * scale, (r - main['x']) * scale, (b - main['y']) * scale))
    return crop, masks


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('listing')
    ap.add_argument('nullplayer')
    ap.add_argument('--track', required=True, help='the playing file')
    ap.add_argument('--screen', required=True, type=lambda v: tuple(int(n) for n in v.split('x')))
    a = ap.parse_args()
    ref_img, masks = aimp_main(a.listing, caption(a.track), a.screen)
    ref, ours = flat(ref_img), flat(Image.open(a.nullplayer))
    w, h = min(ref.width, ours.width), min(ref.height, ours.height)
    r, g, b = ImageChops.difference(ref.crop((0, 0, w, h)), ours.crop((0, 0, w, h))).split()
    # A pixel differs when any channel does.
    hit = ImageChops.lighter(ImageChops.lighter(r, g), b).point(lambda v: 255 if v > TOL else 0)
    masked = Image.new('L', (w, h), 0)
    for box in masks:
        masked.paste(255, box)
    hit = ImageChops.subtract(hit, masked)
    counted = w * h - masked.histogram()[255]
    if counted < w * h / 2:
        # Another AIMP window covers most of the main one (Skin options, a library frame): nothing to compare.
        print(f'covered {100 - 100 * counted // (w * h)}%-masked')
        sys.exit(0)
    share = 100.0 * hit.histogram()[255] / max(counted, 1)
    view = ours.crop((0, 0, w, h)).point(lambda v: v // 3)
    view.paste((255, 0, 0), mask=hit)
    view.paste((128, 128, 128), mask=masked)
    sheet = Image.new('RGB', (ref.width + ours.width + w + 24, max(ref.height, ours.height)), 'white')
    sheet.paste(ref, (0, 0))
    sheet.paste(ours, (ref.width + 12, 0))
    sheet.paste(view, (ref.width + ours.width + 24, 0))
    sheet.save(a.out)
    size = 'same' if ref.size == ours.size else f'{ref.width}x{ref.height}/{ours.width}x{ours.height}'
    print(f'ok {size} {share:.1f}% {hit.getbbox()}')


if __name__ == '__main__':
    main()
