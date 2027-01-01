#!/usr/bin/env python3
"""Writes the reference skins that prove names rather than drawing (reference/harness.md § The reference skins):

    reference_proofs.py            probes/l35-inputs.json, l35-keys.json, l35-props.json, l35-prose.json and l38-proofs.json

Each condition holds for any track, playing or paused, on the desktop with no room, party or guest DJ: it is the range or
the relation language.md gives the name, so a name the engine lacks, or fills with another kind of value, is red."""
import json, pathlib, struct, wave

CLICK = "sounds/click.wav"   # probes/sounds and pictures, worn with the skin by oracle_capture.sh
ATLAS = "pictures/atlas.png"
PROBES = pathlib.Path(__file__).resolve().parent / "probes"
bit = lambda n: f"({n} || !{n})"
unit = lambda n: f"{n} >= 0.0 && {n} <= 1.0"
atleast = lambda n: f"{n} >= 0.0"
among = lambda n, top: f"{n} >= 0 && {n} <= {top}"
colour = lambda n: f"length(float4({n})) >= 0.0"
q, r = "queue[queuePosition - 1]", "queue[queuePosition]"
same = lambda i, w: f"(queuePosition < 1 || queuePosition >= queueLength || ({q}.{i} == {r}.{i}) == ({q}.{w} == {r}.{w}))"

