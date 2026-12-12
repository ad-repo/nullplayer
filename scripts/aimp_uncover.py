#!/usr/bin/env python3
"""Where each AIMP window that hides another is moved, for scripts/aimp_oracle.sh's uncover.

    aimp_windows | python3 -I scripts/aimp_uncover.py <screen width> <screen height>

Reads one window per line, `<id> <x> <y> <w> <h> [title]` (sonique_winewins's output), and prints
`<x> TAB <y> TAB <title>` for each window listed in front of another and hiding more than half of it:
beside the hidden one, at the first of right, left, below that is on the screen and overlaps no other
window; failing that, the first on the screen; failing that, the right-hand spot even off the screen.
Wine keeps a moved window's place and only the main window is cropped, so a window partly off the
screen is still captured whole. A window with no title is not printed. Wine's 1 x 1 placeholders hide
nothing and are hidden by nothing, so they are not read.
"""
import sys


def overlap(a, b):
    """The area two (x, y, w, h) rectangles share."""
    return (max(0, min(a[0] + a[2], b[0] + b[2]) - max(a[0], b[0]))
            * max(0, min(a[1] + a[3], b[1] + b[3]) - max(a[1], b[1])))


def main():
    sw, sh = map(int, sys.argv[1:3])
    wins = []
    for line in sys.stdin:
        _, x, y, w, h, *rest = line.rstrip("\n").split(" ", 5)
        if int(w) >= 2 and int(h) >= 2:
            wins.append((int(x), int(y), int(w), int(h), rest[0] if rest else ""))
    for i, front in enumerate(wins):
        hidden = next((b for b in wins[i + 1:] if 2 * overlap(front, b) > b[2] * b[3]), None)
        if hidden is None or not front[4]:
            continue
        x, y, w, h = hidden[:4]
        spots = [(x + w + 10, y), (x - front[2] - 10, y), (x, y + h + 10)]
        others = [b for j, b in enumerate(wins) if j != i]
        def on_screen(fx, fy):
            return fx >= 0 and fy >= 0 and fx + front[2] <= sw and fy + front[3] <= sh

        def clear(fx, fy):
            rect = (fx, fy, front[2], front[3])
            return not any(overlap(rect, b) for b in others)

        fx, fy = next((p for p in spots if on_screen(*p) and clear(*p)),
                      next((p for p in spots if on_screen(*p)), spots[0]))
        if not (on_screen(fx, fy) and clear(fx, fy)):
            print(f"no clear spot for {front[4]}; moved to {fx},{fy} anyway", file=sys.stderr)
        print(f"{fx}\t{fy}\t{front[4]}")


if __name__ == "__main__":
    main()
