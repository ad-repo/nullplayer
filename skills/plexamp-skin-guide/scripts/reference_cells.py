#!/usr/bin/env python3
"""Writes probes/l35-fixes.json: text, strokes, shadows, icons and widgets, each judged by where it is drawn.

    reference_cells.py <file>"""
import json, sys
B = {"width": 60, "height": 60}
def cell(name, node, style=B):
    n = dict(node); n["style"] = style
    label = {"type": "text", "text": name, "size": 9, "color": "#000000", "style": {"height": 16, "marginTop": 4}}
    return {"type": "box", "as": name, "fill": "#d8d8d8", "style": {"width": 110, "height": 92, "alignItems": "center"}, "children": [label, n]}
T = {"type": "text", "text": "Ag 09", "color": "#202020"}
STAR = {"type": "path", "d": "M12 2 L15 9 L22 9 L16 14 L18 21 L12 17 L6 21 L8 14 L2 9 L9 9 Z", "viewBox": [24, 24]}
R = {"type": "box", "fill": "#c02020"}
cells = [
 cell("text_regular", {**T, "size": 20}), cell("text_400", {**T, "size": 20, "weight": 400}), cell("text_500", {**T, "size": 20, "weight": 500}),
 cell("text_lineHeight", {**T, "size": 20, "lineHeight": 30}), cell("text_two_lines", {**T, "text": "Ag 09 Ag", "size": 20, "lines": 2}),
 cell("text_short_box", {**T, "size": 20}, {"width": 60, "height": 12}), cell("text_own_height", {**T, "size": 20}, {"width": 60}),
 cell("text_serif", {**T, "size": 20, "font": "serif"}), cell("text_display", {**T, "size": 20, "font": "display"}),
 cell("mono_12", {**T, "size": 12, "font": "mono"}), cell("mono_18_own", {**T, "size": 18, "font": "mono"}, {}), cell("mono_bold", {**T, "size": 18, "font": "mono", "weight": 700}),
 cell("fallback_serif", {**T, "text": "夜の海", "size": 18, "fallback": "serif"}), cell("fallback_mono", {**T, "text": "夜の海", "size": 18, "fallback": "mono"}), cell("fallback_sans", {**T, "text": "夜の海", "size": 18}),
 cell("stroke_square", {**R, "stroke": "#202020", "strokeWidth": 6}), cell("stroke_only", {"type": "box", "radius": 30, "stroke": "#202020", "strokeWidth": 6}),
 cell("stroke_clip", {**R, "stroke": "#202020", "strokeWidth": 6, "clip": True, "radius": 10}),
 cell("shadow_plain", {**R, "shadow": "#c0000000", "shadowBlur": 2, "shadowY": 6}, {"width": 40, "height": 40, "marginTop": 8}),
 cell("shadow_hard", {**R, "shadow": "#ff2040c0", "shadowBlur": 0, "shadowX": 8, "shadowY": 6}, {"width": 40, "height": 40, "marginTop": 8}),
 cell("shadow_scaled", {**R, "scale": 0.7, "shadow": "#ff2040c0", "shadowBlur": 0, "shadowX": 8, "shadowY": 6}),
 cell("trim_fill", {**STAR, "fill": "#c02020", "trimStart": 0.1, "trimEnd": 0.6}), cell("trim_from_start", {**STAR, "stroke": "#202020", "strokeWidth": 3, "trimEnd": 0.25}),
 cell("trim_past", {**STAR, "stroke": "#202020", "strokeWidth": 3, "trimStart": 0.75, "trimEnd": 1.5}),
 cell("button_size", {"type": "button", "icon": "play", "size": 20, "action": "toggle", "label": "Play", "color": "#202020"}),
 cell("button_wide", {"type": "button", "icon": "play", "action": "toggle", "label": "Play", "color": "#202020"}, {"width": 60, "height": 30}),
 cell("button_bare", {"type": "button", "icon": "play", "action": "toggle", "label": "Play", "color": "#202020"}, {}),
 cell("spinner_size", {"type": "spinner", "size": 30, "color": "#202020", "rotate": 0.1}, {}), cell("spinner_style", {"type": "spinner", "color": "#202020", "rotate": 0.1}),
 cell("spinner_wide", {"type": "spinner", "color": "#202020", "rotate": 0.1, "strokeWidth": 2}, {"width": 60, "height": 30}),
 cell("widget_60", {"type": "widget", "widget": "rating"}), cell("widget_96", {"type": "widget", "widget": "rating"}, {"width": 96, "height": 20}), cell("widget_106", {"type": "widget", "widget": "rating"}, {"width": 106, "height": 40}),
]
head = {"format": 0, "name": "Reference 35 Fixes", "author": {"name": "NullPlayer reference"}, "scale": False, "landscape": "root", "program": "void main() { }\n"}
root = {"type": "box", "fill": "#808080", "style": {"flex": 1, "flexDirection": "row", "flexWrap": "wrap", "alignContent": "flex-start", "paddingTop": 40, "paddingLeft": 8, "gap": 4}}
out = json.dumps(head, ensure_ascii=False)[:-1] + ',\n "root": ' + json.dumps(root)[:-1] + ', "children": [\n  ' + ",\n  ".join(json.dumps(c, ensure_ascii=False) for c in cells) + "\n ] }\n}\n"
json.loads(out); open(sys.argv[1], "w").write(out)