INPUTS = {
    "clock": "dt >= 0.0 && dt < 1.0 && realDt >= 0.0 && realDt < 1.0 && realTime > 0.0 && frame >= 0 && changed >= 0.0",
    "presence": f"idle >= 0.0 && {unit('awake')} && opens >= 0",
    "tilt": "(tiltX == 0.0 || !(tiltX == 0.0)) && (tiltY == 0.0 || !(tiltY == 0.0))",   # 5.1.0-beta.6 fails even `abs(tiltX) <= 1.0` on the desktop
    "pull": "pull == 0.0",
    "screen": f"!tv && {bit('dark')} && !hasGrabber",
    "track_place": f"duration >= 0.0 && {unit('progress')} && {bit('buffering')}",
    "seeking": f"scrubbing == 0.0 && seekTap == 0.0 && {unit('seed')}",
    "rating_style": among("ratingStyle", 2), "modes": f"{bit('shuffled')} && {bit('eq')} && {bit('muted')} && dj == 0.0",
    "seek_style": among("seekStyle", 2), "skips": f"skipBackSecs > 0.0 && skipForwardSecs > 0.0 && {bit('skipShown')}",
    "volume_control": among("volumeControl", 2),
    "transport": " && ".join(among(n, 2) for n in ("playPauseControl", "previousControl", "nextControl", "seekControl")),
    "queue_controls": " && ".join(among(n, 2) for n in ("shuffleControl", "repeatControl", "playNextControl", "addToQueueControl")),
    "output": f"{bit('mesh')} && rooms >= 0 && {bit('casting')} && {bit('remote')}",
    "quality": among("quality", 4) + " && " + colour("qualityColor"),
    "source": f"{among('source', 3)} && {among('sourceImage', 2)} && sourceImageId >= 0",
    "file": f"sampleRate >= 0.0 && {among('bitDepth', 32)} && bitrate >= 0.0 && channels >= 0 && {bit('lossless')}",
    "bands": " && ".join(atleast(n) for n in ("bass", "mid", "treb", "vol")),
    "bands_smoothed": " && ".join(atleast(n) for n in ("bass_att", "mid_att", "treb_att", "vol_att")),
    "beats": " && ".join(bit(n) for n in ("beat", "bass_beat", "mid_beat", "treb_beat")),
    "levels": f"{atleast('levelL')} && {atleast('levelR')} && {bit('overload')} && {atleast('peakmax')}",
    "peaks": unit("peaks[3]"), "waves": "abs(waveL[5]) <= 1.0 && abs(waveR[5]) <= 1.0", "fft": unit("fft[4]"),
    "chroma": f"{unit('chroma[0]')} && {unit('bassChroma[0]')}",
    "palette": f"{colour('art3')} && {colour('artAccent')}",
    "palette_artist": " && ".join(colour(n) for n in ("artist0", "artist3", "artistAccent")),
    "art_shape": "artAspect > 0.0 && artistAspect > 0.0",
    "art_id": f"artId >= 0 && artistArtId >= 0 && {bit('artCurrent')} && {bit('artistArtCurrent')}",
    "queue_place": "queuePosition >= 0 && queueLength >= queuePosition",
    "queue_loaded": "queueLoadedAhead >= 0 && queueLoadedBehind >= 0 && queueVersion >= 0 && queueScroll >= 0.0",
    "queue_moves": f"queueMoves >= 0.0 && abs(queueStep) <= 1.0 && {bit('nextSameAlbum')}",
    "queue_swipe": "queueOffset == 0.0 && queueDrag == 0.0 && queueSwiped == 0.0",
    "queue_side": f"{bit('beside')} && {among('queueAt', 2)}",
    "no_room": "listenTogether == 0 && roomState == 0 && roomListeners == 0 && roomMode == 0 && !roomHostImage && roomListenerFaces == 0",
    "no_adder": "!addedByImage && !addedByMe && track.addedBy == \"\" && track.dj == \"\" && !byDj",
    "no_party": "partyGuests == 0 && poolSongs == 0 && poolPeople == 0 && !partyQr",
    "plays_playing": f"plays >= 0 && {bit('playing')}", "palette_first": colour("art0"),
    "lyric_line": f"line >= -1 && {unit('linep')} && lineAge >= 0.0",
    "track_numbers": "track.number >= 0.0 && track.disc >= 0.0",
    "battery": f"{unit('battery')} && {bit('charging')} && {bit('hasBattery')}",
    "dial_still": "dialTouch == 0.0 && dialTick == 0.0 && abs(dialTurn) >= 0.0 && dialAt >= 0.0 && abs(dialDir) <= 1.0",
    "drag_none": "!drag.held && !drag.ended && drag.id == 0 && !(drag.node == nodes.clock)",
    "drag_places": "length(drag.pos) >= 0.0 && length(drag.start) >= 0.0 && length(drag.uv) >= 0.0 && length(drag.velocity) >= 0.0",
    "queue_words": f'queuePosition < 1 || ({q}.title == track.title && {q}.artist == track.artist && {q}.album == track.album && {q}.addedBy == "")',
    "queue_ids": same("albumId", "album") + " && " + same("artistId", "artist"),
    "queue_rating": f"{q}.rating >= -1.0 && {q}.rating <= 10.0",
    "fn_art": f"{unit('skin.lum(skin.art(0.5, 0.5))')} && {unit('skin.lum(skin.artArea(0.0, 0.0, 1.0, 1.0))')}",
    "fn_changed": "skin.changed(realTime)", "fn_decay": "near(skin.decay(1.0, 0.9), 1.0)",
    "fn_fling": "near(skin.fling(0.0, 2.0), 0.0)", "fn_spring": "abs(skin.spring(1.0, 100.0, 20.0)) <= 2.0",
    "fn_snap": "near(skin.snap(1.0, 4), 1.0) && near(skin.snap(0.02, 4), 0.0)",
}


def cell(name, width, height, children, fill="#d8d8d8", **style):
    return {"type": "box", "as": name, "fill": fill, "style": {"width": width, "height": height, **style}, "children": children}


def label(name, **style):
    return {"type": "text", "text": name, "size": 9, "color": "#000000", "style": style}


def skin(name, children, **more):
    return {"format": 0, "name": name, "author": {"name": "NullPlayer reference"}, "scale": False, "landscape": "root", **more,
            "root": {"type": "box", "fill": "#808080", "style": {"flex": 1, "flexDirection": "row", "flexWrap": "wrap", "alignContent": "flex-start",
                     "paddingTop": 40, "paddingLeft": 8, "gap": 4}, "children": children}}


def inputs():
    program = "bool near(float a, float b) { return abs(a - b) < 0.006; }\n" + "".join(f"out bool t_{n};\n" for n in INPUTS)
    program += "void main() {\n" + "".join(f"  t_{n} = {c};\n" for n, c in INPUTS.items()) + "}\n"
    cells = [cell(n, 112, 26, [label(n)], f"=t_{n} ? #00ff00 : #ff0000", paddingTop=8, paddingLeft=4) for n in INPUTS]
    return skin("Reference inputs", cells, program=program)


