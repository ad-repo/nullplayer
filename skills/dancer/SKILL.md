---
name: dancer
description: The Dancer, a 3D figure that dances to the music over the visualizations (a port of MilkDrop 3.0.S's dancing figure). The complete user guide (where it appears, every menu option, D / shift-D keys, dance styles and modes, characters - built in, Rocketbox downloads, your own models, removing them - troubleshooting) and the implementation (saved settings, key files, credits and licence limits, adding AIST++ dances, debugging the beat).
---

# Dancer

A 3D figure that dances to whatever is playing, drawn on top of the visualizations. It's off until the
user turns it on. It's a port of the dancing figure in MilkDrop 3.0.S (MilkDrop3-SURI, by SaarSin,
BSD-3), done with its author's permission.

The app listens to the music, finds the beat, and has the figure move in time. There is one dancer for
the whole app: every window that shows it shows the same figure doing the same dance on the same beat.

The first half of this skill is the **user guide**: everything a user can see and do, written to be the
source of the user-facing how-to. The second half is the implementation.

# User guide

## Getting started

1. Play some music.
2. Open **Windows ▸ Visualizations**. Any visualization engine will do.
3. Right-click the visualization and choose **Dancer ▸ Show Dancer**.

A white female figure appears and, after a few seconds, starts dancing to the beat. The pause is the
app finding the beat. When nothing is playing, she stands and idles.

## Where the dancer appears

Over any visualization engine (ProjectM/MilkDrop, Goom, Geiss, Tripex, AVS and the rest):

| Place | Dancer | D / ⇧D keys |
|---|---|---|
| The **Visualizations** window, in every skin mode, windowed or full screen (F) | Yes | Yes |
| A Winamp Modern (`.wal`) skin's own visualization window | Yes | Yes |
| The **Viz Cube** (Windows ▸ Viz Cube): every face shows the same dancer, in step | Yes | Yes, on the front face |
| cPro-Cube's **Zen Mode** backdrop | Yes | Yes |
| The visualization box inside a Windows Media Player (`.wmz`) skin, and Sonique's visual screen | Yes, while the box shows a visualization engine (not Cava, Bars, Spikes, Ambience or vis_classic): right-click the box | No: use the menu. These boxes sit inside the skin, whose own keys come first. |

It does not appear in the small built-in visualizations of the Classic and Original main windows, the
Spectrum Analyzer, Cava, PeppyMeter or the other meter windows.

## The Dancer menu

Right-click the visualization ▸ **Dancer**. Every choice is remembered between launches.

| Item | What it does | Default |
|---|---|---|
| **Show Dancer** | Turns the dancer on or off. | Off |
| **Blend into Visualization** | On: the figure takes its color and light from the visualization behind it, with a bright rim, and a little of the picture shows through. Off: the figure is drawn solid on top. | On |
| **Character ▸** | Who dances. See *Characters* below. | Female Adult 01 |
| **Style ▸** | The kind of dancing. See *Dance styles* below. | Auto |
| **Dance Mode ▸ Flow / Classic** | How the dance is built. See *Dance modes* below. | Flow |
| **Color ▸ White / Black / Model's Own** | **White** paints the whole figure white, like a mannequin; **Black** makes a dark silhouette; **Model's Own** shows the character's real skin, hair and clothes. With Blend on, the color still takes its tint from the visualization. | White |

**Back to the defaults:** **Reset Visualizations Window** (right-click menu ▸ Visualizations) or
**Visuals ▸ Reset All Visualization Preferences…** in the menu bar puts every Dancer choice back to
its default, along with the rest of the visualization settings. Characters you've added or downloaded
stay.

## Keys

Click the visualization first so it has the keyboard, and have the dancer shown.

| Key | Does |
|---|---|
| **D** | Next dance style |
| **⇧D** | Previous dance style |

Auto comes first, the order is the Style menu's, and it wraps around at both ends. The style's name
(for example "Dance: AIST Krump") shows in the lower-left corner of the visualization for a moment.
While the dancer is hidden, D does nothing.

The visualization's own keys still work alongside: ←/→ change the preset, ↑/↓ the engine, F full
screen and so on.

## Dance styles

**Auto** (the default) picks the style for you, from the song's tempo and energy, and changes it as the
music changes. Choosing any other style locks the dancer to it until you choose Auto again.

| Style | What it is |
|---|---|
| House, Deep House, Hip-Hop, Chillout, Trance | Built from moves on the beat; in Flow mode they play smooth recorded dances (see below) |
| Core | Simple, general moves on the beat |
| AIST Pop, AIST House | Recorded from professional dancers (AIST++ dataset) |
| AIST Pop 2, AIST House 2, AIST Krump, AIST LA Hip-Hop, AIST Middle Hip-Hop, AIST Waacking | More recorded dances from the same dataset |

