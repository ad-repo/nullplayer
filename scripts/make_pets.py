#!/usr/bin/env python3
"""Draws NullPlayer's own pets (Sources/NullPlayer/Resources/Pets) as Codex-format sheets.

A cell is 24x26 art pixels, drawn 8 times larger: 192x208. Each pet is a folder with pet.json and an 8x9
spritesheet.png; egg.png and grave.png are single cells. Needs Pillow. Run: scripts/make_pets.py [out-dir]
"""
import json, pathlib, sys
from PIL import Image, ImageDraw

W, H, SCALE = 24, 26, 8
ROWS = [("idle", 6), ("running-right", 8), ("running-left", 8), ("waving", 4), ("jumping", 5),
        ("failed", 8), ("waiting", 6), ("running", 6), ("review", 6)]
INK, WHITE = (38, 32, 56, 255), (255, 255, 255, 255)


class Cell:
    def __init__(self):
        self.image = Image.new("RGBA", (W, H))
        self.draw = ImageDraw.Draw(self.image)

    def dots(self, points, color=INK):
        for p in points:
            self.draw.point(p, color)

    def blob(self, box, color):
        self.draw.ellipse(box, fill=color, outline=INK)


def face(c, cx, y, mood, look=0, spread=3):
    left, right = cx - spread + look, cx + spread + look
    if mood == "blink":
        c.dots([(left - 1, y + 1), (left, y + 1), (right, y + 1), (right + 1, y + 1)])
    elif mood == "sick":
        for x in (left, right):
            c.dots([(x - 1, y - 1), (x + 1, y - 1), (x, y), (x - 1, y + 1), (x + 1, y + 1)])
    elif mood == "happy":
        for x in (left, right):
            c.dots([(x - 1, y + 1), (x, y), (x + 1, y + 1)])
    else:
        for x in (left, right):
            c.draw.rectangle((x, y, x + 1, y + 1), fill=INK)
    mouths = {"sick": [(-1, 4), (0, 3), (1, 3), (2, 4)], "sad": [(-1, 4), (0, 3), (1, 3), (2, 4)],
              "open": [(0, 3), (1, 3), (0, 4), (1, 4)], "happy": [(-1, 3), (0, 4), (1, 4), (2, 3)]}
    c.dots([(cx + look + dx, y + dy) for dx, dy in mouths.get(mood, [(0, 3), (1, 3)])])


def note(c, x, y, color):
    c.dots([(x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1), (x + 1, y - 1), (x + 1, y - 2), (x + 2, y - 2)], color)


def pose(state, f):
    """(lift, squash, step, face, look) of one frame."""
    if state == "idle":
        return 0, f in (2, 3), 0, "blink" if f == 4 else "open", 0
    if state in ("running-right", "running-left"):
        return int(f % 4 in (1, 2)), 0, f % 4, "plain", 2 if state.endswith("right") else -2
    if state == "waving":
        return 0, 0, 0, "happy", 0
    if state == "jumping":
        return [0, 2, 5, 3, 0][f], f in (0, 4), 0, "happy", 0
    if state == "failed":
        return 0, 1, 0, "sick", [0, -1, 0, 1][f % 4]
    if state == "waiting":
        return 0, f in (2, 3), 0, "blink" if f == 5 else "sad", 0
    if state == "running":
        return f % 2, 0, f % 4, "happy", 0
    return 0, f % 2, 0, "open" if f % 2 else "plain", 0  # review: munching a note


def feet(c, cx, spread, step, lift, color):
    for side, up in ((-1, step == 1), (1, step == 3)):
        x = cx + side * spread
        y = H - 3 - lift - int(up)
        c.draw.rectangle((x - 1, y, x + 1, y + 1), fill=color, outline=INK)


def baby(state, f):
    c, (lift, squash, step, mood, look) = Cell(), pose(state, f)
    body, top = (255, 158, 189, 255), 11 + squash - lift
    feet(c, 11, 4, step, lift, body)
    c.blob((3 - squash, top, 19 + squash, 23 - lift), body)
    c.dots([(6, top + 3), (7, top + 2)], WHITE)
    c.draw.line((12, top - 1, 12, top - 6), fill=INK)          # a quaver's stem and flag for a sprout
    c.draw.line((13, top - 6, 15, top - 4), fill=INK)
    c.dots([(5, top + 8), (17, top + 8)], (235, 98, 140, 255))
    face(c, 11, top + 5, mood, look)
    extras(c, state, f, top)
    return c.image