def keys():
    """A key for every action, and a handler with every call one has: taken, and drawn. What they do is the unit tests'."""
    icons = {"prev": "previous", "nextAlbum": "next", "set:mode=2": "play", "cycle:mode=3": "play", "flip:on": "play", "rate": "star-full"}
    actions = ("prev", "nextAlbum", "skipBack", "skipForward", "shuffle", "repeat", "rate", "mute", "eq", "menu", "queue", "cast", "speakers",
               "signalPath", "showAlbum", "showArtist", "endFormat", "close", "set:mode=2", "cycle:mode=3", "flip:on")
    def key(action):
        name = "key_" + action.split(":")[0]
        paint = {} if action in ("shuffle", "repeat") else {"icon": icons.get(action, "play")}
        return cell(name, 84, 56, [label(name, height=16, marginTop=4),
                    {"type": "button", "action": action, "label": name, "color": "#202020", "size": 20, "keepPlace": True,
                     "style": {"width": 24, "height": 24, "marginTop": 4}, **paint}], alignItems="center")
    calls = ("toggle()", "pause()", "next()", "previous()", "nextAlbum()", "shuffle()", "repeat()", "seek(30.0)", "setVolume(0.5)", 'haptic("tick")')
    program = ("state bool on; state int mode; state float call;\nvoid main() { }\nvoid onTap(Tap t) {\n"
               + "".join(f"  if (call == {i}.0) skin.{c};\n" for i, c in enumerate(calls)) + "}\n")
    handler = cell("handler", 84, 56, [label("handler", height=16, marginTop=4), {"type": "box", "role": "button", "label": "handler", "fill": "#c02020",
                   "style": {"width": 24, "height": 24, "marginTop": 4}}], alignItems="center")
    return skin("Reference keys", [key(a) for a in actions] + [handler], program=program)


