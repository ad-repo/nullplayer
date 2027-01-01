# Plexamp Skins Phase 0 decision record

**Status:** draft 2026-12-25; the three product choices below are the user's (2026-12-25).
**Implementation branch:** `feat/plexamp-skins`
**Implementation base:** `35099aef` (`origin/main`)
**Product exposure:** every build since 2026-12-27, on the user's sign-off; DEBUG builds only before that.
An edition may still refuse it (`AppCapabilities.supports`).

Plexamp skins (`.plexampskin` bundles and bare `skin.json` files: the Caldera skin format, `"format": 0`)
are the eighth skin family. The format is `skills/plexamp-skin-guide/reference/format.md`; the ranked
work is `tasks/PLEXAMP_TASKS.md`.

## Decisions

- **A clean-room engine from the published spec, with a running oracle.** The format is documented in
  full by its owner for skin authors (`reference/format.md` § *Authority*). The engine is written from
  those documents and the skins' own files. Plexamp, its Caldera engine, `canvaskit.wasm` and the engine
  `skin-lint.mjs` fetches are never decompiled, disassembled, read or bundled, and never run inside
  NullPlayer. Plexamp desktop is the oracle, as a black box driven through its debug server
  (`reference/harness.md`): a diff against its screenshot is a defect, as with Sonique under Wine.
- **The target is engine level 41** (engine 0.41.0, Plexamp 5.1.0-beta.6, 2026-12-30; level 35 until 2027-01-01). A skin that
  needs a later level loads with a warning naming the level, and draws what the engine knows.
- **Icons are fetched, never bundled** (the user, 2026-12-25). An `icon` node's shapes come from the
  site's published `icons.json`, downloaded once on first need and cached in Application Support. Until
  it is in, or offline with no cache, an icon draws nothing and the load logs `PLX0301` once.
- **The built-in faces are bundled** (the user, 2026-12-25): the open-licensed fonts the spec names
  (Inter, Instrument Serif, UnifrakturMaguntia, Shrikhand, Special Elite, Bowlby One, Permanent Marker,
  ChiKareGo2, a mono and a pixel face), each with its licence in `docs/third-party-notices.md`.
- **Layout is Yoga**, the engine the spec names for `style`, vendored (MIT) as its own target.
- **Shaders run on Metal; the compositor is Core Graphics.** A skin's SkSL shaders are translated to
  Metal Shading Language from the same parser the skin language uses, and render into shared-storage
  textures the compositor draws as images. Boxes, art, text (Core Text), paths, shadows, clips and
  every blend mode the spec lists are Core Graphics's own. Frame cost is measured in Phase 2 before
  anything moves to the GPU. Measured (2026-12-25), the GPU takes what Core Graphics was slow at and
  nothing else: low-density shader output and wide blurs are stretched onto the device's pixels there,
  the 3D turn is warped there, and a shadowed group's shadow is cast once and kept while the group looks
  the same. A layer list composited in one Metal pass was not needed: Glass and Flow draw in 13 and
  15 ms a frame in a live 960×640 Retina window. At full screen
  (2026-12-29, issue 1342) the compositor stayed Core Graphics too: pooled memory and blends spread over the cores
  brought the heaviest skin, Crossbar, to 60 fps on an M5. The window draws its frames on a thread of its own and
  shows them as sRGB-tagged IOSurfaces, so the main thread only sets inputs and shows pictures
  (`PlexampSkinMainView`). While a frame is drawn the stage and the skin's variables are that thread's: the main
  thread reads the last frame's snapshot (`PlexampFrameSnapshot`) and leaves its changes for the frame to be in.
- **One resizable window is the player.** The skin's tree fills it and is laid out for its size
  (`scale`, `landscape`, `landscapeAt`). The `below` tree is the skin's queue, scrolled up into inside the
  same window as in Plexamp. It holds only the tracks round the playing one, so the playlist toggle opens
  NullPlayer's playlist window, which holds them all.
- **A skin's window can take a shape** (the user, 2026-12-30), one for all skins or each its own; Boxed is the default. The two
  decisions above hold for Boxed, which stays byte-identical, so comparisons with Plexamp desktop stay valid. In a
  shape the window is clear and borderless, the player keeps its place and size inside it, and Core Graphics still
  draws the skin, in planes that Metal puts on the shape's meshes (`plexamp-skin-guide/reference/shapes.md`).
- **No new player behaviour for a skin.** Every action maps to an existing NullPlayer action; an
  action NullPlayer lacks (`dj`, `room`, `speakers` without Sonos) is hidden through its
  `…Control` input set to 2, as the spec lets a host do.
- **The loading limits below are locked**, and never relaxed to make one skin load.

## Loading limits

| Code | Limit |
|---|---|
| `PLX0001` | archive at most 32 MiB, 256 entries, inflated at most 64 MiB, ratio per entry at most 100 |
| `PLX0002` | `skin.json` at most 4 MiB, valid JSON, an object with `root` |
| `PLX0003` | a node tree after parts are placed: at most 20,000 nodes, parts and named styles nested at most 32 deep |
| `PLX0004` | program, library, each shader: at most 512 KiB of source; a loop at most 4,096 turns (the spec's); an expression at most 256 deep; an array uniform 1 to 4,096 long |
| `PLX0005` | a picture at most 16 megapixels; a font at most 1 MiB (the spec's); a sound at most 1 MiB |
| `PLX0006` | a path into the package stays inside it (no `..`, no absolute path, no link) |
| `PLX0007` | not a limit: the skin failed, and was published for a later engine level than `PlexampSkin.engineLevel` |

A frame's program, expressions and item programs together take at most 60 million operations (`PlexampLimits`), and
a function calling itself stops short of the thread's stack: past either, that frame is cut short and logged once,
and a skin that spends them all has 500,000 a frame from then on.

A shader that does not translate, or a program that does not compile, fails the load naming line and
column, as the spec's engine refuses it. A missing picture, font or sound degrades with a warning.

## Phases

| Phase | Exit |
|---|---|
| 0 | this record, the skill, the backlog, the corpus folder |
| 1 | every corpus skin loads, compiles, lays out and renders headless to PNG at 390×844 and 844×390 |
| 2 | the mode in the app: Skins menu, import, persistence, live inputs, keys, seek, volume, the queue |
| 3 | particles, feedback, post, seekprint, dial, drag, swipe, transitions, `animate`, text scroll, glyphs |
| 4 | oracle comparison of every corpus skin's default state; the debug gate removed with the user's sign-off (removed 2026-12-27; the comparison's open rows are P30 and P31) |

## Provenance

| Item | Value |
|---|---|
| Format authority | https://caldera.homes/music/skins/docs (`skins.md`, `language.md`, `upgrading.md`, `changes.md`), copies kept outside the repo |
| Corpus | the 45 bundled demos at `/music/skins/docs/demos/<name>.json`, and gallery skins as `.plexampskin` |
| Oracle | Plexamp desktop beta, its debug server on port 32500 |
| Code | written from scratch; Yoga vendored (MIT) |
