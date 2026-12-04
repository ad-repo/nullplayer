---
name: dancer
description: The Dancer, a 3D figure that dances to the music over any visualization (a port of MilkDrop 3.0.S's dancing figure). How users use it, its menu, characters (built in, added, Rocketbox downloads), color and blend, saved settings, key files, credits and licence limits, and debugging the beat.
---

# Dancer

A 3D figure that dances to whatever is playing, drawn on top of the visualizations. It's off until the
user turns it on. It's a port of the dancing figure in MilkDrop 3.0.S (MilkDrop3-SURI, by SaarSin,
BSD-3), done with its author's permission.

The app listens to the music, finds the beat, and has the figure move in time. When nothing is playing,
the figure idles.

## Where it appears

On top of any visualization engine (ProjectM/MilkDrop, Goom, Geiss and the rest) in:

- the **Visualizations** window;
- the **Viz Cube**, where every face shows the same figure moving in sync.

There's one dance per app (`DancerSession.shared`), so every window and every cube face shows the same
figure on the same beat. Everything that draws through `VisualizationGLView` gets it.

## How a user controls it

Everything is on one menu: **right-click the visualization ▸ Dancer**.

| Item | What it does |
|---|---|
| **Show Dancer** | Turns it on or off. |
| **Blend into Visualization** | On (the default): the figure takes its colors and light from the visualization behind it. Off: it's drawn as a solid figure on top. |
| **Character** | Picks who dances. Built in: the female and male avatars (Rocketbox Female/Male Adult 01) and a cartoon skeleton ("Minion"). **Add Character…** imports your own 3D model. **Rocketbox Characters** downloads more free avatars from Microsoft. |
| **Style** | The kind of dancing: Auto, House, Deep House, Hip-Hop, Trance, Chillout, Core, and the recorded AIST++ styles (AIST Pop, Pop 2, House, House 2, Krump, LA Hip-Hop, Middle Hip-Hop, Waacking). |
| **Dance Mode** | **Flow** (the default) plays smooth dances recorded from real dancers. **Classic** builds the dance from short moves (nods, steps, arm waves) that land on the beat. |
| **Color** | **White** (the default) paints the whole figure white, like a mannequin. **Black** makes a dark silhouette. **Model's Own** shows the character's real skin and clothes. |

All of these choices are remembered.

### Keys

With the dancer shown and a visualization focused, **D** moves to the next dance Style and **⇧D** to
the previous one. Auto comes first, the order is the Style menu's, and it wraps at both ends. The
style's name flashes in the view's lower-left corner for 1.5 s.

The keys live in `DancerSession.handleKey(_:in:)`. Every view that takes visualization keys asks it
first:
- `ProjectMView` (Classic's Visualizations window);
- `ModernProjectMView`;
- `WinampModernVisualizationSurfaceView` (a `.wal` skin's visualization window and the Viz Cube's front
  face).

It answers false while the dancer is hidden or for any other key, so the view's own keys still run.

### A typical first use

1. Play some music and open **Windows ▸ Visualizations**.
2. Right-click it and turn on **Dancer ▸ Show Dancer**. The white female figure starts dancing to the
   beat.
3. Optionally, try another **Style**, or switch **Character** to the male avatar or the skeleton.

## Defaults

- **Character:** `rocketbox-female-adult-01`. This lives in one place, `DancerSession.defaultCharacter`.
  When the saved character's folder is gone (a removed character), `load()` dances the default instead.
  It always hands the C core a folder that exists, so SURI's own fallback (`kDefaultFigureCharacter`,
  left as upstream's `"skeleton"`) never runs. Don't change the default there.
- **Color:** White. **Blend:** on. **Dance Mode:** Flow. **Style:** Auto.

## Characters

A character is a folder named after it, holding `<name>.glb` (one skinned mesh) and, for a rig the
converter knows, `<name>.dance.json` (which bones are the dance's joints, and the neutral pose).
The app looks in two places, and a user folder with the same name as a bundled one hides the bundled one:

- **Bundled:** `Sources/NullPlayer/Resources/Dancer/models/`: `minion`, `rocketbox-female-adult-01`, `rocketbox-male-adult-01`.
- **The user's:** `~/Library/Application Support/NullPlayer/Dancer/models/`.

### Add Character… (the user's own model)

1. An open panel asks for a rigged character as an `.fbx` or `.glb`, and suggests a Mixamo download.
2. The app converts it in the background (`DancerCore_convert`) into a new folder in the user's
   directory, named after the file (with `-2` and so on if the name is taken), and switches to it.
   - **FBX:** turned into one skinned mesh. Its textures are packed into one atlas, and it's turned
     to face forward. Textures the file only refers to are looked for at the path it gives, then in a
     `Textures/` folder beside it, then beside it.
   - **GLB:** a one-mesh GLB is copied as it is. It has to face forward (glTF's +Z); if it doesn't,
     the app asks for it to be re-exported facing forward, or as FBX.

What makes a model dance well:

- **It must have a skeleton.** Without one, adding fails with "the model has no skin: it needs a
  skeleton to dance".
- **Mixamo and 3ds Max Biped skeletons work fully.** Rocketbox avatars use Biped. For those two, the
  converter matches the bones to the dance automatically and brings the arms down from the T or A pose.
- **Any other skeleton** is still added, with a warning: "the skeleton is not a Biped (Rocketbox) or
  Mixamo rig: few dance moves will fit it".

For a user's own character, the easy route is to upload it to Mixamo, which auto-rigs it, and
download it as FBX.

### Rocketbox Characters (downloads)

- The submenu lists the avatars in `Resources/Dancer/rocketbox.txt` (Microsoft Rocketbox, MIT).
- Picking one downloads its FBX and textures (about 40 MB) from Microsoft's GitHub repository,
  converts it the same way, and puts Rocketbox's MIT licence in the folder.
- While it downloads, the menu shows it as "(downloading…)". Once it's on disk, it shows checked.

### Removing one

Delete its folder from the user's models directory. There's no Remove item in the menu.

## Settings saved

UserDefaults keys (`DancerSession.preferenceKeys`):

- `dancer.enabled`
- `dancer.style`
- `dancer.classic`: Dance Mode, true for Classic.
- `dancer.character`
- `dancer.solid`: true turns blend off.
- `dancer.paint`: `white`, `black` or `own`; absent means white.

The debug build's domain is `NullPlayer` (`app-control`). Launch arguments such as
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
| `Sources/NullPlayer/Visualization/Dancer/DancerSession.swift` | The shared session: settings, the menu, loading, stepping. |
| `Sources/NullPlayer/Visualization/Dancer/DancerOverlay.swift` | The GL drawing and the shader. |
| `Sources/NullPlayer/Visualization/Dancer/DancerCharacters.swift` | The character folders, Add Character, the Rocketbox downloads, the menu grouping. |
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