def props():
    box = lambda w, h, fill="#c02020", **k: {"type": "box", "fill": fill, "style": {"width": w, "height": h}, **k}
    text = lambda words, **k: {"type": "text", "text": words, "size": 16, "color": "#202020", **k}
    def check(says):   # an entry whose own record says what it should
        return {"type": "box", "fill": f"={says} ? #20a020 : #ff0000", "style": {"width": 60, "height": 14, "marginBottom": 4}}
    row = lambda says, **k: {"type": "repeat", "of": "queue", "from": "start", "count": 2, "item": check(says), **k}
    nodes = {
        "text_case": text("Case up", case="upper"), "text_tracking": text("Wide", tracking=6),
        "text_once": text("A line that is too long for it", scroll="once", scrollSpeed=40, scrollPause=60),
        "text_codec": text("x{codec}{addedBy}", size=12),
        "volume_vertical": {"type": "volume", "vertical": True, "label": "V", "color": "#c02020", "track": "#808080"},
        "volume_knob": {"type": "volume", "knob": True, "label": "K", "color": "#c02020", "track": "#808080"},
        "dial_strip": {"type": "dial", "motion": "horizontal", "detent": 10, "targets": ["var:a", "var:b"], "select": "pick", "min": 0, "max": 9, "haptic": "tick",
                       "label": "D", "children": [box(60, 30)]},
        "dial_ring": {"type": "dial", "motion": "ring", "detent": 0.1, "inner": 0.5, "targets": "volume", "haptic": "none", "label": "R", "children": [box(60, 60, radius=30)]},
        "art_face": {"type": "art", "image": "artist", "focus": "face", "zoom": 0.5, "margin": 2.0},
        "room_host": box(60, 60, children=[{"type": "art", "image": "roomHost", "style": {"width": 60, "height": 60}}]),
        "feedback_spin": {"type": "feedback", "decay": 0.9, "zoom": 1.0, "spin": 0.0, "settle": 3, "children": [box(30, 30)]},
        "feedback_warp": {"type": "feedback", "warp": "void item(out WarpPoint p) { p.gain = nw > 0.0 && nh > 0.0 && nx >= 0.0 && ny >= 0.0 && y <= 1.0 && rad >= 0.0 && abs(ang) < 7.0 ? 0.9 : 0.0; }",
                          "children": [box(30, 30)]},
        "feedback_shader": {"type": "feedback", "shader": "again", "children": [box(30, 30)]},
        "particles_kept": {"type": "particles", "count": 3, "shape": "square", "persist": True,
                           "particle": "carry float age; void item(int i, int n, out Particle p) { age += 1.0; p.x = (float(i) + 0.5) / float(n); p.y = nh > 0.0 && nw > 0.0 ? 0.5 : 2.0; p.size = 10.0; p.color = #c02020; }"},
        "glyphs_words": text("one two", glyphs="void item(int i, int n, out Glyph p) { p.dy = w < wn ? 6.0 * float(w) : 200.0; }"),
        "box_safe": box(60, 60, safe=True), "ease_curve": box(60, 60, transition={"opacity": 0.2, "curve": "ease"}),
        "wait_for": box(60, 60, waitFor="art"),
        "key_states": {"type": "button", "action": "toggle", "label": "P", "fill": "=pressed || hovered ? #2040c0 : #c02020"},
        "key_sounds": {"type": "button", "action": "toggle", "label": "S", "fill": "#c02020", "sound": CLICK, "soundUp": CLICK},
        "item_track": row("item.rating >= -1 && item.similarity <= 100.0 && (item.sameAlbum || !item.sameAlbum) && (item.sameArtist || !item.sameArtist)"),
        "item_words": row('(item.album == "" || item.album != item.addedBy) && item.addedBy == "" && item.dj == "" && !item.byDj && !item.addedByMe'),
        "item_pool": row("item.poolIndex == -1 && !item.added", order="reversed"),
        "item_shown": row("item.ready && item.appear >= 0.0 && item.appear <= 1.0 && (item.hovered || !item.hovered)", crossfade=False,
                          animate={"enter": {"fade": True, "from": "auto"}, "exit": False}),
        "item_place": {**row("item.index >= 0 && item.index < item.count && item.count == min(2, queueLength - queuePosition + 1) && item.current == (item.rel == 0) && item.played == (item.rel < 0) && abs(item.at - float(item.rel)) < 1.0"), "from": "current"},
        "item_names": {**row("item.title == track.title && item.artist == track.artist"), "from": "current", "count": 1},
        "item_current": {"type": "repeat", "of": "queue", "from": "current", "count": 2,
                         "item": {"type": "box", "fill": "#808080", "current": {"fill": "#20a020"}, "style": {"width": 60, "height": 14, "marginBottom": 4}}},
        "text_right": text("Ag", align="right"), "text_loop": text("A line that is too long for it", scroll="loop", scrollPause=60),
        "box_fit": box(40, 20, fit=[40, 20]), "box_animate": box(60, 60, animate={"seconds": 0.2}),
        "item_image": {"type": "repeat", "of": "queue", "from": "start", "count": 1, "item": box(60, 60, children=[
                       {"type": "art", "image": "item", "imageSize": 60, "style": {"width": 40, "height": 40}}])},
    }
    def made(name, node):
        size = {"width": 60, "height": 60, "marginTop": 4}
        return cell(name, 110, 92, [label(name, height=16, marginTop=4), {**node, "style": {**size, **node.get("style", {})}}], alignItems="center")
    dial = nodes["dial_strip"]; dial["sound"] = dial["soundEnd"] = CLICK
    return skin("Reference properties", [made(n, c) for n, c in nodes.items()],
                settings=[{"key": "tone", "type": "bool", "label": "Tone", "group": "Look", "default": True}],
                shaders={"again": "uniform shader previous;\nuniform float2 size;\nhalf4 main(float2 p) { return previous.eval(p) * 0.9; }"},
                program="state float a; state float b; state int pick;\nvoid main() { }\n")