Every style has a tempo range. Its moves are played at the song's tempo, fitted into that range, so a
song far outside a style's range makes it look rushed or slow. Auto avoids that by choosing styles
whose range fits.

## Dance modes

- **Flow** (the default): smooth, continuous dances recorded from real dancers (six Rokoko dances), cut
  into pieces and joined so they flow into each other. With **Auto**, the dancer walks through these
  recordings, choosing pieces near the song's tempo and energy. With a style picked, House, Deep House,
  Hip-Hop, Chillout and Trance play their own recordings. The others (Core and every AIST style) have
  none, so they play their own moves even in Flow.
- **Classic**: the dance is built from short moves (head nods, steps, arm waves, the AIST recordings'
  8-count loops) that land on the beat. Auto picks among all styles by tempo.

So to see the AIST dances, pick them from **Style** or step to them with **D**. Auto in Flow mode
plays the Rokoko recordings.

## Characters

**Dancer ▸ Character** lists every character, grouped into submenus by their first word, with the
current one checked.

### Built in

| Character | What it is |
|---|---|
| **Rocketbox Female Adult 01** (the default) | A realistic woman (Microsoft Rocketbox) |
| **Rocketbox Male Adult 01** | A realistic man (Microsoft Rocketbox) |
| **Minion** | A cartoon skeleton (KayKit) |

### Download more: Rocketbox Characters

**Dancer ▸ Character ▸ Rocketbox Characters** lists 115 free avatars from Microsoft's Rocketbox
library (MIT licence), grouped by their first word: Male (23), Female (21), Business (11), Fire (10),
Construction (9), Police (8), Military (8), Medical (8), Sports (6), Pilot (5), Security (2), Wood, Gardener,
Delivery and Chef.

- **Picking one downloads it from Microsoft's GitHub and switches to it.** That's about 40 MB to fetch,
  which the app converts to a 1–2 MB character. It needs an internet connection.
- While it downloads, the menu shows it as "(downloading…)" and greyed out.
- Once it's on disk, it shows checked in this submenu and appears in the main Character list, under
  "Rocketbox".

### Add your own: Add Character…

**Dancer ▸ Character ▸ Add Character…** takes a rigged 3D character as an **.fbx** or **.glb** file.
The app converts it, adds it to the Character list under the file's name, and switches to it.

What makes a model dance well:

- **It needs a skeleton (a rig).** A model without one is refused: "the model has no skin: it needs a
  skeleton to dance".
- **Mixamo and 3ds Max Biped skeletons work fully.** Rocketbox avatars use Biped. The app recognizes
  both, maps the bones to the dance automatically, and lowers the arms from a T-pose or A-pose.
- **Any other skeleton** is still added, with a warning: "the skeleton is not a Biped (Rocketbox) or
  Mixamo rig: few dance moves will fit it". The figure will move only partly.
- **FBX:** textures inside the file are used. Textures it only refers to are looked for at the path it
  names, then in a `Textures` folder beside the file, then beside the file. A missing texture leaves
  that part a plain color.
- **GLB:** it must hold one mesh and face forward. If it faces another way, the app asks for it to be
  re-exported facing forward, or as FBX.

**The easy route for any character:** upload it to Mixamo (mixamo.com, free with an Adobe account),
which rigs it automatically, then download it as FBX and add it.

### Where characters live, and removing one

- **Downloaded and added characters** go in
  `~/Library/Application Support/NullPlayer/Dancer/models/`, one folder per character.
- **To remove one,** quit the app and delete its folder; there's no Remove item in the menu. If the
  removed character was the one in use, the dancer goes back to the default (Female Adult 01).
- To keep one for later, move its folder somewhere else, and move it back to restore it.
- A folder there with the same name as a built-in character replaces the built-in one.
- The built-in characters are inside the app and can't be removed.

## Troubleshooting

| What you see | Why, and what to do |
|---|---|
| The figure stands still | Nothing is playing, or the music just started: the app takes a few seconds to find the beat. |
| No Dancer item in the menu | You're in a view that doesn't host it (see *Where the dancer appears*). In a `.wmz` or Sonique skin's box, switch the box to a visualization engine first. |
| D does nothing | Click the visualization first; the dancer must be shown. In a `.wmz` or Sonique skin's box, use the menu. |
| An alert says the character couldn't be loaded, and the dancer turned off | The character's files are damaged or unusable. Pick another character, then turn **Show Dancer** back on. |
| An added character barely moves, or moves oddly | Its skeleton isn't Mixamo or Biped. Re-rig it on Mixamo. |
| A Rocketbox download fails | No internet, or GitHub was unreachable; try again. |
| The dance looks too fast or too slow | The song is far outside the style's tempo range; try Auto or another style. |