def adult(state, f):
    c, (lift, squash, step, mood, look) = Cell(), pose(state, f)
    body, belly, cups = (108, 190, 226, 255), (226, 244, 250, 255), (255, 178, 64, 255)
    lift = min(lift, 3)
    top = 7 + squash - lift
    feet(c, 11, 4, step, lift, body)
    arm = -5 if state == "waving" and f % 2 else -3 if state in ("waving", "jumping", "running") else 0
    c.draw.rectangle((2, 17 - lift, 5, 19 - lift), fill=body, outline=INK)
    c.draw.rectangle((17, 17 - lift + arm, 20, 19 - lift + arm), fill=body, outline=INK)
    c.draw.rounded_rectangle((4, top, 18, 23 - lift), radius=5, fill=body, outline=INK)
    c.draw.ellipse((7, 16 - lift, 15, 22 - lift), fill=belly)
    c.draw.line((7, top - 3, 15, top - 3), fill=INK)            # headphones: the band, then the cups
    c.dots([(5, top - 2), (6, top - 2), (16, top - 2), (17, top - 2), (4, top - 1), (18, top - 1), (3, top), (19, top), (3, top + 1), (19, top + 1)])
    for x in (2, 17):
        c.draw.rectangle((x, top + 2, x + 3, top + 7), fill=cups, outline=INK)
    look = max(-1, min(1, look))
    face(c, 11, top + 5, mood, look)
    extras(c, state, f, top)
    return c.image


def extras(c, state, f, top):
    if state == "review":                                      # a note comes in and is eaten
        if f < 4:
            note(c, 20 - f, max(top, 3) + 6 - f, INK)
    elif state == "failed":
        c.dots([(21, max(1, top - 2) + f % 4), (21, max(1, top - 2) + f % 4 + 1)], (74, 144, 226, 255))
    elif state == "waiting" and f >= 2:
        c.dots([(20, 3), (21, 3), (22, 4), (21, 5), (21, 7)])


def egg():
    c = Cell()
    c.blob((4, 5, 18, 23), (250, 240, 214, 255))
    for x, y in ((7, 11), (13, 9), (10, 17), (15, 17)):
        c.draw.rectangle((x, y, x + 1, y + 1), fill=(214, 92, 134, 255))
    c.dots([(8, 8), (7, 9)], WHITE)
    return c.image


def grave():
    c, stone = Cell(), (176, 180, 196, 255)
    c.draw.rounded_rectangle((5, 5, 17, 27), radius=6, fill=stone, outline=INK)
    c.draw.line((1, 24, 21, 24), fill=INK)
    c.draw.rectangle((0, 25, W, H), fill=(0, 0, 0, 0))
    note(c, 10, 15, INK)
    c.dots([(3, 23), (3, 22), (19, 23), (19, 22), (20, 23)], (90, 160, 90, 255))
    return c.image


def big(image):
    return image.resize((image.width * SCALE, image.height * SCALE), Image.NEAREST)


def main():
    out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).parent.parent / "Sources/NullPlayer/Resources/Pets")
    for folder, name, draw in (("baby", "Quaver", baby), ("adult", "Cans", adult)):
        sheet = Image.new("RGBA", (W * 8, H * 9))
        for row, (state, frames) in enumerate(ROWS):
            for f in range(frames):
                sheet.paste(draw(state, f), (f * W, row * H))
        (out / folder).mkdir(parents=True, exist_ok=True)
        big(sheet).save(out / folder / "spritesheet.png", optimize=True)
        meta = {"id": f"nullplayer-{folder}", "displayName": name, "description": f"NullPlayer's {folder} pet.", "spritesheetPath": "spritesheet.png"}
        (out / folder / "pet.json").write_text(json.dumps(meta, indent=2) + "\n")
    big(egg()).save(out / "egg.png", optimize=True)
    big(grave()).save(out / "grave.png", optimize=True)


if __name__ == "__main__":
    main()
