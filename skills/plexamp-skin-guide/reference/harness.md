# Plexamp skins harness

The only place a Plexamp probe flag, corpus command or oracle step is documented.

## The corpus

Outside the repo, never committed. `PlexampSkins` holds the skins (bundled demos as `<name>.json`,
gallery downloads as `.plexampskin`); `PlexampSkinGallery` holds the site's preview pictures, the
demo index and copies of the spec.

1. Count what is there; print the count, never assert one.

```bash
find "$HOME/Library/Application Support/NullPlayer/PlexampSkins" -maxdepth 1 -type f \( -iname '*.json' -o -iname '*.plexampskin' \) | wc -l
```

Confirm it took: a number (47 on 2026-12-25: 45 demos, `ipod-nano-4th-generation`, `gba-sp`).

2. Refresh the bundled demos from the site's index (the gallery skins come from the user).

```bash
C="$HOME/Library/Application Support/NullPlayer/PlexampSkins"; G="$HOME/Library/Application Support/NullPlayer/PlexampSkinGallery"
curl -sSL -o "$G/index.json" https://caldera.homes/music/skins/docs/demos/index.json
python3 -I -c 'import json,sys; [print(s["source"]) for s in json.load(open(sys.argv[1]))["skins"]]' "$G/index.json" \
  | while read u; do curl -sSL -o "$C/$(basename "$u")" "$u"; done
```

Confirm it took: the count in step 1 again, and no file under 1 KB (`find "$C" -size -1k`).

## The render sweep

Every corpus skin drawn portrait (390×844) and landscape (844×390) at 2x with `PlexampFixture`'s
track, cover and queue, one PNG each. It draws two frames a size: the first publishes the `as`
nodes' geometry the second reads. It raises no event and drives no control: it proves the default state only.

1. Run it, naming where the pictures go.

```bash
PLEXAMP_RENDER_OUT=/tmp/plexamp-sweep swift test --filter PlexampRenderSweepTests 2>&1 | grep PLEXAMP_RENDER
```

Confirm it took: `PLEXAMP_RENDER skins=<n> out=… failures=0`, and `<n>` × 2 PNGs in the folder.

   `PLEXAMP_RENDER_SKINS` (comma-separated names) limits it to those skins; `PLEXAMP_RENDER_FRAMES`
   draws that many frames a size (2 by default), the clock moving a 60th of a second each, so a
   `feedback` trail builds up. The feedback and frosted-glass skins at 30 frames take 150 s:

```bash
PLEXAMP_RENDER_OUT=/tmp/plexamp-sweep-feedback PLEXAMP_RENDER_FRAMES=30 PLEXAMP_RENDER_SKINS=amp,apollonian,bloom,canon,datamosh,delay,dusk,hud,kaleido,liquid,marble,morphogen,phonautograph,phosphor,rose,scope,trinitron,washi,glass,rain swift test --filter PlexampRenderSweepTests 2>&1 | grep PLEXAMP_RENDER
```

   Confirm it took: `PLEXAMP_RENDER skins=20 … failures=0`. Marble's marbling moves only for 2 s
   after a track change, and the fixture's track changed 12 s before, so it stays blank here.

2. Pair each render with the site's preview picture, eight pairs a sheet (ImageMagick's `montage`).

```bash
R=/tmp/plexamp-sweep; G="$HOME/Library/Application Support/NullPlayer/PlexampSkinGallery"; S=/tmp/plexamp-sheets; mkdir -p $S
files=(); for f in "$G"/*.jpg; do n=$(basename "$f" .jpg); [ -f "$R/$n-portrait.png" ] && files+=("$f" "$R/$n-portrait.png"); done
k=0; while [ $k -lt ${#files[@]} ]; do montage "${files[@]:$k:16}" -tile 8x -geometry 180x390+4+4 -background '#444' $S/sheet$((k/16)).png; k=$((k+16)); done
```

Confirm it took: `sheet0.png`… in `$S`, each a row of gallery/render pairs. The gallery pictures
show other tracks than the fixture's: compare structure and colour, not words.

## The other gates

| Test | What it proves |
|---|---|
| `PlexampCorpusParseTests` | every program, shader, item program and node expression parses |
| `PlexampSkinLanguageTests` | the language's semantics, and every corpus program compiles |
| `PlexampCorpusLoadTests` | every skin loads and expands both orientations; every node expression compiles |
| `PlexampShaderTests` | every corpus shader translates to Metal and compiles; a shader draws its pixels |