# Implementation

## Defaults in code

- **Character:** `rocketbox-female-adult-01`. This lives in one place, `DancerSession.defaultCharacter`.
  When the saved character's folder is gone (a removed character), `load()` dances the default instead.
  It always hands the C core a folder that exists, so SURI's own fallback (`kDefaultFigureCharacter`,
  left as upstream's `"skeleton"`) never runs. Don't change the default there.
- **Color:** White. **Blend:** on. **Dance Mode:** Flow. **Style:** Auto.

## Keys in code

`DancerSession.handleKey(_:in:)` (`DancerMenu.swift`) handles D (key code 2) without ⌘, ⌃ or ⌥. Every view that takes
visualization keys asks it first:
- `ProjectMView` (Classic's Visualizations window);
- `ModernProjectMView`;
- `WinampModernVisualizationSurfaceView` (a `.wal` skin's visualization window, the Viz Cube's faces,
  and the Zen Mode backdrop).

It answers false while the dancer is hidden or for any other key, so the view's own keys still run.
`SkinEffectsSurfaceView` (`.wmz` `<EFFECTS>` and Sonique) deliberately doesn't ask: it takes only
⌘-keys, because the skin's plain keys come first. The name flash is a transient `NSTextField` added to
the view.

## Character folders

A character is a folder named after it, holding `<name>.glb` (one skinned mesh) and, for a rig the
converter knows, `<name>.dance.json` (which bones are the dance's joints, and the neutral pose).
`DancerCharacters` looks in two places, the user's first:

- **Bundled:** `Sources/NullPlayer/Resources/Dancer/models/`: `minion`, `rocketbox-female-adult-01`,
  `rocketbox-male-adult-01`.
- **The user's:** `~/Library/Application Support/NullPlayer/Dancer/models/`.

**Adding** runs `DancerCore_convert` (`DancerConvert.cpp`: ufbx for FBX, cgltf for GLB) on a
background queue. The output folder is named after the file, with `-2` and so on if the name is taken.

**Rocketbox** downloads come from `raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/master/Assets/Avatars/<path>/`:
- the FBX first, then the color maps `DancerCore_fbxTextureFiles` says it names;
- then the conversion, and Rocketbox's MIT licence is copied into the folder.

The list of avatars is `Resources/Dancer/rocketbox.txt`.

## Settings saved

UserDefaults keys (`DancerSession.preferenceKeys`):

- `dancer.enabled`
- `dancer.style`
- `dancer.classic`: Dance Mode, true for Classic.
- `dancer.character`
- `dancer.solid`: true turns blend off.
- `dancer.paint`: `white`, `black` or `own`; absent means white.

They're registered with `VisualizationPreferences` (the Visualizations-window scope), so the two
visualization reset items clear them. The installed app's domain is `com.nullplayer.app`; the debug build's domain is `NullPlayer` (`app-control`).
Launch arguments such as
`-dancer.paint black` override the domain, so a menu pick doesn't take effect while one is set.

## How it draws

- **`DancerSession`** owns the C core, its clock and the skinned mesh. A render thread calls
  `advance(now:)` once per frame. It feeds the beat tracker bass, mid and treble from the audio tap,
  steps the dance and skins the mesh. The first call after Show Dancer loads the character in the
  background.
- **`DancerOverlay`** draws one view's figure into the framebuffer the engine just drew into, after a
  depth clear, and puts back every piece of GL state it touched. There's one per view, because the
  views' GL contexts aren't shared.
  - **Blended:** the engine's frame is copied to a mipmapped texture, and the figure takes its color
    from the blurred frame around it, plus a rim light, with 20% of the frame showing through.
  - **Color:** a `uPaint` uniform replaces the texture's color with flat grey (0.9 for White, 0.06
    for Black). It keeps the texture's alpha, so the cut-out cards (hair, eyelashes) are still cut.

## Key files

| File | What it holds |
|---|---|
| `Sources/NullPlayer/Visualization/Dancer/DancerSession.swift` | The shared session: the C core's phases, loading, stepping, applying the saved settings. |
| `Sources/NullPlayer/Visualization/Dancer/DancerMenu.swift` | The Dancer menu, the radio helpers, the D keys and the name flash (main thread). |
| `Sources/NullPlayer/Visualization/Dancer/DancerOverlay.swift` | The GL drawing and the shader. |
| `Sources/NullPlayer/Visualization/Dancer/DancerCharacters.swift` | The character folders, Add Character, the Rocketbox downloads. |
| `Sources/NullPlayer/Visualization/VisualizationGLView.swift` | The hook that draws the overlay after the engine. |
| `Sources/CDancerCore/DancerCore.cpp`, `include/DancerCore.h` | The C shim over SURI's session. |
| `Sources/CDancerCore/DancerConvert.cpp` | FBX/GLB → character, rig detection, the descriptor. |
| `Sources/CDancerCore/upstream/` | SURI's code, pinned at `f629dfb40f9f566e5698893e36f8c1e4c610e345`. Every local edit carries a `Modified for NullPlayer` comment. |
| `Sources/NullPlayer/Resources/Dancer/` | The dance content (styles, motions, flow clips, tuning), the bundled characters, `rocketbox.txt`. |
| `scripts/dancer_slim_glb.py` | Makes a KayKit GLB loadable: merges its meshes into one and keeps only the clips named. |
| `Tests/NullPlayerAppTests/DancerCoreSmokeTests.swift` | Loads the bundled characters and a converted one through the shim. |

## Credits and licence limits

These are the terms the SURI author gave, and what the app ships:

- Keep © SaarSin, and credit MilkDrop 3.0.S with a link to https://github.com/SaarSin/MilkDrop3-SURI.
- Credit Google for AIST++ (CC BY 4.0) and the Rokoko dance packs.
- **SURI's Meshy models (its skeleton and dancer) must never be bundled.** The only `dog-head.json` in
  the content is a joint descriptor with no mesh.
- Bundled characters: KayKit Skeletons ("Minion", CC0) and Microsoft Rocketbox (MIT).
- **Six AIST++ styles are NullPlayer's own conversions:** AIST Krump, LA Hip-Hop, Middle Hip-Hop,
  Waacking, Pop 2 and House 2. They hold only joint rotations, but SURI's converter fits every dance to
  SURI's reference skeleton, which is licensed for **non-commercial use only**. NullPlayer is free,
  so that's within the terms. **A paid derivative must remove these six styles.** The notice says so
  (`AISTpp_NOTICE.txt`).

## Adding AIST++ dances

AIST++ (CC BY 4.0) is the source. Its 411 recordings span 10 genres, but only 28 are "advanced"
(`sFM`) choreographies; the rest are single-step drills (`sBM`).

**Recording names** are `g<genre>_s<situation>_cAll_d<dancer>_m<genre><slot>_ch<choreography>`. Each
genre's six songs are 80, 90, 100, 110, 120 and 130 BPM, by slot 0–5 (House: 110 to 135 in steps of 5;
AIST Dance DB paper, ISMIR 2019). Skip the dataset's `ignore_list.txt`.