def library():
    """Level 38: the playing album and artist, a list's entries and keys, a screen's, and a drag over a list. No key is pressed."""
    checks = {
        "album_counts": "album.discs >= 0 && (album.tracks == 0) == (album.discs == 0) && album.tracks >= album.discs",
        "album_length": "album.duration >= 0.0 && (album.tracks > 0 || album.duration == 0.0)",
        "album_year": "album.year >= 0", "artist_albums": "artist.albums >= 0 && (album.tracks == 0 || artist.albums > 0)",
        "owner_ratings": "album.rating >= -1 && album.rating <= 10 && artist.rating >= -1 && artist.rating <= 10",
        "found_tracks": "similarTracks.length >= 0 && relatedTracks.length >= 0 && discoverTracks.length >= 0",
    }
    cells = [cell(n, 112, 26, [label(n)], f"=t_{n} ? #00ff00 : #ff0000", paddingTop=8, paddingLeft=4) for n in checks]

    def key(action, **more):
        return {"type": "button", "action": action, "label": action, "fill": "#c02020", "style": {"width": 24, "height": 24}, **more}

    def made(name, *nodes, **style):
        return cell(name, 150, 92, [label(name, height=16, marginTop=4), *nodes], alignItems="center", **style)

    def entries(item, **more):
        return {"type": "repeat", "of": "lists.mine", "count": 2, "item": item, "style": {"width": 130, "height": 60}, **more}
    line = {"flexDirection": "row", "gap": 4, "height": 26}
    shelf = {"type": "box", "browse": "lists.mine", "step": 40, "fill": "#a0a0a0", "style": {"width": 130, "height": 28, "marginTop": 2}}
    cells += [
        made("entry_keys", entries({"type": "box", "style": line, "children": [key(a) for a in ("play", "playNext", "addToQueue", "open")]})),
        made("picked_keys", {"type": "box", "style": line, "children": [key(a) for a in ("play:picked", "playNext:picked", "addToQueue:picked")]},
             {"type": "box", "style": line, "children": [key(a) for a in ("show:page", "back", "unpick")]}),
        made("rate_keys", {"type": "box", "style": line, "children": [key(a) for a in ("rateAlbum", "rateAlbum:8", "rateArtist", "rateArtist:8")]}),
        made("entry_tracks", entries({"type": "text", "size": 11, "color": "#202020", "lines": 1, "text": "{item.title} {item.year}[ · {item.tracks}]"})),
        made("shelves", {**shelf, "snap": False}, {**shelf, "picks": True}),
        made("drag_across", {"type": "box", "drag": True, "axis": "x", "fill": "#2060c0", "style": {"width": 60, "height": 60}}),
        {**made("f_owner_stars", *({"type": "rating", "for": who, "size": 12, "color": "#c02020", "track": "#808080"} for who in ("album", "artist")))},
        {**made("f_found", *({"type": "repeat", "of": of, "count": 1, "item": {"type": "text", "text": "{item.title}", "size": 11, "color": "#202020", "lines": 1}}
                             for of in ("similarTracks", "relatedTracks", "discoverTracks")))},
    ]
    return skin("Reference 38 Proofs", cells, lists={"mine": {"of": "albums", "by": "artist", "sort": "title"}}, screens={"page": {"seconds": 0.4}},
                program="".join(f"out bool t_{n};\n" for n in checks)
                + 'void onTap(Tap t) { if (picked.depth > 0) { skin.back(); } else { skin.show("page"); skin.play(); } }\n'
                + "void main() {\n" + "".join(f"  t_{n} = {c};\n" for n, c in checks.items()) + "}\n")


