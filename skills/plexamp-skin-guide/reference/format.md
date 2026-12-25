# The Plexamp skin format

What a Plexamp skin is, as NullPlayer reads it. The format's owner documents it in full; this file
does not restate that. It says where the authority is, what the corpus actually uses, and what the
documents leave to be decoded.

## Authority

| Document | URL | Local copy |
|---|---|---|
| The format, one file | https://caldera.homes/music/skins/docs/skins.md | `~/Library/Application Support/NullPlayer/PlexampSkinGallery/docs/skins.md` |
| The skin language | https://caldera.homes/music/skins/docs/language.md | `…/docs/language.md` |
| Cost and upgrading | https://caldera.homes/music/skins/docs/upgrading.md | `…/docs/upgrading.md` |
| What each engine level added | https://caldera.homes/music/skins/docs/changes.md | `…/docs/changes.md` |
| Icon names and shapes | https://caldera.homes/music/skins/docs/icons.json | fetched at run time, never bundled |
| The bundled skins | https://caldera.homes/music/skins/docs/demos/index.json | the corpus, `harness.md` |

Read the spec, not the engine: never decompile or run Plexamp's or the site's engine
(`docs/plexamp/phase-0-decision-record.md`). Re-fetch the copies when `changes.md` moves past the
target level (35).

## Containers

| Form | What it is |
|---|---|
| `skin.json` | the whole skin, shaders inline: every bundled demo |
| `<name>.plexampskin` | a zip of the folder below; both corpus downloads hold only `skin.json` and `preview.jpg` |
| a folder | `skin.json`, `shaders/<name>.sksl` (an inline shader wins), `pictures/`, `sounds/`, `fonts/`, `preview.png` |

The preview (`.png` or `.jpg`) is never read by the engine. A downloaded skin carries a `published`
block (`skin`, `version`, `requires`: the lowest engine level it needs, `url`, `feed`); the bundled
demos carry none.

## How a skin is built

| Layer | Spec section | NullPlayer component |
|---|---|---|
| node tree: `root`, `landscape`, `below`; `parts`/`use`/`with`, `styles`, `hovered`/`current`/`landscape`/`buffering` blocks | skins.md § *Parts, blocks and styles* | `PlexampSkinExpansion` |
| layout: `style` is Yoga, plus `contain`, `safe`, `spill`, `step`, `baselineGrid`, `cap` sizes | skins.md § *Every node* | `PlexampSkinLayout` over `CYoga` |
| `program`, `library`, node `"=…"` expressions, item programs | language.md | `PlexampSkinLanguage` (parser), `PlexampSkinInterpreter` |
| shaders: Skia runtime-effect SkSL, `half4 main(float2 p)` | skins.md § shaders | `PlexampShaderTranslator` → Metal |
| inputs: the player, the music, the queue, the window | language.md § *Inputs* | `PlexampSkinInputs` |

## Decoded: what the documents leave out

- **Shaders are Skia runtime effects.** `p` is the node's local point, in points from its top left,
  y down; `resolution` is the node's size in points. The returned `half4` is premultiplied, and
  `image.eval(p)` returns premultiplied colour (`mirror` multiplies the whole sample by a strength).
  Evidence: `ipod-nano-4th-generation` `shaders.wheel` returns `half4(c*a, a)`.
- **A colour uniform** (`float3`/`float4`) takes a program `color` as 0–1 channels: `metal` in
  `alloy` is `out color metal` (`#079de8`).
- **`requires`** in `published` is the engine level; the nano needs 34 (`volumeControl`).

## What the corpus uses

Measured over the 47 corpus skins with the census in `harness.md`. Every skin is in the skin language;
none uses `frame` statements.

| Node | Skins | Node | Skins |
|---|---|---|---|
| `box`, `text`, `button` | 47 | `particles` | 18 |
| `art`, `shader`, `repeat`, `path` | 46 | `feedback` | 18 |
| `icon` | 45 | `post` | 12 |
| `rating` | 43 | `seekprint` | 7 |
| `volume` | 42 | `dial` | 4 |
| `seek` | 38 | `spinner` | 1 |

No corpus skin uses `spectrum`, `widget`, sounds, or `frame`. Fonts by skins: `inter` 29, `mono` 9,
`pixel` 5, `serif` 4, `italic` 4, `display`, `marker`, `heavy`, `typewriter`, `chicago` 2 each, `groovy`
and `system` 1, and own `.ttf` faces 2. Icons: 25 names, most `source`, `more` (41), `next`, `previous`
(40), `play`, `pause` (39), `pq` (35); an `icon` may also be raw SVG path data. Actions: `toggle`,
`next`, `prev` (47), `play`, `menu` (46), `signalPath` (43), `cast` (41), `queue` (40), `speakers`
(39), `repeat`, `shuffle` (30), `close` (29), then `rate`, `rate:<n>`, `showAlbum`, `showArtist`,
`mute`, `dj`, `eq`, `flip:`, `cycle:`.

## Feedback, warp and blur as drawn here

`PlexampRenderer+Effects.swift`. Each `feedback` node keeps its last frame (its result with its
children drawn over it) at its `density` in the renderer's `PlexampEffectsStore`, by tree node and
queue entry; a resize or a skin switch starts it afresh. `decay`, `zoom` (about the centre) and `spin`
(turns) are per frame at 60 fps on the skin's clock (`dt`), so a trail holds still while paused. A
`shader` gets it as `previous`, run `iterations` times; a `warp` runs `item()` at each grid point on
the CPU and moves the frame by the grid, bilinearly, in an engine shader written in the skin language.
`blur` is a Gaussian of that many points' standard deviation over the node and its children, padded
three deviations; `backdropBlur` blurs the drawing under the node and draws it inside its shape.
Not done: `settle`, `persist` on a feedback node (read as nothing).