**The tool** is SURI's `tools/dance-lab/aistpp_to_content.py`, from a SURI checkout at the pinned
commit, which has the reference skeleton.
- Its list of recordings, `SOURCES`, is hard-coded. Set a recording's `bpm` from its slot, and its
  `bpmRange` and `rates` as the existing styles do (House plays in half time).
- **Without `--write` it only reports.** It finds the three most energetic 8-count loops and reports
  the loop closure, repairs and fidelity. Rank candidates by the `post-default` "ALL" mean error. The
  shipped dances score 19–35°, and those over ~30° loop visibly worse.
- With `--write` it writes the motions, phrases and style, and appends them to `index.json`. Point
  `--repo` at a scratch copy whose `content/dance` is the app's `Resources/Dancer/dance`.

**The data is a pickle.** The tool's loader is restricted to numpy arrays. Run it with `python -I`,
with the data, the tools and the scripts each in their own folder.

**Then credit it:** add it to `AISTpp_NOTICE.txt`, and run `scripts/generate_third_party_notices.sh`.
- Every notice is in `Resources/ThirdPartyLicenses/` and `scripts/third_party_components.tsv`.

## Debugging

- **The beat:** set `NULLPLAYER_DANCER_TRACE=/path/trace.csv` before launch. SURI's beat tracker then
  writes the last ~2 minutes of its input and output as CSV, every 30 s and whenever the dance clock
  loses the beat. `DancerCore_tempo` gives the clock's BPM, the tracker's estimate and its confidence.
- **A character that won't load:** the reason is logged as `Dancer: <reason>` and shown in an alert,
  and Show Dancer turns itself off.
- **A live defect on screen:** follow `live-ui-testing`. Launch with
  `skills/app-control/scripts/launch.sh <skin>`, open **Windows ▸ Visualizations**, and capture it with
  `winhelper capture`. Use settings in the `NullPlayer` domain, not launch arguments, when the menu
  itself is under test.