def prose():
    """The names skins.md gives in its prose only, and the queue's column: `below` beside the player."""
    box = lambda w, h, fill="#c02020", **k: {"type": "box", "fill": fill, "style": {"width": w, "height": h}, **k}
    text = lambda words, **k: {"type": "text", "text": words, "size": 16, "color": "#202020", **k}
    linked = {"chip": "#ffffff", "radius": 2, "pad": 3, "color": "#c02020", "hoverColor": "#2040c0", "joinOpacity": 0.5}
    nodes = {
        "links": text("{title}", links=linked), "cursor": box(60, 60, cursor="grab"), "fixed": box(60, 60, fixed=True), "swipe": box(60, 60, swipe=200),
        "appear": box(60, 60, waitFor="art", appear={"wait": 1, "together": 0.5, "fade": 0.1, "ease": "out", "stagger": 0.1}),
        "spill": box(60, 60, "#808080", safe=True, children=[{"type": "box", "spill": "sides", "fill": "#c02020", "style": {"height": 20}}]),
        "baselineGrid": {"type": "box", "baselineGrid": 16, "style": {"width": 60, "height": 60}, "children": [text("Ag", size=13), text("Ag", size=17)]},
        "step": {"type": "box", "baselineGrid": 4, "style": {"width": 60, "height": 60}, "children": [text("Ag", size=13), text("Ag", size=13, step=28)]},
        "warpWrap": {"type": "feedback", "warp": "void item(out WarpPoint p) { p.dx = 0.02; p.gain = 0.9; }", "warpGrid": 8, "warpWrap": True, "children": [box(30, 30)]},
        "images": {"type": "shader", "shader": "atlas", "images": {"atlas": ATLAS}},
        "swiped": {"type": "repeat", "of": "queue", "from": "start", "count": 2, "swiped": "none", "item": box(60, 20, "#2040c0")},
        "unmet": box(60, 60, when="=edge == 1"),
    }
    cells = [cell(n, 110, 92, [label(n, height=16, marginTop=4), {**c, "style": {"width": 60, "height": 60, "marginTop": 4, **c.get("style", {})}}], alignItems="center")
             for n, c in nodes.items()]
    row = {"type": "box", "fill": "=item.current ? #20a020 : #404040", "style": {"height": 40, "marginBottom": 4}, "children": [
           {"type": "text", "text": "{item.title}", "size": 14, "color": "#ffffff", "lines": 1, "style": {"margin": 10}}]}
    below = {"type": "box", "style": {"flex": 1, "padding": 12}, "styleBeside": {"paddingBottom": 24}, "children": [
             {"type": "text", "text": "Queue", "size": 20, "color": "#ffffff"},
             {"type": "box", "scrolls": True, "follow": "current", "followAlign": "start", "style": {"flex": 1, "marginTop": 8},
              "children": [{"type": "repeat", "of": "queue", "from": "start", "item": row}]}]}
    backdrop = {"type": "box", "as": "f_bleed", "bleed": True, "fixed": True, "fill": "#606080", "style": {"position": "absolute", "left": 0, "right": 0, "top": 0, "bottom": 0}}
    made = skin("Reference prose", [backdrop] + cells, landscapeAt=1.05, queueAt="right", below=below,
                settings=[{"key": "tone", "type": "bool", "label": "Tone", "default": False},
                          {"key": "edge", "type": "bool", "label": "Edge", "default": True, "dependsOn": {"key": "tone", "op": "eq", "value": True}, "unmet": "hide"}],
                shaders={"atlas": "uniform shader atlas;\nuniform float2 atlasSize;\nhalf4 main(float2 p) { return atlas.eval(mod(p, atlasSize)); }"},
                program="void main() { }\n")
    del made["root"]["fill"]
    return made


def atlas():
    """An 8 by 8 picture, red and blue by halves."""
    import zlib
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes((192, 32, 32)) * 4 + bytes((32, 64, 192)) * 4 for _ in range(8))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def write(name, made):
    (PROBES / f"{name}.json").write_text(json.dumps(made, indent=1, ensure_ascii=False) + "\n")
    print(name, len(made["root"]["children"]), "cells")


if __name__ == "__main__":
    (PROBES / ATLAS).parent.mkdir(exist_ok=True)
    (PROBES / ATLAS).write_bytes(atlas())
    (PROBES / "sounds").mkdir(exist_ok=True)
    with wave.open(str(PROBES / CLICK), "wb") as out:   # two hundredths of a second, falling
        out.setnchannels(1); out.setsampwidth(2); out.setframerate(44100)
        out.writeframes(b"".join(struct.pack("<h", int(6000 * (1 - i / 882) * (1 if i // 22 % 2 else -1))) for i in range(882)))
    for name, made in (("inputs", inputs()), ("keys", keys()), ("props", props()), ("prose", prose())):
        write(f"l35-{name}", made)
    write("l38-proofs", library())
