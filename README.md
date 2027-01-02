







  <h1 align="center">NullPlayer. Your media. Your backend. Your home devices. Your UI.</h1>



https://github.com/user-attachments/assets/4f53dbd9-cfd2-4ca1-87d5-96d39e224a92

https://github.com/user-attachments/assets/46c1192c-cc57-4531-89b2-dbbb5e253a63


  <p align="center">
      <img width="640" height="360" alt="audion_rain_10mb" src="https://github.com/user-attachments/assets/9926e024-6aba-4934-afa3-499bda3e9bc2" />
    <img width="500" alt="nullplayer-skins-all" src="https://github.com/user-attachments/assets/be764bfb-c284-4787-ada7-8b532253b4e9" />
  </p>




## **If you enjoy NullPlayer please ⭐ STAR ⭐ the project on GitHub**

## Features

NullPlayer is an open source music and video player for macOS. It plays your local files, media servers, internet radio and YouTube, casts to the speakers and TVs in your home, and wears skins made for Winamp, Windows Media Player, Sonique, AIMP, Plexamp and Audion.

[Install](#installation) · [Skins](#skins) · [EQ profiles](#eq-profiles-and-eq-cast) · [Command line](#cli-mode) · [Build from source](#building-from-source)

NullPlayer is:

- the **first macOS player to render Winamp ClassicPro and Winamp 5 (`.wal`) skins**, so it runs every type of Winamp skin
- the **first macOS player to render Windows Media Player (`.wmz`) skins**
- the **first macOS and only open-source engine capable of rendering Sonique (`.sgf`) skins**
- the **first macOS and only open-source engine capable of rendering AIMP skins** (`.acs5`, `.acs4`, `.acs3` and AIMP 2's `.acs`)

It is 100% open source and built as a clean-room effort; no Winamp, WACUP, or Windows Media Player source code has been copied or viewed.

NullPlayer is not affiliated with, endorsed by, or connected to Winamp, Nullsoft, Microsoft, Winamp Group SA, Llama Group, Radionomy Group, Jamendo, Hotmix, Bridger, SHOUTcast, Sonos, Plex, WACUP, Emby, Jellyfin, Google, Panic, AIMP or anyone else.

No Winamp, Windows Media Player, Sonique, AIMP or Plexamp skins or Audion faces are distributed with the project, apart from the default `.wal` skin, [iTunes Miniplayer](https://github.com/spacecowgoesmoo/Old-iTunes-Miniplayer), shipped with its author's permission.

### Playback and sound

- Gapless playback, and Sweet Fades: a configurable crossfade, or fade out only
- Fade on pause and resume, volume normalization, and play speed from 0.25× to 4×
- Reference Tuning: 432 Hz, 440 Hz or custom
- Equalizer with 21 bands in Original and Original-Metal skins, and 10 in Classic and Modern
- [EQ profiles](#quick-start-eq-profiles): 31-band curves with separate left and right channels and a parametric stage. Assign one to a track, album or artist and it applies whenever that music plays
- Effects in **Playback ▸ Effects**:
  - Echo, Reverb, Flanger and Chorus, each with its own window of sliders and presets you can save
  - SRS inspired enhancements: WOW stereo widening and TruBass low-frequency enhancement, with a Headphones profile for TruBass
- Recording, in skins that have a Record key, such as AIMP skins (requires macOS 14.2+ and `ffmpeg`):
  - Records whatever NullPlayer plays, with the EQ and effects, to MP3, AAC, FLAC or Apple Lossless
  - Has an optional cassette effect. Set it up in the player menu's **Recording** submenu

### Formats

- Audio: MP3, FLAC, AAC, WAV, AIFF, ALAC, OGG, Opus (`.opus` and in `.m4a`)
- Video: MKV, MP4, MOV, AVI, WebM, HEVC (VLCKit/libVLC)
- `.cue` sheets: play a cue/flac as separate tracks without splitting the file, or split it into tagged files on import

### Library and servers

- Library browser for Plex, Jellyfin, Emby, Navidrome/Subsonic, YouTube and local files, with List, Cover Flow and Tiles views
- Plex, Jellyfin, Emby and Navidrome/Subsonic servers, with scrobbling
- Local library that reads, edits and manages your files' metadata:
  - Tick **Write tags to file** in Edit Tags to save changes into the file as well as the library
  - Watch folders pick up changes made in Finder within seconds, with no rescan
  - Add `.m3u`, `.m3u8` and `.pls` playlists on their own, including ones made by Windows players. They're listed in the **Plists** tab
- Playlists that mix tracks and video from any source: local, Plex, Jellyfin, Emby, Subsonic/Navidrome, radio, movies and YouTube
  - Drag tracks to reorder them (Classic, Original and `.wal` playlists)
  - Right-click ▸ **Show Artist** / **Show Album** to choose what each row shows
  - In an AIMP skin's playlist, right-click ▸ **Show Track Details** to switch between AIMP's detailed two-line rows and plain one-line ones
- YouTube: search, subscribe to channels, browse uploads, and download audio (FLAC/ALAC/MP3/AAC/Opus) or video up to 4K, ad-free (requires `yt-dlp` + `ffmpeg`)

### Radio

- Internet radio from Shoutcast/Icecast and HLS (`.m3u8`) stations, with live song titles and auto-reconnect
  - HLS stations play their best-quality stream, including AES-128 encrypted ones. FairPlay-protected streams can't be played
  - The song's cover is looked up on the iTunes Store and shown in the Art window, skin album art and macOS Now Playing. Between songs you see the station's logo
  - Rate stations and sort them into folders in the Library Browser
- Radio mix generation for all sources
- Track Radio for the local library: right-click a track and choose **Start Track Radio** to queue tracks like it. It compares tags (artist, genre, year, tempo, key, grouping) and does no audio analysis

### Casting

- Cast local files, server streams and radio to Sonos (multi-room), Chromecast, DLNA and AirPlay
- Sonos: pick rooms and set each room's volume in the Sonos Rooms window. Lossless formats that Sonos doesn't support are filtered out, and playlist support is improved
- [EQ Cast](#quick-start-eq-cast): cast to Sonos and Chromecast with each track's EQ profile applied, by rendering the track with its profile first
- Play on another Plex player: hand your Plex queue to Plexamp or Caldera on your network. It plays straight from the server and carries on when NullPlayer quits
- Cast Visualization: send the running visualization and the music live to a Chromecast or DLNA TV at 720p, 1080p or 4K, 30 or 60 fps (macOS 14.2+)

### Control

- Keyboard, in every skin's main window:
  - ←/→ seek 5 seconds and ↑/↓ set the volume
  - ⌘-arrows step through visualizations and their presets
  - ⇧⌘M turns the windows into marbles and back, ⇧⌘B does the same with balloons, and ⇧⌘T with the Tamagotchi
- macOS Now Playing, drag-and-drop, and [Discord Music Presence](https://github.com/ungive/discord-music-presence)
- [Command line](#cli-mode): search libraries, play, and send music to local outputs or cast devices without opening the app, with full color cover art in the terminal
- MCP server (**nullPlayer ▸ MCP Server**, off by default, local connections only): lets Claude or another MCP client play, search, queue, set the EQ and effects, change skins and recommend music
- Phone remote (**nullPlayer ▸ Phone Remote**, off by default, paired phones only): scan a QR code to play, search, queue, shuffle and set the sleep timer from a phone's browser
- **Check for Updates…** in the nullPlayer menu

### Skin System Support

Change skins at any time without a restart or a break in the music. [Skins](#skins) has the details and setup steps for each family.

- **Winamp Classic** (`.wsz`): full Winamp 2.X skin support, with window snapping and docking
- **Winamp Modern** (`.wal`): Winamp 5.X and ClassicPro skins
- **cPro-Cube**: six ClassicPro skins on the faces of a 3D cube
- **Windows Media Player** (`.wmz`): skins for WMP 7–12
- **Audion faces**: Panic's 2021 face archive
- **Sonique** (`.sgf`): Sonique 1.x skins in all three modes
- **AIMP** (`.acs5`, `.acs4`, `.acs3`, `.acs`): skins for AIMP 2, 3, 4 and 5
- **Plexamp 5** (`.plexampskin`, `skin.json`)
- **Original**: NullPlayer's own JSON skins, with a [full guide](SKINNING.md) for making them
- **Original-Metal**: seven brushed-metal finishes with backlit LCD displays

NullPlayer's other windows match the skin you're using, with brushed metal beside a metal skin. On macOS 15 and later their corners show a diagonal resize cursor in every skin family.

### Unique NullPlayer Windows

Every window docks and snaps with the player and takes on the skin's look. Open them from the **Windows** menu.

- **Visualizations**: ProjectM (100 presets included), Geiss, Tripex, AVS, Goom, Corona and Smear, plus NullPlayer-Fractal and NullPlayer-Fluid ([details](#visualization-support))
- **Lyrics**: from the track's server, a `.lrc` file beside it or its tags, with an optional LRCLIB search. Timed lyrics follow the music line by line, or word by word if the file has word timings
- **Art**: the cover of the track or radio song, with 30 audio-reactive effects and fullscreen. Click to rate
- **Waveform**: the whole track's waveform with cue points. Click to seek
- **Equalizer Studio**: the editor for EQ profiles, with 31 faders, a 4-band parametric strip and a spectrum analyser for each channel, and live preview ([quick start](#quick-start-eq-profiles))
- **Stream Ripper** (requires `yt-dlp` + `ffmpeg`): rips stream URLs in the background to original Opus/AAC, FLAC, MP3 or MP4 video. It has history, cover art, tag editing, `.cue` sheets made from chapters, and one-click add to the library
- **Sonos Rooms**: a resizable room mixer with a checkbox and an independent volume slider for each room, before and during a cast
- **Play History**: a listening heatmap, top artists, shows and stations, and interactive charts by genre, source, output device and content type. It's in the Library Browser's Data tab
- **Video Player**: plays and casts local and server movies, TV and YouTube video
- **Compact Mode**: a menu-bar-only app with the Library Browser and a mini player, in every skin family. **Compact Window** opens the same mini player as a floating window

**Windows ▸ Window Toys** turns your open windows into something else:

- **Marble Mode** (⇧⌘M): 3D marbles you can toss and spin (right-drag or ⌥-drag), each still playing its window and visualizer. Double-click one to bring the windows back. ⇧⌘G plays Hoops or Bubble Pop with them
- **Balloon Mode** (⇧⌘B): latex, foil or hot air balloons that rise and gather at the top of the screen. Moving an Apple silicon MacBook makes a breeze that blows them about
- **Tamagotchi Mode** (⇧⌘T): an egg with a virtual pet that eats what you play, grows up, and dies of neglect. Add your own pets in the Codex pet format

Marble Mode and Balloon Mode can also start by themselves after a while idle.

### Visualization Support

Your visualization choices are kept when you restart.

**In the Visualizations window**

- **ProjectM/MilkDrop**: 100+ bundled presets with OpenGL rendering and fullscreen. Add your own `.milk` files to `~/Library/Application Support/NullPlayer/Presets/` (right-click ▸ **Open Presets Folder...**, **Rescan Presets**)
- **Geiss**: a port of Ryan Geiss's classic, with controls for sensitivity, gamma, beat detection, palettes and auto-switch
- **Tripex**: a port of the Winamp-era 3D visualization
- **AVS (Advanced Visualization Studio)**: Winamp's AVS engine (libavs) with 34 bundled presets, your own `.avs` preset folder and auto-cycle
  - **Edit Preset…** changes the running preset live: add, remove, reorder and toggle effects, edit every parameter and EEL code, and save as `.avs` or export JSON
- **Goom**: the XMMS-era visualizer (Goom2k26 core) with eighteen effects. Step through them from the right-click menu (→ / ← / R) or let them auto-cycle
  - Seven are new to NullPlayer:
    - Spiral, Vortex and Flower
    - Heart: pink heart scopes in heart-shaped ripples
    - Pentagram: a star in a circle, in star-shaped ripples
    - Ooh/Ugh: a red, black and white hellscape
    - Inkblot: a black-and-white psychedelic Rorschach test, with ink blotted on the beat and stirred into mirrored, marbled eddies, in seven ink-and-paper colour schemes
  - 2k4 is the original 2004 Goom (goom2k4), with its classic tentacles, fireworks and zooms
- **Corona**: the Sonique-era visualizer. Particle flames swirl and leap on the beat over a rippling reflection, in 31 palettes (the presets) plus a brighter **Blaze** mode
- **Smear**: the Sonique visualizer in the style of G-Force. The picture flows through 60 scripted move maps (the presets) while scripted colour schemes, waveforms and particles come and go
- **NullPlayer-Fractal**: flights through 3D fractals and zooms into 2D ones, timed to the beat, with eleven scenes and a **Render Scale** setting
- **NullPlayer-Fluid**: an acrylic paint pour that spreads on the beat, with three finishes, seven palettes and an Intensity setting
- **Viz Cube**: six visualizations on the faces of a cube. Turn it by dragging or with ⌘-arrow
- **Dancer** (right-click ▸ **Dancer**): a 3D figure that dances to the beat over any visualization, on the Viz Cube too
- **Cast Visualization** (right-click ▸ **Cast Visualization**): plays ProjectM, Geiss, Tripex, AVS or Goom on a Chromecast or DLNA TV, with the music. You can still switch engines and presets from the window's menu while the TV plays

**In their own windows**

- **Spectrum Analyzer**: 84 bars and 9 modes (Winamp/vis_classic/Enhanced/Ultra/Fire/JWST/Lightning/Matrix/Snow), in styles that match the skin
- **Cava**: a cava-style bar spectrum (clean-room vDSP port), also available in the main window. It has mono/stereo modes, gradient color presets, and configurable bars, smoothing and bass tilt
- **Audio Analyzer**: Friture-style panes for Scope, Levels (peak/RMS), Spectrogram, Octave, Pitch and Delay
- **PeppyMeter**: a skinnable analog VU meter (needle/bar) with 25 templates and a random auto-switch mode
- **Flow**: a live graph of network throughput, with a choice of interface
- **Album Art Visualizer**: the Art window's 30 audio-reactive effects (Core Image)

**In the player**

- **Main window**: 12 modes on the player's own display: Off, Classic 19-band, Cava bar, Enhanced, Ultra, Fire, JWST (deep-space), Lightning, Matrix, Snow, EKG, and the vis_classic analyzer port. Double-click to cycle, or pick one from **Visuals > Main Window > Mode**
- **Winamp Modern (`.wal`) skins** draw their own visualizations, including workscope/oscilloscope analyzers and custom engine visuals such as the MMD3 and ClassicPro beat visualizers
- **Windows Media Player (`.wmz`) skins** show Spikes, Bars, Ambience, Cava, vis_classic, ProjectM, Geiss, Tripex or AVS inside the area the skin sets aside for them (its `<EFFECTS>` area)

### Agentic Development Support

NullPlayer is built to be worked on by coding agents as well as people. The repo holds the context an agent needs, so it doesn't have to rediscover the codebase every session.

- **Subsystem skills** in [`skills/`](skills/): maintained technical documentation with one owner per subsystem. They cover audio and EQ, each skin engine, every media-server integration, casting, each visualizer, the local library, the CLI and testing.
  - The clean-room skin engines add per-skin dossiers (what each problem skin taught the engine and what was ruled out) and a canonical probe/harness reference.
  - `skin-subsystem-blueprint` explains how to add a new skin family.
- **Skills an agent can run**:
  - `/wal-skin-report <skin.wal>` writes a full compatibility report for a Winamp 5 skin.
  - `skin-triage` takes one reported skin defect in any family through triage, fix and verification, with a fill-in record.
  - `skin-intake` runs a batch of new `.wal` skins from pick and automated live scan to fix, promote and PR.
  - `skin-screenshots` captures one main-window frame per skin across every skin system and assembles a slideshow GIF.
  - `window-census` records every window's default size and position, per skin or across the corpus.
- **App control**: the [`app-control`](skills/app-control/SKILL.md) skill lets an agent launch, configure, drive, screenshot and measure the running debug build in every skin family (Classic, Original, Original-Metal, `.wal`, `.wmz`, Audion faces, Sonique `.sgf`, AIMP, Plexamp).
  - A routing table picks the way to answer a question that uses the fewest tokens, from a headless probe to handing the user a preloaded interactive session. Canonical test media and launch recipes are included.
- **Interfaces for automation**:
  - A headless `--cli` mode for querying libraries, resolving sources, starting playback, and routing to Sonos / Chromecast / DLNA.
  - An [MCP server](skills/mcp-server/SKILL.md) through which an AI client drives the running app.
  - A `--ui-testing` launch mode with accessibility identifiers, so the UI can be driven by a program.
- **Scripted workflows**, so an agent verifies its work the way a maintainer does:
  - One-command bootstrap, build-and-run, DMG and Mac App Store packaging, and third-party notice generation and validation.
  - Render sweeps, censuses and oracle comparisons for the clean-room skin families (`.wal`, `.wmz`, Audion, Sonique, AIMP, Plexamp), with corpus exclusion lists and baseline diffing.
  - Backlog validation.
- **Skin development harness** for debugging and reverse engineering Winamp 5, ClassicPro and Windows Media Player skins. It also checks Audion faces against Panic's FaceKit, Sonique skins against real Sonique, AIMP skins against real AIMP 5.40, and Plexamp skins against Plexamp's desktop player.
- **Written procedures from change to release**: review ([`pre-pr-review`](skills/pre-pr-review/SKILL.md)), merge qualification ([`merge-qualification`](skills/merge-qualification/SKILL.md)) and release ([`nullplayer-release`](skills/nullplayer-release/SKILL.md)). An agent runs them end to end, with a human in the loop or fully automated.
- **Live-defect workflow**: the `live-ui-testing` skill covers bugs that only show on screen. Instrument first, drive the running app with AppleScript and synthesized input, and measure what is actually drawn. Every subsystem skill routes its *Debugging a live defect* section there.
- **Backlogs with evidence**: defects, gaps and follow-ups an agent finds go into the owning family's backlog under [`tasks/`](tasks/), as reproducible rows with measured evidence. They don't go in code comments or loose notes, and the change that closes a row archives it.
- **Unit tests** under [`Tests/`](Tests/). The testing rules (`skills/testing`) forbid weakening a test, or changing app code solely to make one pass.
- **Architectural rules**, written where an agent will read them:
  - Skin support is clean-room: no Winamp, Wasabi or Windows Media Player source is ever opened.
  - Skin engines must not cross-import.
  - A fix for one skin family must not change another, with shared code gated on the active family.
  - A long operation is never re-run to get around a bad first run.
  - The sprite-origin and `Data`-slicing gotchas are stated up front.

## Installation

Download the latest DMG:

https://github.com/ad-repo/nullplayer/releases/latest/download/NullPlayer.dmg

Requires macOS 14 Sonoma or newer. This DMG is for Apple Silicon Macs.

**Intel Mac (experimental):** `NullPlayer-Intel.dmg` is built for Intel Macs:

https://github.com/ad-repo/nullplayer/releases/latest/download/NullPlayer-Intel.dmg

If anything goes wrong, please report it at https://github.com/ad-repo/nullplayer/issues (related request: #463).

NullPlayer is signed with an Apple Developer ID and notarized by Apple, so it passes Gatekeeper's developer and notarization checks. macOS may still ask you to confirm the first launch.

1. Open the DMG you downloaded (`NullPlayer.dmg`, or `NullPlayer-Intel.dmg` on Intel).
2. Drag `NullPlayer.app` to Applications.
3. Open NullPlayer from Applications.

See [docs/download.md](docs/download.md) for the same install steps in a short download-only page.

### Install with Homebrew

[Homebrew](https://brew.sh/) is a free package manager for macOS. Installing with it makes updates a single command.

**New to Homebrew? Here's the whole thing, start to finish:**

1. Open **Terminal** — press `Cmd + Space`, type `Terminal`, and press Return.
2. Install Homebrew by pasting this line and pressing Return. It asks for your Mac login password (the cursor stays still while you type — that's normal) and takes a few minutes:

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```

   Already have Homebrew? Skip this step.
3. Add Homebrew to your shell so the `brew` command is found. The installer finishes by printing a **Next steps** section — run the two commands it lists. On Apple Silicon Macs (M1/M2/M3/M4) they are:

   ```bash
   echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
   eval "$(/opt/homebrew/bin/brew shellenv)"
   ```

   On older Intel Macs, replace `/opt/homebrew` with `/usr/local`. If `brew` already worked before you started, skip this step.
4. Add the NullPlayer tap (one-time configuration):

   ```bash
   brew tap ad-repo/nullplayer
   ```
5. Install NullPlayer:

   ```bash
   brew install --cask ad-repo/nullplayer/nullplayer
   ```
6. Open NullPlayer from your Applications folder or Launchpad.

**Updating to a new release:**

```bash
brew update
brew upgrade --cask ad-repo/nullplayer/nullplayer
```

<details>
<summary>Homebrew power-user notes</summary>

Verify the tap is serving the latest version:

```bash
brew livecheck --cask ad-repo/nullplayer/nullplayer
```

`brew uninstall --cask --zap nullplayer` removes app data under `~/Library/Application Support/NullPlayer` and the app's preferences/caches, but **does not** remove Keychain entries for Plex/Subsonic/Jellyfin/Emby tokens. To clear those:

```bash
security delete-generic-password -s com.nullplayer.app
```

</details>

### Optional command-line launcher

If you want to use NullPlayer as a scriptable command in terminal workflows or automation pipelines, the DMG includes:

- `nullplayer` — launcher wrapper
- `Install NullPlayer CLI.command` — one-click installer for `/usr/local/bin/nullplayer`

Install flow:

```bash
bash "/Volumes/NullPlayer/Install NullPlayer CLI.command"
nullplayer --cli --help
```

If you installed from the Intel DMG, the volume is `/Volumes/NullPlayer-Intel` instead, so use that path in the first command.

The launcher looks for:

- `/Applications/NullPlayer.app`
- `~/Applications/NullPlayer.app`

## Requirements

- macOS 14.0 (Sonoma) or later

### Optional command-line tools

The **YouTube source** and **Stream Ripper** features download and transcode media by shelling out to two command-line tools that are **not bundled** — install them via [Homebrew](https://brew.sh):

```bash
brew install yt-dlp ffmpeg
```

- **yt-dlp** — lists channel uploads and downloads audio/video. Required for any YouTube or Stream Ripper download.
- **ffmpeg** — merges YouTube's separate video + audio streams into an MP4 and transcodes audio to FLAC/MP3. Without it, video downloads fail with `Postprocessing: ffmpeg not found` and audio downloads can't be converted.

NullPlayer looks for both in the standard Homebrew/MacPorts locations (`/opt/homebrew/bin`, `/usr/local/bin`, `/opt/local/bin`, `/usr/bin`). Keep them current with `brew upgrade yt-dlp ffmpeg` — an outdated `yt-dlp` may fail to list or download videos as YouTube changes.

## Building from Source

Requires Xcode 15.0+ with Command Line Tools and Swift 5.9+.

```bash
# Clone the repository
git clone https://github.com/ad-repo/nullplayer.git
cd nullplayer

# Download required frameworks
./scripts/bootstrap.sh

# Build and run
./scripts/kill_build_run.sh
```

The bootstrap script downloads VLCKit and libprojectM from GitHub Releases with checksum verification.

To open in Xcode:

```bash
open Package.swift
```

## Dependencies

| Library | Purpose |
|---------|---------|
| [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) | .wsz / .wmz skin and Audion face `.zip` extraction |
| [SQLite.swift](https://github.com/stephencelis/SQLite.swift) | Media library storage |
| [AudioStreaming](https://github.com/dimitris-c/AudioStreaming) | HTTP audio streaming for Plex |
| [FlyingFox](https://github.com/swhitty/FlyingFox) | Embedded HTTP server for local file casting |
| [libprojectM](https://github.com/projectM-visualizer/projectm) | ProjectM visualizations |

## EQ Profiles and EQ Cast

### How it works

The Equalizer window applies one curve to everything you play. An **EQ profile** is a separate,
named curve that belongs to specific music: you assign it to a track, album or artist, and it is
applied whenever that music plays.

- A profile is a 31-band curve (ISO ⅓-octave, 20 Hz–20 kHz) plus a 4-band parametric stage
  (high-pass filter, LF, LMF, HMF, HF) and a preamp, with the left and right channels set
  separately.
- Profiles are made and edited in **Windows ▸ Equalizer Studio**.
- When a track plays, its own profile is used; if it has none, its album's; if the album has
  none, its artist's.
- A profile runs before the Equalizer window. The two are independent: neither changes the other.
- Profiles apply to local files, media-server tracks, radio stations and downloaded YouTube audio.
  They do not apply to video.

**Casting.** Sonos and Chromecast fetch and decode the file themselves, so audio processing done in
NullPlayer never reaches them. The Sonos app's own EQ is limited to bass, treble and loudness.
**EQ Cast** applies the profile before casting: it renders the track with its profile into a new
file and casts that file instead of the original.

### Quick start: EQ profiles

Signal chain, playing locally and with EQ Cast:

```mermaid
flowchart LR
    subgraph Cast["EQ Cast to Sonos / Chromecast"]
        direction LR
        S2[Track] --> P2[EQ profile] --> F["Rendered track<br/>in the cache folder"] --> R[Speaker plays the render]
    end
    subgraph Local["Playing on this Mac"]
        direction LR
        S1[Track] --> P1[EQ profile] --> T[Reference Tuning] --> E[Equalizer window] --> W["SRS<br/>WOW / TruBass"] --> O[Output device]
    end
```

The Studio's analyser shows the signal after the profile for local files, and the final output for
streams.

1. Play a track and open **Windows ▸ Equalizer Studio**. Your edits are heard on the playing
   track while the Studio is open.
2. Shape the curve. **GRAPHIC** shows the 31 faders; **PARAMETRIC** shows the high-pass filter and
   four bands with frequency, gain and Q dials. Both edit the same curve. With **LINK** lit, both
   channels move together; turn it off to set left and right separately. **BYPASS** plays a channel
   without the curve so you can compare.
3. Press **HEADROOM**. It lowers the preamp so the curve's highest boost peaks at 0 dB and does not
   clip.
4. Press **SAVE AS** and name the profile. Saving does not assign it. Once the Studio closes, a
   profile is heard only on music it is assigned to.
5. Right-click a track, album or artist in the Library, or a row in the queue, and choose
   **Assign EQ Profile ▸** *your profile*.
6. Queue rows playing with a profile show **∿** before the title, and **File Info** shows the
   profile and the level it came from, e.g. `EQ Profile: Warm (album)`.

To change a profile later, play something it is assigned to and open the Studio: it opens on the
playing track's profile. Edit it and press **SAVE**.

**Assigning:**

- **Inherit** removes the setting at that level, so the next level down applies. **Off** plays the
  item with no profile even if its album or artist has one.
- Assigning to a playlist or folder assigns to the tracks in it at that moment; tracks added later
  get nothing.
- An assignment matches the file path, tag or server ID it was made on. Moving or renaming a file,
  or retagging its album or artist, stops it matching.
- **Playback ▸ EQ Profiles** turns all profiles off without removing any assignments.

### Quick start: EQ Cast

1. Assign profiles to what you want to cast (above).
2. Turn on **Output ▸ EQ Cast ▸ Enabled** and choose a folder for the rendered files. Don't
   choose a folder your library watches, or the renders will be imported as duplicate tracks.
3. Start a cast to Sonos or Chromecast from the Output menu as usual.
4. The first track starts once it is rendered; a progress bar at the top of the main window shows
   how far along it is. Server tracks are downloaded first. The next three tracks are rendered in
   the background while you listen.

**What to know:**

- Only the profile is rendered. The Equalizer window and other effects (SRS, Reference Tuning,
  playback speed) are not applied.
- Supported: local files and Plex, Jellyfin, Emby and Navidrome/Subsonic tracks. Cast as the
  original file: radio, tracks from a cue sheet, video, sources with more than two channels, and tracks with
  no profile or set to **Off**.
- A render is reused while the assigned profile and its curve are unchanged. Editing a profile re-renders the tracks
  coming up next.
- Renders are 16-bit. A curve with large boosts can clip; press **HEADROOM** in the Studio and
  save.
- The folder is not cleared automatically, and every render is a full copy of the track.
  **Output ▸ EQ Cast** shows the cache size; **Delete Cache…** removes every render except the one
  being cast.

## Media Library

Library data is stored as a SQLite database at `~/Library/Application Support/NullPlayer/library.db`.

**Backup & Restore API** (`MediaLibrary.swift`):

| Function | Description |
|----------|-------------|
| `backupLibrary(customName:)` | Creates timestamped `.db` backup, returns URL |
| `restoreLibrary(from:)` | Restores from backup (auto-backs up current first) |
| `listBackups()` | Returns backup URLs sorted newest first |
| `deleteBackup(at:)` | Deletes a backup file |

Backups are stored in `~/Library/Application Support/NullPlayer/Backups/`.

## Skins

NullPlayer has nine looks: Modern, Classic, Original, Original-Metal, Windows Media Player, Audion Faces, Sonique, AIMP and Plexamp 5. Right-click the player and pick one under **Skins**. It changes **live, with no restart**: playback, casting and the open playlist carry on while the windows rebuild. **Next Skin** and **Previous Skin** (⌘] and ⌘[) step through the skins of the family on screen.

The Skins menu also has:

- **Search Skins...** finds a skin by name in every family at once, with a preview of each. One click applies it, switching family if needed. Its **nullplayer.fyi** tab searches the site's certified skins and shows their thumbnails, and its **Webamp Classic** tab searches the [Webamp Skin Museum](https://skins.webamp.org/)'s Classic skins and installs one with a click.
- **Favorites** holds the skins you star, of any family. **⌘D** adds or removes the one on screen, and **⇧⌘]** and **⇧⌘[** step through them.
- **Change Skin with Each Song** switches to another skin when a new song starts, **In Order** or at **Random**. It uses every skin you have installed, or only the ones you starred with **Favorites Only**.
- **Browse NullPlayer Certified Skins** opens the [nullplayer.fyi skin gallery](https://nullplayer.fyi/skins/), the record of every skin tested working on NullPlayer.
- **Report a Skin Bug** opens the [bug report page](https://nullplayer.fyi/report-a-bug/) for a skin that draws or behaves wrong.

Skin menus with more than 40 skins are grouped A–Z.

### Winamp Modern (`.wal`) / ClassicPro

Winamp 5.X and ClassicPro skins. Click a skin's time readout to switch between elapsed and remaining.

ClassicPro skins (such as cPro-Bento, cPro2 Dark Aluminum, and the cPro Insomnis family) need the **ClassicPro plug-in**, which comes in a Windows installer that you supply. NullPlayer extracts the plug-in's engine from it and runs it natively on macOS, with no Wine or other tools.

**Only `ClassicPro_2.01.exe` is supported.** Other versions or builds are not recognized; importing them shows a clear warning and the engine stays inactive.

To set up:

1. Choose **Skins > Modern > Download ClassicPro Engine...**. It opens the Softpedia download page for `ClassicPro_2.01.exe` in your browser.
2. Import the installer with **Skins > Modern > Import ClassicPro Engine…**. NullPlayer keeps a single private copy and never runs it as a program.
3. Import a ClassicPro skin with **Skins > Modern > Load Skin...**, then select it from **Skins > Modern**.

**cPro-Cube** (**Skins ▸ cPro-Cube**) puts six ClassicPro skins on the faces of a 3D cube. Drag or press ⌘-arrow to turn it; every face keeps playing.

Winamp Modern support is built through clean-room reverse engineering and checked against a corpus of real-world skins. The [skin compatibility report](docs/winamp-modern/skin-compatibility.md) lists every Winamp 5.x skin the engine has been measured against, with its compatibility grade and what is still outstanding on it. It is updated as the engine improves and new skins are measured.

### Windows Media Player (`.wmz`)

NullPlayer is the only Mac app that runs Windows Media Player skins. It runs skins made for WMP 7, 7.1, XP (8), 9, 10, 11 and 12, with their shaped windows, multiple views, compact/full modes and the JScript that animates them. Their playback, EQ, SRS and visualizer controls all drive NullPlayer's own. Until you import a skin, you get NullPlayer's built-in unskinned WMP player.

1. Choose **Import WMZ…** on the unskinned player, or **Skins > Media Player > Load Skin...**. **Get More Skins...** in the same menu opens the Internet Archive's Windows Media Player skins collection.
2. Pick an installed skin from **Skins > Media Player**; a skin with several views lists them under **Views**.
3. **Remove “name”...** deletes NullPlayer's installed copy of the current skin (never your download) and returns to the built-in player.

Skins load through a bounded, isolated, clean-room engine. Their scripts run sandboxed in an isolated JavaScriptCore context with a restricted object model: ActiveX, registry and shell access, DLLs, WMP plug-ins, and skin-authored HTML are not supported. See the [WMP skin guide](skills/wmp-skin-guide/reference/user-guide.md) and the [compatibility reference](docs/wmp-skin/compatibility.md) for what is.

### Audion Faces

Panic Audion faces (a folder of `index.json` and PNGs) are drawn by a port of Panic's own FaceKit viewer, checked against it face by face. Every face button drives NullPlayer, and NullPlayer's windows take their colours from the face. No faces are bundled; with none selected NullPlayer shows a plain Audion player.

1. **Skins > Audion Faces > Get More Faces...** opens Panic's download page for the 2021 face archive.
2. **Load Face...** installs a face folder, or a `.zip` holding any number of them, then switches to it.
3. Pick an installed face from **Skins > Audion Faces**; **Remove “name”...** deletes NullPlayer's copy and returns to the plain player.

See the [Audion faces guide](skills/audion-face-guide/reference/user-guide.md).

### Sonique (`.sgf`)

Sonique 1.x skins are drawn in all three of Sonique's modes (the navigator, mid and small) and checked against real Sonique 1.96 skin by skin. No third-party skins are bundled; until you install one, NullPlayer shows its own built-in Sonique skin, which also fills in any part a skin leaves out.

1. **Skins > Sonique > Get More Skins...** opens the Internet Archive's Sonique collection (its torrent file pulls the large skin archive most reliably). Only the skins work; Sonique's plugins are not supported.
2. **Load Skin...** installs an `.sgf` and switches to it.
3. Pick an installed skin from **Skins > Sonique**, and a mode from **Skins > Sonique > Mode**; **Remove “name”...** deletes NullPlayer's copy and returns to the built-in skin.

The navigator's menu screen opens NullPlayer's Playlist Editor, Library Browser and other windows. Its visual mode screen shows NullPlayer's effects, stepped with the up/down rocker. **audio controls** opens the equalizer as a curve you drag, along with the drawer's sliders in skins that have them.

### AIMP (`.acs5`, `.acs4`, `.acs3`, `.acs`)

Skins for AIMP 3, 4 and 5, and AIMP 2's `.acs`, are drawn from their own forms and pictures with their FastScript scripts running. The deck, playlist, equalizer and library windows drive NullPlayer, and are checked against real AIMP 5.40. Skin scripts are treated as untrusted: they run off the main thread on a bounded budget.

Install and select skins from **Skins > AIMP**.

### Plexamp 5 (`.plexampskin`)

Skins made for Plexamp 5, a `.plexampskin` bundle or a bare `skin.json`, are drawn from the format's published spec in one window you size freely, with the skin's own queue beside or below the player. They are checked against Plexamp's desktop player, with known differences tracked in `tasks/PLEXAMP_TASKS.md`. You don't need a Plexamp account or server. No third-party skins are bundled; until you install one, NullPlayer shows its own simple skin.

1. **Skins > Plexamp 5 > Get More Skins...** opens the Plexamp skins site.
2. **Load Skin...** installs a skin and switches to it.
3. Pick an installed skin from **Skins > Plexamp 5**; **Remove “name”...** deletes NullPlayer's copy.

The same menu holds **Queue Beside Player**, **Light Theme**, and the **Skin Settings** a skin offers. **Queue Beside Player** only affects skins that have their own queue, which the built-in skin doesn't.

### Winamp Classic Mode

Full `.wsz` Winamp 2.X skin support, with window snapping and docking. The app starts with a native macOS appearance and comes with one original NullPlayer skin (Silver).

- To add a skin, open a `.wsz` file with **Skins > Load Skin...**, or put skin files in `~/Library/Application Support/NullPlayer/Skins/` and select them from the Skins menu.
- **Skins > Get More Skins...** opens the [Winamp Skin Museum](https://skins.webamp.org), which has thousands of community-made skins.
- Scroll over the main window to change the volume in 5% steps, or over the balance slider to change the balance in 10% steps.
- Drag the bottom-right corner (⌥-drag an Audion face) to scale the player from 50 to 300%. **UI Size ▸ Smooth Pixel Art** turns on optional xBR smoothing.

### Nullplayer Original Mode

NullPlayer's own skin engine, with a neon cyberpunk look. Original skins are JSON files and support:

- **Color palette theming**: define 12 named colors and the whole UI adapts
- **Custom PNG image assets**: replace any UI element with your own artwork
- **Procedural grid backgrounds**: configurable Tron-style perspective grids
- **Bloom/glow post-processing**: Metal-based glow effects on bright UI elements
- **Custom fonts**: bundle TTF/OTF fonts or use any system font
- **Animations**: sprite frame cycling and parametric effects (pulse, glow, rotate, color cycle)

The bundled default skin ("NullPlayer-Orange") is palette-driven apart from one gradient background image.

**You can make a skin with a single JSON file.** See [SKINNING.md](SKINNING.md) for the complete guide.

**To install a skin**, put its folder or `.nsz` bundle in the compatibility directory `~/Library/Application Support/NullPlayer/ModernSkins/`, then right-click the player and select it from **Skins > Original**.

### Nullplayer Original-Metal Mode

A hi-fi faceplate look, selected from **Skins > Original-Metal**, with seven finishes: Brushed Steel, Aluminum, Gunmetal, Anodized Black, Brass, Bronze and Copper. Each one restyles the whole player (chrome, panels, sliders, transport and EQ), with a backlit-green LCD for the time and track displays and a spectrum analyzer that matches the finish.

## CLI Mode

`nullplayer` plays, searches and casts your media from the terminal, without opening the app. Its commands are stable and supported, so you can use it in scripts and automation. It can:

- query and search local, Plex, Subsonic/Navidrome, Jellyfin, Emby and internet radio sources
- play from any of them
- send playback to local outputs, to Sonos, Chromecast and UPnP/DLNA devices, and to other Plex players
- cast local, Plex, Jellyfin and Emby video to Chromecast or DLNA TVs
- print query results as JSON with `--json`

```bash
nullplayer --cli [OPTIONS]
```

### Multi-source media control

Pick a source, what to play, and where to play it:

```bash
nullplayer --cli --source plex --playlist "All Music" --cast "Living Room" --cast-type sonos
nullplayer --cli --source local --artist "Courtney Barnett" --output "MacBook Pro Speakers"
nullplayer --cli --source radio --station "Radio Paradise: Mellow Mix" --cast "Kitchen Speaker" --cast-type chromecast
nullplayer --cli --source plex --library Movies --movie "Alien: Romulus" --cast "Living Room TV" --cast-type chromecast
nullplayer --cli --file "/path/to/video.mkv" --cast "Samsung QN90BA 75" --cast-type dlna
```

> **Audio and video scope.** Music playback supports local output, Sonos, Chromecast, and DLNA targets, and Plex music also plays on other Plex players (`--cast-type plex`). Video is cast-only in CLI mode: use `--file` for local video files or `--movie` / `--show` / `--episode` for Plex, Jellyfin, and Emby video libraries. Video requires `--cast` and supports Chromecast or DLNA TV targets; Sonos is audio-only.

### Query commands (print results and exit)

```bash
nullplayer --cli --list-sources                                        # show configured sources
nullplayer --cli --list-libraries --source plex                        # list Plex libraries
nullplayer --cli --list-artists   --source plex --library AD-FLAC      # list artists in a Plex library
nullplayer --cli --list-albums    --source plex --library AD-FLAC --artist "Soundgarden"
nullplayer --cli --list-albums    --source local                       # list local albums
nullplayer --cli --list-tracks    --source local --artist "Rush"       # list tracks
nullplayer --cli --list-genres    --source local                       # list local genres
nullplayer --cli --list-artists   --source subsonic                    # Navidrome/Subsonic artists
nullplayer --cli --list-albums    --source jellyfin --artist "3rd Bass" # Jellyfin albums by artist
nullplayer --cli --list-libraries --source emby                        # Emby libraries
nullplayer --cli --list-playlists --source plex                        # list playlists
nullplayer --cli --list-stations                                       # list internet radio stations
nullplayer --cli --list-queue --source local --radio genre --genre "Reggae"  # print the queue a radio mode would play
nullplayer --cli --list-eq                                             # list EQ presets
nullplayer --cli --list-outputs                                        # list audio output devices
nullplayer --cli --list-devices                                        # list cast devices
nullplayer --cli --search "soundgarden" --source plex --library AD-FLAC  # search a library
nullplayer --cli --list-artists   --source plex --library AD-FLAC --json # JSON output
```

> **Selecting a Plex library.** Plex servers often expose several music libraries (e.g. `AD-FLAC`, `AD-MP3`, `Classical-FLAC`). Pass `--library <name>` to pick one. If you omit it, the CLI uses your last-selected music library; if that is ambiguous it prints the available music libraries so you can choose. Run `nullplayer --cli --list-libraries --source plex` to see the exact names.

### Playback

```bash
# Local library
nullplayer --cli --source local --artist "Courtney Barnett"
nullplayer --cli --source local --album "Dub Side Of The Moon"
nullplayer --cli --source local --genre "Reggae" --repeat-all
nullplayer --cli --source local --artist "Rush" --shuffle

# Local library radio (track|library|genre|decade|artist); track radio scores by tags, --artist disambiguates
nullplayer --cli --source local --radio track --track "Tom Sawyer" --artist "Rush"
nullplayer --cli --source local --radio library

# Plex — pick a music library with --library (omit to use your last-selected one)
nullplayer --cli --source plex --library AD-FLAC --artist "Soundgarden" --album "SuperUnknown"
nullplayer --cli --source plex --library AD-FLAC --artist "AC/DC" --shuffle
nullplayer --cli --source plex --library AD-FLAC --artist "AC/DC" --album "Black Ice" --tuning 432
nullplayer --cli --source plex --playlist "All Music"

# Subsonic / Navidrome (music-only server; --library selects a music folder)
nullplayer --cli --source subsonic --artist "ZZ Top" --album "Eliminator"
nullplayer --cli --source subsonic --artist "ZZ Top" --shuffle

# Jellyfin (--library selects a music library; omit to use the current one)
nullplayer --cli --source jellyfin --library "Music" --artist "3rd Bass" --album "The Cactus Album"
nullplayer --cli --source jellyfin --artist "3rd Bass" --shuffle

# Emby
nullplayer --cli --source emby --library "Music" --artist "ZZ Top" --album "La Futura"
nullplayer --cli --source emby --artist "ZZ Top"

# Internet radio
nullplayer --cli --source radio --station "Radio Paradise: Mellow Mix"
nullplayer --cli --source radio --station "Heart 80s UK"

# Outputs and casting
nullplayer --cli --source local --artist "Augustus Pablo" --output "MacBook Pro Speakers"
nullplayer --cli --source plex --playlist "Recently Added" --cast "Living Room" --cast-type sonos
nullplayer --cli --source plex --library AD-FLAC --artist "Soundgarden" --album "Louder Than Love" --library AD-FLAC --cast "Dining Room" --cast-type sonos

# Sonos multi-room: the first name is the group coordinator, the rest are grouped onto it
nullplayer --cli --source plex --playlist "Recently Added" --cast "Living Room,Kitchen,Office" --cast-type sonos
# (equivalent to --cast "Living Room" --sonos-rooms "Kitchen,Office")
```

### Video casting

Video commands require `--cast` and route to Chromecast or DLNA TV targets. Use `nullplayer --cli --list-devices` to get the exact device names on your network.

Local video files are served through NullPlayer's embedded local media server on port `8765`. If the main NullPlayer app is already open, it may already own that port; quit the app UI or stop the other NullPlayer process before retrying the CLI cast. Videos added with **Add Video Files...** stay at their original file paths; cast them from the CLI with `--file`.

```bash
# Local video file
nullplayer --cli --file "/path/to/video.mkv" --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast
nullplayer --cli --file "/path/to/video.mkv" --cast "Samsung QN90BA 75" --cast-type dlna

# Local video file from Downloads
nullplayer --cli --file "$HOME/Downloads/My Movie.mp4" --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast --verbose
nullplayer --cli --file "$HOME/Downloads/My Movie.mp4" --cast "Samsung QN90BA 75" --cast-type dlna --verbose

# Plex movies
nullplayer --cli --source plex --library Movies --movie "Alien: Romulus" --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast
nullplayer --cli --source plex --library Movies --movie "Alien: Romulus" --cast "Samsung QN90BA 75" --cast-type dlna

# Plex TV episodes
nullplayer --cli --source plex --library "TV Shows" --show "Alien: Earth" --episode "Neverland" --season 1 --number 1 --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast
nullplayer --cli --source plex --library "TV Shows" --show "Alien: Earth" --episode "Neverland" --season 1 --number 1 --cast "Samsung QN90BA 75" --cast-type dlna

# Emby movies
nullplayer --cli --source emby --library Movies --movie "Alien: Romulus" --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast
nullplayer --cli --source emby --library Movies --movie "Alien: Romulus" --cast "Samsung QN90BA 75" --cast-type dlna

# Emby TV episodes
nullplayer --cli --source emby --library "TV shows" --show "Abbott Elementary" --episode "Ava & Fest" --season 5 --number 21 --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast
nullplayer --cli --source emby --library "TV shows" --show "Abbott Elementary" --episode "Ava & Fest" --season 5 --number 21 --cast "Samsung QN90BA 75" --cast-type dlna

# Jellyfin movies and TV episodes
nullplayer --cli --source jellyfin --library "Movies" --movie "Alien: Romulus" --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast
nullplayer --cli --source jellyfin --library "Movies" --movie "Alien: Romulus" --cast "Samsung QN90BA 75" --cast-type dlna
nullplayer --cli --source jellyfin --library "TV Shows" --show "Alien: Earth" --episode "Neverland" --season 1 --number 1 --cast "Chromecast-Ultra-91a086b76d0c422dd9dd9cda078e4911" --cast-type chromecast
nullplayer --cli --source jellyfin --library "TV Shows" --show "Alien: Earth" --episode "Neverland" --season 1 --number 1 --cast "Samsung QN90BA 75" --cast-type dlna
```

DLNA video devices do not report reliable end-of-stream status, so press `q` to stop the CLI when the video ends. Chromecast video exits automatically after playback ends and the cast session is torn down.

### Volume control

Set the initial playback volume at launch:

```bash
nullplayer --cli --source local --artist "Rush" --volume 80
nullplayer --cli --source plex --playlist "All Music" --cast "Living Room" --cast-type sonos --volume 35
```

During playback:

- `↑` increases volume by 5%
- `↓` decreases volume by 5%
- `m` toggles mute

For audio casting, the same CLI volume control path is used for the cast target as well.

### Reference Tuning

Reference Tuning pitch-shifts local output to a selected reference frequency, such as retuning A=440 content to A=432. In the app, use **Playback > Effects > Reference Tuning** for Off, 432 Hz, 440 Hz, or custom source/target Hz. It applies to local files and HTTP streams from Plex, Subsonic/Navidrome, Jellyfin, Emby, and internet radio. It is unavailable while casting because Sonos, Chromecast, and DLNA renderers receive the media URL directly.

CLI overrides are session-only:

```bash
nullplayer --cli --source local --artist "Rush" --tuning 432
nullplayer --cli --source plex --library AD-FLAC --artist "Soundgarden" --tuning 432 --tuning-source 440
nullplayer --cli --source radio --station "Radio Paradise: Mellow Mix" --tuning-offset-cents -31.766
```

### Keyboard controls (during playback)

| Key | Action |
|-----|--------|
| `Space` | Pause/Resume |
| `q` | Quit |
| `>` / `<` | Next / Previous track |
| `→` / `←` | Seek forward / backward 10s |
| `↑` / `↓` | Volume up / down |
| `s` | Toggle shuffle |
| `r` | Cycle repeat (off → all → one) |
| `m` | Toggle mute |
| `i` | Show track info |

For video casting, `Space` pauses/resumes the cast, `→` / `←` seek on the cast session, and `q` stops casting before exiting. Track navigation, shuffle, repeat, mute, and volume controls are audio-only.

### Terminal display

During music playback the CLI shows album art in the terminal. The render mode is auto-detected from the terminal's color support and can be forced:

- default: color half-block art on color-capable terminals (truecolor or 256-color), otherwise a monochrome character-ramp
- `--color-art`: force color art
- `--ascii-art`: force the monochrome character-ramp — use this if your terminal reports color but renders the art as flat blocks
- `--no-art`: disable album art

```bash
nullplayer --cli --source local --artist "Rush" --ascii-art
```

If a terminal misreports its color support (some shell profiles `export COLORTERM=truecolor` globally, making every terminal claim color it can't paint), set a per-terminal default in that terminal's shell profile instead of passing a flag each time:

```sh
export NULLPLAYER_ART=ascii   # or: color, auto (default). Flags still override.
```

Framework log output is suppressed by default so the session stays clean. Pass `--verbose` to keep it for debugging:

```bash
nullplayer --cli --source plex --playlist "All Music" --cast "Living Room" --cast-type sonos --verbose
```

See `nullplayer --cli --help` for the full flag reference.

## Development

See [AGENTS.md](AGENTS.md) for documentation links and key source files.

## Credits

App icon by **Allan Nyholm Nielsen** ([#488](https://github.com/ad-repo/nullplayer/issues/488)).

Default Winamp Modern skin, **iTunes Miniplayer**, by **[spacecowgoesmoo](https://github.com/spacecowgoesmoo)** ([Old-iTunes-Miniplayer](https://github.com/spacecowgoesmoo/Old-iTunes-Miniplayer), [#540](https://github.com/ad-repo/nullplayer/issues/540)).

## Privacy

NullPlayer does not collect or transmit personal data to the developer. Playback
and usage history is stored only in the app's local SQLite database. See the
[Privacy Policy](PRIVACY.md) for details about local storage and user-directed
network features.

## License

This project is open source. Because it bundles GPL-licensed components
(aubio, the PeppyMeter meter templates and the FaceKit port), the combined application is
distributed under the terms of the **GNU GPL v3.0 only**. (The video engine
is VLCKit/libVLC, which is LGPL — see below.)

NullPlayer's own code also carries an additional permission under GPLv3 section 7 that allows
distribution through app stores such as the Mac App Store. It does not cover the third-party
components, which keep their own licenses. See [LICENSE](LICENSE).

The **NullPlayer** name, logo, icon, and other brand identifiers are not licensed
for use by modified distributions. Forks, derivative works, and redistributed
builds must use a different application name and replace or remove NullPlayer
branding from user-facing product names, bundle names, bundle identifiers,
executable names, icons, and public marketing materials unless they have prior
written permission. Accurate attribution such as "based on NullPlayer" is allowed
when it does not imply endorsement.

The full text of every third-party notice ships inside the app bundle at
`Contents/Resources/ThirdPartyLicenses/` (aggregated in `ThirdPartyNotices.txt`,
with the individual license texts alongside it). `scripts/build_dmg.sh` runs
`scripts/validate_notices.sh` to fail the release if any bundled dependency is
missing its notice. See [docs/third-party-notices.md](docs/third-party-notices.md)
for the refresh process and `scripts/third_party_components.tsv` for the
authoritative component/version/license list.

Bundled third-party components:

**Swift packages (compiled into the binary)**
- **SQLite.swift** (MIT) + **swift-toolchain-sqlite** (Apache-2.0) / **SQLite** (public domain) — media library
- **ZIPFoundation** (MIT) — `.wsz`/`.nps`/`.wmz` and Audion face `.zip` extraction
- **AudioStreaming** (MIT) — streaming audio engine
- **FlyingFox** (MIT) — local HTTP server for casting

**Bundled frameworks / dynamic libraries**
- **VLCKit / libVLC** (LGPL-2.1+) — video playback engine (MKV/MP4/etc.)
- **libprojectM** (LGPL-2.1) — ProjectM/MilkDrop visualizations
- **aubio** (GPL-3.0) — BPM/tempo detection, compiled into the app from source
- **libogg** (BSD-3), **libvorbis** (BSD-3) — audio codecs

**Native ports (compiled into the binary)**
- **vis_classic** (MIT) — Winamp AVS classic port
- **Geiss** (BSD-3) — Geiss visualization port
- **Tripex** (MIT) — Winamp-era visualization port by Ben Marsh
- **Advanced Visualization Studio / libavs** (BSD-3) — AVS engine, from [grandchild/vis_avs](https://github.com/grandchild/vis_avs), with its vendored **EEL2** (Zlib), **nlohmann/json** (MIT), **stb_image** (MIT), and **pevents** (MIT); **sse2neon** (MIT) for arm64
- **Goom** (LGPL-2.1) — the Goom2k26 visualizer core, from [j3k0/goom](https://github.com/j3k0/goom); Goom by Jean-Christophe Hoelt and Guillaume Borios
- **Goom 2k4** (LGPL) — the original goom2k4-0 core, for the 2k4 effect; Goom by Jean-Christophe Hoelt and Guillaume Borios
- **Corona** (GPL-2.0-or-later) — libvisual's port of the Sonique visualizer, from [Libvisual/libvisual](https://github.com/Libvisual/libvisual); Corona by Richard Ashburn, libvisual port by Jean-Christophe Hoelt and Dennis Smit
- **Smear** (BSD-style, with a source-access clause) — Smear 1.2 for Sonique and its scripts, from [the XMPlay support site](https://support.xmplay.com/files/11/smear.source.zip?v=791201); copyright Michael Landers and Samuel Graenacher
- **FaceKit** (GPL-3.0-or-later) — Panic's Audion face viewer, adapted
- **Nullsoft FFT** (BSD-3) — spectrum analysis

**Fonts & assets**
- **Departure Mono** (SIL OFL-1.1) — bundled font
- **MilkDrop / projectM presets** — community-authored (attribution in preset filenames)
- **AVS presets** — the presets shipped with upstream vis_avs (attribution in preset filenames)
- **PeppyMeter meter templates** (GPL-3.0) — analog VU meter artwork, from [project-owner/PeppyMeter](https://github.com/project-owner/PeppyMeter)
- **Viridis colormap** (CC0 / public domain) — spectrogram color ramp, by Stéfan van der Walt and Nathaniel Smith
- **Bundled skins** — original NullPlayer assets
