#!/usr/bin/env python3
"""Where each AIMP window that hides another is moved, for scripts/aimp_oracle.sh's uncover.

    aimp_windows | python3 -I scripts/aimp_uncover.py <screen width> <screen height> [--track <file>]

Reads one window per line, `<id> <x> <y> <w> <h> [title]` (sonique_winewins's output), and prints
`<x> TAB <y> TAB <title>` for each window listed in front of another and hiding more than half of it:
beside the hidden one, at the first of right, left, below that is on the screen and overlaps no other
window; failing that, the first on the screen; failing that, the right-hand spot even off the screen.
Each printed move is planned into the rectangles the later choices see, so two moved windows never
share a spot. Wine keeps a moved window's place and only the main window is cropped, so an auxiliary
window partly off the screen is still captured whole. The main window is the one titled with the
playing track's caption (`--track`, read as aimp_visual_diff.py reads it); it is never moved off the
screen: with no on-screen spot it is left where it is. Without --track no window is known to be the
main one. A window with no title is not printed. Wine's 1 x 1 placeholders hide nothing and are
hidden by nothing, so they are not read.
"""
import argparse, os, sys


def overlap(a, b):
    """The area two (x, y, w, h) rectangles share."""
    return (max(0, min(a[0] + a[2], b[0] + b[2]) - max(a[0], b[0]))
            * max(0, min(a[1] + a[3], b[1] + b[3]) - max(a[1], b[1])))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("sw", type=int)
    ap.add_argument("sh", type=int)
    ap.add_argument("--track", help="the playing file: its main window is the one with its caption")
    a = ap.parse_args()
    main_title = None
    if a.track:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I drops the script dir
        from aimp_visual_diff import caption
        main_title = caption(a.track)
    sw, sh = a.sw, a.sh
    wins = []
    for line in sys.stdin:
        _, x, y, w, h, *rest = line.rstrip("\n").split(" ", 5)
        if int(w) >= 2 and int(h) >= 2:
            wins.append((int(x), int(y), int(w), int(h), rest[0] if rest else ""))
    rects = [w[:4] for w in wins]  # planned positions: a move is recorded here before the next choice
    for i, front in enumerate(wins):
        me = rects[i]
        hidden = next((b for b in rects[i + 1:] if 2 * overlap(me, b) > b[2] * b[3]), None)
        if hidden is None or not front[4]:
            continue
        x, y, w, h = hidden
        spots = [(x + w + 10, y), (x - me[2] - 10, y), (x, y + h + 10)]
        others = [b for j, b in enumerate(rects) if j != i]

        def on_screen(fx, fy):
            return fx >= 0 and fy >= 0 and fx + me[2] <= sw and fy + me[3] <= sh

        def clear(fx, fy):
            rect = (fx, fy, me[2], me[3])
            return not any(overlap(rect, b) for b in others)

        pick = (next((p for p in spots if on_screen(*p) and clear(*p)), None)
                or next((p for p in spots if on_screen(*p)), None))
        if pick is None:
            if front[4] == main_title:
                print(f"no on-screen spot for the main window {front[4]}; left where it is", file=sys.stderr)
                continue
            pick = spots[0]
        fx, fy = pick
        if not (on_screen(fx, fy) and clear(fx, fy)):
            print(f"no clear spot for {front[4]}; moved to {fx},{fy} anyway", file=sys.stderr)
        rects[i] = (fx, fy, me[2], me[3])
        print(f"{fx}\t{fy}\t{front[4]}")


if __name__ == "__main__":
    main()
