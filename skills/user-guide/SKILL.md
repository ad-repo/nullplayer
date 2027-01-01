---
name: user-guide
description: User-facing features, menus, keyboard shortcuts, and functionality overview. Use when documenting features, understanding user workflows, or explaining capabilities to users.
---

# NullPlayer User Guide

A faithful recreation of Winamp 2.x for macOS with Plex/Jellyfin/Subsonic integration, ProjectM visualizations, and casting support.

## System Requirements

- **macOS 14.0 (Sonoma)** or later
- Internet connection (for streaming and skin downloads)

## Core Features

### Skins menu

Every family's submenu (Classic, Original, Modern, Media Player, Audion Faces, Sonique, AIMP, Plexamp) lists its
installed skins, in A–Z submenus once a list passes 40. **Group Skins Alphabetically** in any family
turns that off for all of them (on by default, remembered).

### Windows Media Player skins

Fresh installs start in NullPlayer's app-authored Windows Media Player mode. Use **Import WMZ…** on
the unskinned player or **UI > Windows Media Player > Load Skin...** to install a user-supplied
`.wmz`; **Get More Skins...** opens the Internet Archive's WMP skins collection. The same menu selects
installed skins and authored views, and **Remove “name”...** deletes the selected installed copy and
returns to the unskinned player. **Windows > Window Shadows** (on by default) gives skin windows a
soft macOS-style drop shadow that follows the skin's own shape. Existing users keep
their saved Classic, Original, Original-Metal, or WMP choice after upgrading. See
`skills/wmp-skin-guide/reference/user-guide.md` for recovery and security limitations.

### Audion faces

**Skins > Audion Faces** wears Panic Audion faces (a folder of `index.json` + PNGs). **Get More
Faces...** opens Panic's download page; **Load Face...** installs a face folder or a `.zip` of them
(Panic's archive) and switches to it; installed faces are listed in the same menu. **Remove
“name”...** deletes the installed copy. Every face button works: the menu button toggles the
playlist, the mode button the Library Browser, eject is Open Files…, info shows track or face
credits, volume and the clock open sliders. NullPlayer's windows take their colours from the face.
See `skills/audion-face-guide/reference/user-guide.md`.

### Sonique skins

**Skins > Sonique** wears Sonique 1.x `.sgf` skins. **Get More Skins...** opens the Internet
Archive's Sonique collection; **Load Skin...** installs an `.sgf` and switches to it; **Open Skins
Folder...** shows the installed copies; installed skins are listed in the same menu. **Remove
“name”...** deletes the installed copy. With no skin installed, NullPlayer's own built-in Sonique
skin shows; it also supplies any part a skin omits. The window has Sonique's three modes —
navigator, mid and small — switched by the skin's balls or **Skins > Sonique > Mode**. The
navigator's menu screen opens the Playlist Editor, Library Browser and NullPlayer's windows; its
visual mode screen hosts the effects (Spikes, Bars, Ambience, Cava, vis_classic), stepped by the
up/down rocker, which elsewhere pages an open Playlist Editor; **audio controls** and the
Equalizer menu item open the equalizer in the display (a curve to drag, an on/off box, presets, and *spline tension*: a slider pulls its neighbours along, on by default) and the drawer's
sliders, instead of a separate window. The drawer's amp, balance and pitch knobs
show the current preamp, balance and speed but cannot be turned. See `skills/sonique-skin-guide`.

### Plexamp skins

**Skins > Plexamp 5** wears skins made for Plexamp 5: a `.plexampskin` bundle or a bare `skin.json`.
**Load Skin...** installs one and switches to it; **Get More Skins...** opens the skins site
(caldera.homes/music/skins), whose skins download as `.plexampskin`; **Open Skins Folder...** shows the
installed copies; **Remove “name”...** deletes the installed copy. With none installed, NullPlayer's own
simple Plexamp skin shows. The player is one window you size freely; the skin lays itself out for that
size, and wears its landscape layout once the window is wider than tall. Its keys, seek bar, volume and
dials drive playback. The skin's own play queue, the playing track and up to 30 either side, sits in a
column beside a wide player; with **Queue Beside Player** off, or in a tall window, it is below, reached
by scrolling or the skin's queue key, unless the skin sets its place itself. The **Playlist Editor** shows
the whole list, and is the only queue with the built-in skin, which has none. **Light Theme** asks
for a skin's light colours; a skin made only dark, the built-in one included, stays as it is. **Skin
Settings** holds the options a skin offers. **Skin Sounds** (on by default) lets the skins that have them click and
clunk under your keys and dials, at the Mac's alert volume.
**Shape** (also at the top of the player's right-click menu, in **Windows**, and on the Shape button that appears with the
pointer over the player (beside the traffic lights in Boxed, in the bottom-right bar of a shaped player); **⌥⌘]** and **⌥⌘[** step through them) gives the skins' windows a shape, one for all of them; with **Same Shape for All Skins** off, each skin keeps
its own. **Boxed** is the ordinary window. **Unboxed**
drops the window and the skin's background: its record, keys and words sit on the desktop, and clicks between them go to
what is behind. Drag any part of the skin that isn't a control to move it; with the pointer over it, a small bar on the
skin, near its bottom right, has minimize, Shape and a corner that resizes. Any shape is also resized by dragging its own visible edges and corners
(Gatefold's folding page only by its corners). Unboxed is greyed out for a skin that is one picture from
edge to edge (Bleeding Edge, Splat), and so is Diorama.
**Song-shaped** puts the player inside an outline made of the playing track's loudness, clockwise from the top; the played
part is lit, and a click or drag on the outline seeks. A radio stream gets a plain ring. **Solid** makes the player a thick slab with the queue on its back: drag it to turn it,
double-click it (or **Shape ▸ Turn Over**, or a skin's own queue key) to flip it. **Gatefold** makes it a record's sleeve, the
player on the left half and the queue on the right: click it anywhere that isn't a control to shut it to the album's cover,
with the artist and title down its spine (scrolling when long), and again to open it. Drag the queue page by its outer edge to fold it, left over the player or right round behind it (a short drag is enough: let go, it goes on by itself), and folded, drag the outer edge either way to open it. Drag
anywhere else to turn the whole sleeve. A skin with no queue of its own shows the cover in its place. **Scatter** cuts the player into pieces: drag each
anywhere, and it stays there for that skin (**Shape ▸ Reset Pieces** puts them all back where they started). Rest the pointer on a piece and click the ✕ on its corner to close it; **Reset Pieces** brings it back. **Shape ▸ Unbox the Pieces** takes the background off them. **Diorama** makes the background a thick board with the
player and its queue standing out in front of it, and the cover on its back: drag it to turn it, double-click it (or **Shape ▸ Turn Over**) to flip it. The small bar moves any shape; so does
⌘-drag anywhere on Solid, Gatefold, Diorama and Scatter, where a plain drag does something else.
NullPlayer's own windows take their colours from the skin.
See `skills/plexamp-skin-guide`.

### cPro-Cube

**Skins ▸ cPro-Cube ▸ Switch to cPro-Cube** puts six ClassicPro (cPro) `.wal` skins on the faces of one cube.
The face in front is a full player; drag the scene, a skin's title bar or ⌥-drag anywhere to turn
it, flick to spin it, or press ⌘-arrow for a quarter turn. ⌘-drag moves the window; it opens in the
middle of the screen, and **Center on Screen** in the cPro-Cube menu puts it back there. **Face N** in
the same menu picks each face's skin; one skin can be on several faces, each with its own settings,
and with fewer than six cPro skins installed they repeat to fill the cube. With none installed,
Switch to cPro-Cube explains what is needed and offers **Get Skins...** and **Open Skins Folder**.
Like every family's menu it has **Get More Skins...**, **Open Skins Folder...** and **Group Skins
Alphabetically**; hovering a Face N item turns the cube to that face. **Zen Mode** fills the screen with a
visualizer of its own (separate from the cube's) and floats the cube over it; click it for its keys,
right-click for its menu, Escape to leave. **Idle Rotation** (Off, Very Slow, Slow, Medium) turns
the cube on its own after 30 seconds without input anywhere, on a random path each time; any input
stops it on the nearest face.
**Windows ▸ UI Size** sizes the cube (a skin that cannot go that small keeps the cube a little larger); skin
resize handles and shade buttons do nothing on the cube.
Every face keeps playing while it turns, and the faces share one Media Library and one visualizer;
each face keeps its own open tab and its own library view (Artists, Albums, Data…).

### Window Toys

**Windows ▸ Window Toys**, and in the player's right-click menu: **Marble Mode** (⇧⌘M), **Balloon Mode** (⇧⌘B) and **Tamagotchi Mode** (⇧⌘T).
One is on at a time; it and Window Toys are ticked. Right-click a marble, balloon or the egg for that mode's own menu, with the player's whole menu under
**NullPlayer** at its end.

### Marble Mode

**Windows ▸ Window Toys ▸ Marble Mode**, or the player's right-click menu, in every skin mode. **Drop Marbles Now** (**⇧⌘M**, again to
bring them back, while NullPlayer is the front app) turns each open window into a marble that goes on playing that
window, visualizers included (not video or a web page; with Reduce Motion on, a still picture); drag to toss, right-drag or ⌥-drag to turn one where it stands
(flick to leave it spinning), double-click any marble (or click the Dock icon, or open
an audio file from Finder, or **Bring Windows Back**) to restore them all. **When Idle** ▸ Now, Off, or after 1, 5, 10 or 30 minutes without input to
NullPlayer; it waits while video plays, a window is full screen or a dialog is open. **Marble Style** ▸ Glass,
Full Face (the window fills the marble, its long side cut off), Cat's-Eye, Steel. **Marble Size** ▸ Extra Small, Small, Medium, Large. **Tilt With This Mac** (Apple silicon
MacBooks): gravity follows the Mac. The Dock blocks marbles, and lifts those above it when it slides in.
**Next Game** (**⇧⌘G**, while NullPlayer is the front app, which grabbing a marble makes it; drops the marbles if they are not out) or **Game** ▸ Off, Hoops, Bubble Pop puts a game among the marbles, with
the score and the saved hi-score at the top of the screen, as on an arcade machine; it has no clock. **Hoops**: a tossed marble that falls through the hoop scores 100, or 200 off a wall or the top, and the
hoop moves; let go within 150 points of it, it scores nothing. **Bubble Pop**: the first bubble of a toss scores 100, the second 200 and so on; popped ones grow back. With Reduce Motion on, a score brings only still words.
See `marble-mode`.

### Balloon Mode

**Windows ▸ Window Toys ▸ Balloon Mode**, or the player's right-click menu, in every skin mode. **Release Balloons Now** (**⇧⌘B**, again to bring
the windows back, while NullPlayer is the front app) turns each open window into a coloured balloon, with that window
live on its front, which rises and gathers under the menu bar. Everything else is as in Marble Mode: toss, turn (right-drag or ⌥-drag; flick to spin, after which it rights itself), double-click to restore,
**When Idle**, **Balloon Size**, each set apart from the marbles'. **Balloon Style** ▸ Latex, Foil, Hot Air (striped, with a basket). **Helium Lift** ▸ Slow, Medium, Fast: how fast they rise.
**Inflation** ▸ Full (to the top), High, Half, Low, or Mixed Heights (each its own): how high they float; below Full they drift about there. **Tilt and Breezes From This Mac** (Apple silicon MacBooks): they rise to the highest side, and moving the
Mac makes a wind that blows them the other way, stronger the faster it moves. See `marble-mode`.

### Tamagotchi Mode

**Windows ▸ Window Toys ▸ Tamagotchi Mode ▸ Turn Into Tamagotchi**, or the player's right-click menu, in every skin mode. The windows give way
to one egg: drag it anywhere, right-click for its menu (the player's own menu is under **NullPlayer** in it), double-click the shell to bring the windows back. It
hatches after 30 seconds of music, rocking and cracking as it gets there. After that it eats whatever you listen to, as it plays, in the
mode or out of it; a finished track also cheers it up, and a video feeds it once it ends. Notes are its food, hearts its mood; both run down while it is awake (7:00 to 23:00). With nothing to eat
for 4 days it is sick, which any meal cures; after 7 it dies. The left button shows its stats, the middle one greets it (or
starts a new egg once it has died), the right one goes back. **Rename…**; **Pet Sitter** stops its time while you are away;
**Pet ▸ Add Pet…** takes a pet in the Codex pet format (a folder or .zip with `pet.json` and a sprite sheet); **Egg Size** ▸ Small, Medium, Large; **LCD Look** off shows
it in full colour. See `tamagotchi-mode`.

### Viz Cube

**Windows ▸ Viz Cube** (or **Visuals ▸ Visualizations ▸ Viz Cube**), in every skin mode, puts six
visualizations on the faces of a cube in a window of its own, in place of the Visualizations
window: opening either closes the other. Drag to turn it, flick to spin it, ⌘-arrow for a quarter
turn, ⌘-drag to move it. The face in front plays live; ↑/↓ change its engine and ←/→ its preset,
and its right-click menu is that face's own visualization menu. The **Viz Cube** menu picks each
face's engine (**Face N**; hovering one turns the cube to it), **Idle Rotation** and
**Center on Screen**. Its engines are its own and never change the Visualizations window's. It
reopens at launch if it was open at quit.
**Windows ▸ UI Size** sizes the cube (on a screen too short for it, the cube is cut to fit). Every face keeps
playing while it turns. See `skills/cube-mode`.

### Windows

| Window | Description | Toggle |
|--------|-------------|--------|
| **Main Window** | Primary player with transport controls | Always visible |
| **Playlist Editor** | Track list and playlist management. Rows read `Artist - Title`; the right-click menu's **Show Artist** / **Show Album** toggles choose the fields, the same in every skin family (Classic, Original, `.wal`, and a `.wmz` skin's `<PLAYLIST>` pane); an AIMP skin's own playlist adds **Show Track Details** (on by default: the track number, a second line with the format and size, and the rating; off, one line a track). In every family the playing row scrolls when it is too long to fit. Every family follows the playing track on a track change and after a skin change, and with shuffle on it centres it in the list. While its window is not the focused one, the selection dims in every family but `.wal`, and the Library Browser's does too: the selection fill at half strength and its text halfway back to the row colour (`ui-guide` § *Unfocused selection*). A `.wal` skin draws the inactive selection colours it declares instead, and keeps its selection unchanged where it declares none; that pair shows in its fallback Library Browser, while its fallback Playlist keeps the same look in both states. Dragging a row reorders the queue in Classic, Original and `.wal`: the selection moves with the pointer row by row, keeping its order and its gaps, and the playing track keeps playing (`AudioEngine.moveTracks`, `App/PlaylistRowDrag.swift`). A plain press inside a multi-row selection keeps it for the drag and collapses it on a release that moved nothing. Where a row is also the window's handle — an Original playlist with its title bar hidden, as every docked one is — only a press on an already-selected row drags tracks; any other row drags the window. Classic has two **Playlist Style**s (right-click → **Playlist Style ▸**, stored as `classicPlaylistStyle`): **Winamp Classic**, the default, is the standard Winamp 2 playlist editor — PLEDIT's ADD / REM / SEL / MISC / LIST OPTS buttons, mini transport, scrollbar, running time (`selected/total`) and track time, with rows in the skin's PLEDIT.TXT font and the Winamp hotkeys below; **NullPlayer** is the thin-border window with no bar. Other families' fallback playlist and the embedded one keep the NullPlayer look (`Windows/Playlist/PlaylistView+WinampStyle.swift`, `Windows/Playlist/ClassicPlaylistStyle.swift`). Original and Classic's NullPlayer style draw no ADD / LIST bar, so their right-click also carries **Add ▸** (Add URL, Add Directory, Add Files — each appends to the queue, and starts playback only on an empty one) and **Playlist ▸** (New, Save, Load); Save writes an `.m3u` that keeps a stream's full URL. In every family that right-click also has **Open Playlist ▸** below Play: the playlists of the source the Library Browser is on, by letter past 25, the open one checked; choosing one replaces the queue and plays it. A source without playlists has none, though the first menu can say **Loading…**, then **No Playlists**. Code: `App/PlaylistRowFields.swift`, `App/PlaylistMenuBuilder.swift`, `App/SourcePlaylistMenu.swift` | PL button or context menu |
| **Equalizer** | Classic 10-band EQ or modern 21-band EQ with presets | EQ button or context menu |
| **Equalizer Studio** | Makes and edits EQ profiles (see *EQ Profiles* below). Wears each skin family's own window frame and title bar, snaps and docks with the other windows, resizes (never below its default size), and draws a Console or Boutique DSP faceplate in the skin's colours. Stays open, restyled, across a skin-family switch | Windows menu, or **Assign EQ Profile ▸ Equalizer Studio…** |
| **Spectrum Analyzer** | Large spectrum visualization | Context menu or Window menu |
| **Audio Analyzer** | Friture-style multi-pane analyzer (Scope, Levels, Spectrogram, Octave, Pitch, Delay) | Context menu or Window menu |
| **PeppyMeter** | Skinnable analog VU meter — needle/bar meters that track left/right levels; right-click to pick a meter or enable Random | Context menu or Window menu |
| **Art** | The playing track's cover — click to rate, double-click to step through a file's embedded pictures, **V** for 30 audio-reactive effects, **F** for fullscreen; right-click for the effect, intensity and rating menus. Opens under the player, shaped to the cover | AR button (Original), Windows menu |
| **Flow** | Live network throughput meter — download/upload views with interface selection | Context menu or Window menu |
| **Lyrics** | The playing track's lyrics (see *Lyrics* below). Timed lyrics follow playback, the current line bright and centred | Windows menu |
| **Library Browser** | Browse Plex/Jellyfin/Subsonic/Emby and local media. The source bar shows the item count after the library name, e.g. *Music (1110 items)*. Three icons before refresh (**F5**; a refresh icon in Original) switch between **List**, **Flow** (Cover Flow) and **Tiles** (art grid; click selects, double-click or Return plays or opens, **‹ Back** returns, right-click gives the row's menu); the choice is remembered. Opening an album in Flow or Tiles shows its screen: cover, details, the album's star rating, review, **▶ Play** and its tracks with their ratings over the artist's picture (click a star to rate, the current one to clear); **‹ Artists** beside **‹ Back** returns to the artists when it was opened from one. Right-clicking a cover (Flow, Tiles, the album screen) offers **Open in Art Window**, which shows it in the Art window until the playing track changes. Any artist's picture — local, Plex, Jellyfin, Emby or Subsonic — and any YouTube channel's or radio station's can be overridden: right-click it for **Set Artist / Channel / Station Image...** (any image file) or, for artists and channels, **Find … Image Online** (Deezer — it shows every artist online with that name, each photo with its album and fan counts; click the right one, then **Use Image**, or **Cancel** to change nothing). Each server's artist has its own override, kept in NullPlayer and never written to the server; **Remove … Image Override** goes back to the source's own picture, or a local artist's first album cover | Logo button or context menu |
| **Visualizations** | Visualization engine host for ProjectM, Geiss, Tripex, AVS, Goom, Corona, Smear, NullPlayer-Fractal and NullPlayer-Fluid (consistently labeled "Visualizations" in menus and window chrome) | VZ button, Windows menu, or context menu |

In every UI mode — Classic, Original, Original-Metal, and Winamp Modern — **Windows > Play History** opens the **Data** tab inside the Library Browser instead of a separate window. The Data tab shows:
- **Listening heatmap** — daily listening over the last year, in the current skin's colours (and the colour theme's, for Winamp Modern and Windows Media Player skins)
- **Play Time** summary (day/week/month/year/all-time)
- **Top Artists** (music only)
- **Top Movies** and **Top TV Shows** (separate sections; TV groups by show name)
- **Genre** breakdown (music and video; excludes radio)
- **Sources** breakdown (music and video; excludes radio — a note directs to the Internet Radio section below)
- **Output Devices** breakdown (which speaker/cast device was active; cast sessions record Chromecast/Sonos/DLNA device name)
- **Content Types** donut chart (Music / Movies / TV Shows / Radio / Video)
- **Internet Radio** section — total listen time + Top Stations ranked by play count and listen duration
- **Plays Over Time** time series

All charts are interactive filters — clicking a segment narrows all other charts to that slice. The **Now Playing…** context menu item shows rich track info (album artist, year, track number, genre, play count, rating, file path, etc.) fetched live from the server for Plex/Subsonic/Jellyfin/Emby tracks.

### Top Menu Bar

Global controls are also available from the macOS top menu bar:

- `Windows`
- `UI`
- `Playback`
- `Visuals`
- `Libraries`
- `Output`

`nullPlayer > Check for Updates…` asks GitHub for the latest release; if it is newer than the running
version, **Download** saves its `NullPlayer.dmg` to Downloads (progress in the activity panel) and
opens it, ready to drag into Applications (Homebrew users can `brew upgrade nullplayer` instead).
Nothing installs itself, and the item is absent from the Mac App Store build.

The updater chooses the DMG by build architecture, not by the Mac's hardware: an Intel build, including one running under Rosetta on Apple Silicon, is offered `NullPlayer-Intel.dmg`, which is experimental; an Apple Silicon build is offered `NullPlayer.dmg`. It never switches a user to the other build, and an Intel build never falls back to the Apple Silicon DMG. Its label in the app is not shown; the download pages and release notes carry it.

`Output > Sonos` supports persistent-open room checkbox selection (same behavior as the context menu Sonos submenu).

`Libraries > YouTube > Rip URL…` opens the Stream Ripper window (paste a URL → audio or MP4 video); see Output Devices & Casting below.

`Libraries > Missing Album Art` picks what the library's Flow, Tiles and album screens draw for an item
with no art, in every skin: **Default CD**, or **Choose Image...** for a picture of your own.

### Window Docking

Windows automatically snap together when dragged near each other:
- Edge-to-edge snapping
- Screen edge snapping
- Group minimize (attached windows minimize together)
- **Lock Connected Windows / Unlock Connected Windows** toggle (context menu) controls whether connected windows always move as a group
- **Snap to Default** (context menu) resets all windows

**Drag behaviour:**
- **Quick drag** (release mouse within ~400 ms of clicking): the dragged window detaches from its group and moves alone; other connected windows stay put
- **Hold then drag** (hold ≥ 400 ms before moving): all connected windows move together as a group
- **When connected windows are locked**: hold timing is bypassed and drags always move the whole connected group
- Connected peers show a brief highlight overlay at mouseDown to preview which windows will move together

### Compact Mode

**Compact Mode** collapses NullPlayer to a single menu-bar app. Toggle it from the main window's right-click context menu (**Compact Mode**) or the `Windows` top menu — available in **every UI family**. When enabled:

- The Dock icon is hidden (the app switches to an accessory/menu-bar app) and a **NullPlayer status-bar item** appears in the menu bar. Clicking it reveals the single compact window; its menu also has **Exit Compact Mode**.
- Left-clicking the status-bar item toggles the compact window shown/hidden. Right-clicking opens the Compact Mode menu.
- The compact window opens at the top-right of the screen, aligned directly below the menu bar with no extra gap.
- The sole window is the **Library Browser** with a stripped-down player bar embedded across the top (transport, seek + time, a scrolling title marquee, and volume), built from the active UI's own components (classic skin sprites in classic, modern controls in modern).
- All other windows (Main, EQ, Playlist, Spectrum, etc.) are hidden; their prior visibility is remembered and restored when you exit. **Exceptions:** the video player and debug console windows are allowed in Compact Mode — a playing video stays visible on entry, videos opened while compact (e.g. a downloaded YouTube video) appear normally, and an open debug console remains visible.
- Exiting restores the Dock icon, the macOS menu bar, and the previously open windows.

### Compact Window

**Compact Window** opens the same compact Library Browser mini-player as a normal free-floating window. Toggle it from the main window's right-click context menu (**Compact Window**) or the `Windows` top menu. It is mutually exclusive with menu-bar Compact Mode.

- NullPlayer stays a regular app: Dock icon and menu bar remain visible.
- Only the main window is hidden. Playlist, EQ, Spectrum, Library, Visualizations, video, and other windows stay where they are.
- The compact window uses normal window level so it can sit behind other apps; enabling **Always on Top** raises it like the other app windows.
- Drag it from the compact player bar or the browser area. Playback controls, seek, volume, close, and minimize keep their normal click behavior.
- The window remembers its last frame and can restore across launches. Returning to NullPlayer from another desktop or fullscreen app focuses Compact Window instead of reopening the hidden main window.

### Main Window Elements

| Element | Description |
|---------|-------------|
| **Time Display** | Single-click toggles elapsed/remaining; double-click cycles timer number systems in Original and Original-Metal UI |
| **Track Marquee** | Scrolling song title/artist, with album art thumbnail when available |
| **Bitrate** | Track bitrate in kbps |
| **Sample Rate** | Audio sample rate in kHz |
| **Stereo Indicator** | Shows mono/stereo status |
| **Cast Indicator** | Shows when casting to external device |
| **Spectrum Analyzer** | Real-time frequency visualization |

### Playback Menu: Timer

`Playback > Timer` unifies main-window timer options:

- `Elapsed` / `Remaining` choose the time basis
- `Number System` is modern-only
- `Default (Decimal)` restores the current default behavior
- Additional modern timer number systems include Arabic-Indic, Extended Arabic-Indic, Devanagari, Bengali, Thai, Fullwidth, Octal, and Hexadecimal

### Sliders

- **Position Bar**: Seek through track
- **Volume Slider**: Adjust playback volume (0-100%)
- **Balance Slider**: Pan audio left/right
- **Tooltips** (Classic): rest the pointer on a button or slider of the main window, equalizer or playlist for its name, its key where it has one, and a slider's value.
- **Scroll wheel** (Classic): over the balance slider, steps balance 10%; anywhere else on the main window, steps volume 5% (the ↑/↓ step). Trackpad momentum is ignored.
- **Scroll wheel** (Original, Original-Metal, Audion, Sonique): anywhere on the player window, steps volume 5%.
- **Scroll wheel** (Windows Media Player): over a list, scrolls it; anywhere else on the player window, steps volume 5%.
- **Scroll wheel** (Plexamp): scrolls the queue or the page where the skin has one there; over a dial or a volume control, turns it; anywhere else, a mouse wheel steps volume 5% and a trackpad pulls the player.
- **Scroll wheel** (Winamp Modern): over a list, scrolls it; anywhere else on the player window, steps volume 5%, unless the skin's own scripts take the wheel.
- **Windowshade** (Classic): the title bar's roll-up button, or a double-click on the title bar, rolls the main window, equalizer or playlist up into a thin strip; the same again rolls it down. The NullPlayer playlist style has no roll-up button, so there only the double-click rolls the playlist up; its strip has the button to roll it down.

### Transport Buttons

Previous, Play, Pause, Stop, Next

### Toggle Buttons

- **EQ**: Show/hide Equalizer
- **PL**: Show/hide Playlist

Classic UI's clutterbar (the O A I D V strip at the main window's left edge): **O** opens the options menu, **A** toggles Always on Top, **I** shows Now Playing info, **D** toggles 200% UI Size, **V** opens the Visuals menu. A and D stay lit while on.

Original and Original-Metal UI add: **HT** (Hide Title Bars), **CP** (Compact Mode), **VZ** (Visualizations), **FL** (Flow), **PM** (PeppyMeter), **AR** (Art), **SP** (Spectrum), **AA** (Audio Analysis), **WV** (Waveform), **LB** (Library)

## Media Sources

**One play menu everywhere**: right-click a track, album, artist, playlist, playlist entry, local folder,
movie, episode, season or show in the Library Browser, from any source, for **Play** · **Play and Replace
Queue** · **Play Next** · **Add to Queue**, then that row's own items (Rate, Edit Tags, Start Radio, Cast to…,
Expand…). Play Next and Add to Queue start playback when the queue is empty. An artist plays album by album,
oldest first; a show season by season. A queued video plays in the video player when the queue reaches it.
Double-clicking a movie or episode still opens it straight in the video player, outside the queue. Radio
stations keep their own menus. Code: `App/TrackVerb.swift` (verbs, menu) and `App/LibraryPlayable.swift`
(row → tracks).

### Plex Integration
- Browse music, movies, and TV shows
- Album artwork and metadata
- Radio features (Track/Artist/Album/Genre/Decade/Rating/Hits/Deep Cuts)
- Play counts: the server counts a song about halfway through; a film in the video window is marked
  watched at 90% or the end, after at least 60 seconds of play; a film cast from outside that window
  gets no such mark from NullPlayer
- Video playback with casting

### Jellyfin Integration
- Browse music and video libraries
- **Library selector** in status bar: click "Lib:" to switch library. Mode-aware — shows music library picker in music tabs (Artists/Albums/Tracks/Plists) and video library picker in Movies/TV tabs. "All" option browses across all libraries.
- Rating scale: 0-100% (0-10 internal)
- Scrobbling (50% or 4 minutes for audio, 90% for video)

### Navidrome/Subsonic
- Browse artists, albums, playlists
- **Music folder selector** in status bar: click "Lib:" to filter by music folder. "All" shows content from all folders.
- Token authentication
- Scrobbling (50% or 4 minutes)
- Casting support via proxy

### Emby Integration
- Browse music and video libraries
- **Library selector** in status bar: click "Lib:" to switch library. "All" browses across all libraries.
- Rating scale: 0-100% (0-10 internal, multiply/divide by 10; 1 star = 20)
- Scrobbling (50% or 4 minutes for audio, 90% for video)
- Casting support via proxy (stream URLs have no file extension)

### Internet Radio
- Shoutcast/Icecast streaming, and HLS (`.m3u8`) stations: MPEG-TS, packed AAC/MP3 or fMP4 (CMAF) AAC segments, AES-128 encryption included (not when the init section is encrypted), best-bandwidth variant (not FairPlay / SAMPLE-AES)
- Live song metadata (ICY, HLS ID3 tags and `#EXTINF` titles, SomaFM fallback when ICY is missing)
- The playing song's cover (iTunes Store lookup of the "Artist - Title" stream title) in the Art window, skin album art and macOS Now Playing; the station logo otherwise
- Auto-reconnect on disconnect
- Large bundled global station catalog (including full SomaFM channel set)
- Curated regional additions (African, Caribbean, South American, European, Indian, Thai) plus expanded jazz streams
- Station management (add/edit/delete/import)
- Internet-radio-only folder organization (smart folders + custom folders)
- 5-star station ratings (persisted per station URL)
- Casting to Sonos
- **Play history tracking** — listen sessions are recorded with pause-aware duration; visible in the Data tab Internet Radio section (total listen time + top stations). Sessions shorter than 1 second are discarded. Long sessions checkpoint every 30 minutes.
- Playback Options now groups all source histories under a single **Radio History** submenu

### YouTube
Library Browser → **Source: YouTube**. Subscribe to channels (**+ADD**, or find them by name in the
**Search** tab) and expand one to list its uploads. In **Flow** and **Tiles** each channel is a card, and
opening one shows its videos as cards; a card shows a spinner while its videos or its download are
on the way, with the download's percentage. Needs `yt-dlp` and `ffmpeg`. Details: `youtube-source`.
- **A video's menu** (right-click): **Audio ▸** and **Video ▸**, each with the library's four play
  verbs (Play · Play and Replace Queue · Play Next · Add to Queue). That form downloads first if it isn't on disk
  (row spinner), then plays or queues. A video can have both its audio and its video downloaded;
  `♫` marks a row whose audio is on disk and `▶` one whose video is (both when both are), in the
  Channels tab and the Local search alike. Below: **Show in Finder**, **Remove Audio File**, **Remove Video
  File** (only what is on disk).
- **Double-click / Enter** plays the video's one downloaded form (audio in the player, video in the
  video window); with both forms, or none, it opens the menu above.
- **Local search finds YouTube too**: Source: Local → **Search** lists a **YouTube** section after
  Tracks — subscribed channels whose name matches and downloaded videos whose title matches. A
  download already listed under Tracks (download folder also a watch folder) isn't repeated.
- **Libraries → YouTube**: **Set Download Folder…**, **Audio Format** (FLAC, ALAC, MP3 320/256/192/128,
  AAC 256/192/128, Original AAC, Original Opus), **Video Quality** (360p–2160p 4K, Best Available),
  **Videos per Channel** (50/100/200/500), **Rip URL…**
- Downloads go to `<folder>/<Channel>/<Title> [<id>].<ext>`, play locally, and cast like local files.

### Local Files
Drag & drop or use File menu. Supports: MP3, M4A (AAC, ALAC or Opus), AAC, WAV, AIFF, FLAC, OGG, ALAC.
A bare `.opus` (Ogg Opus) file is not supported.

Local M4A files containing Opus audio also play without converting or renaming your music files.
On macOS versions whose native file reader cannot decode this combination, NullPlayer prepares
temporary decoded audio in the background before playback. Track selections remain responsive,
and Stop or a new selection cancels superseded work. This needs temporary disk space; the original stays in
your playlist and library, and seeking, EQ, visualizations, gapless and Sweet Fades remain available.

### .cue Sheets
Open a `.cue` file (File → Open, drag-drop, or double-click), or open an audio file that has a sibling `.cue` next to it, and the single backing file is **virtually split** into its cue tracks — one row per track in the now-playing playlist, with correct titles/durations. Prev/Next move per cue track, seek stays within the current track, and playback crosses track boundaries **gaplessly** (also with **Shuffle by Album**). Where the sheet's next song is not the one that plays next (shuffling songs, repeat-single, tracks moved or removed), the song ends at its mark and the next track starts as after any track, with a short gap. With **Sweet Fades** on, a fade into the next track starts before the mark instead (not with **Fade Out Only** or under repeat-single). Nothing is written to disk and nothing is added to the library.

Optionally, **Library → Split .cue Albums on Import** (off by default) makes the library scan physically split a backing file into per-track FLACs (via `ffmpeg`) when it finds a `.cue`; the split tracks are added to the library and the original is hidden. With it off, the `.cue` is ignored and the backing file imports as one track. If `ffmpeg` isn't installed, splitting is skipped with a one-time notice and the original imports normally. Takes effect on the next scan. See the **cue-sheets** skill for internals.

### Local Library Browser
Switch the Library Browser source to "Local" to manage a persistent media library.

**+ADD menu** (three options):
- **Add Files...** — file picker filtered to audio formats and `.m3u` / `.m3u8` / `.pls` playlists. A playlist of local tracks joins the Plists tab and stays there across launches (no watch folder needed); one of stream URLs is imported as radio stations. Dropping files on the browser does the same
- **Add Video Files...** — file picker filtered to video formats (`.mp4`, `.mkv`, `.mov`, etc.); files are classified as movies or TV episodes automatically (SxxExx naming / iTunes metadata)
- **Add Folder...** — folder picker; scans immediately for audio and video files, and saves the folder as a "remembered folder"

**Watch folders (remembered folders):**
- Folders added via "Add Folder..." are persisted in the library database
- They are **watched**: a file added, changed or removed in Finder (or by another app) reaches the library within a few seconds, with no rescan (#361). A removal does not reach it while the watch folder itself holds no supported media or playlist file (a folder with only a `cover.jpg` counts as empty), because an unmounted volume looks the same: Rescan picks it up once the folder has files again. A share's changes made from another computer are not seen; Rescan picks those up
- Press the **⟳ refresh button** to run an **incremental** re-scan of all remembered folders (new/changed/removed files only)
- Fast ingest behavior: newly discovered files appear quickly with filename/basic info, then metadata (duration/tags/sample rate) fills in asynchronously
- Duplicate detection and per-file signatures prevent unnecessary metadata re-parse for unchanged files
- Progress updates are throttled/coarse during large imports to keep UI responsive

**Tabs:** Artists, Albums, Folders (Local source only), Playlists (`Plists` in the UI), Movies, TV (the TV-shows tab, labeled `Shows` internally), Radio, Search, Data. The local Search tab also matches playlists by name, under a **Playlists** heading

**Edit Tags** (a track, **Edit Album Tags** for an album, Edit Tags on a movie or episode) saves to
NullPlayer's library. Tick **Write tags to file** in the panel to save your changes into the file
itself too, where other apps read them; the box remembers its setting. The file ends up matching the
panel, while tags NullPlayer does not read (an MP3's comment, a track total) are kept. A full date
(`2026-03-04`) is kept only while the Year is unchanged: a new Year is written as the year alone, so
the month and day are lost. A file that can't be written (read-only, say) is named in an alert, which
names at most the first five files and gives a count for the rest. The library edit is still saved.
Edit Tags, See Tags, Rate and Start Track Radio also work on a Folders-tab file the library has not
scanned yet: it is added, with its tags, first.

**Track Radio (local):** right-click a local track → **Start Track Radio** builds a Genius-style queue seeded from that song, led by the seed. Matching uses tags only (no audio analysis): shared artist, genre overlap, year proximity, BPM (half/double time count), key and grouping, with rating and play count as small nudges. Tracks recently played by local radio are skipped, no artist fills the queue, and tracks below a minimum similarity are left out, so a sparsely tagged seed may return little more than itself. From the CLI: `--source local --radio track --track <name> [--artist <name>] [--album <name>]` (an ambiguous title fails with the candidates; add `--artist`/`--album` to pick one).

**Sorting is per tab:** each tab keeps its own Sort-menu choice and column-header sort, remembered across launches. Setting Albums to "Recently Added" leaves Artists as it was. A tab's sort is the same whichever source is selected, and Folders and Plists sort separately. Both browsers (classic and modern) share the saved sort. Hiding a column drops it as the header sort on every tab. YouTube channels keep their session-only sort (see `youtube-source`).

The **Data tab** is present in the Library Browser in every skin family. It shows play-history analytics for all sources (see the Data tab description at the top of this section).

### Drag/Drop + Folder Import Behavior (Local/NAS)

Import discovery is now unified across classic + modern entry points (main window, playlist windows, library browsers):

- Directory traversal runs in background (no synchronous recursive UI-thread scans)
- Extension filtering is consistent across add-folder and drag/drop paths
- Supported content checks are shared before accepting a drop
- Works for large local sets and NAS paths (SMB/AFP) with less UI churn during import

## Output Devices & Casting

### Sonos
- Multi-room casting
- Group management while casting
- Local file streaming via embedded server
- Network stream proxying for Subsonic/Jellyfin
- EQ profiles via **Output ▸ EQ Cast** (see *EQ Cast*)

### Chromecast
- Audio and video casting
- Video opens locally by default, including when a Chromecast was used previously; choosing a device from the cast menu is required to start a new video cast.
- When video casting is active, the global Output/Cast menu remains available for stopping the session even if no local video window is open.
- Position synchronization
- Buffering state handling
- The visualization itself, live, from the Visualizations window (see *Cast Visualization*; DLNA TVs too)

### DLNA
- UPnP device discovery
- Video casting to TVs

### Plex Players
- Plays Plex music on another Plex player on the network, such as Plexamp or Caldera: **Output ▸
  Plex Players**, which lists the ones that are running
- The player gets the upcoming songs too and goes from one to the next by itself, gapless if it can;
  play, pause, next, seek and volume in NullPlayer control it, and a song skipped on the player shows
  in NullPlayer
- Quitting NullPlayer leaves the music playing; opening it again picks the player up where it is.
  With **Save State on Quit** off it can't, as the playlist is gone: the music plays on until the
  queue ends, or until it is stopped on the player. **Stop Casting** stops it
- Only music from a Plex server plays there: other tracks in the playlist are passed over, and
  NullPlayer's EQ and effects do not apply

### AirPlay
- Native macOS AirPlay support
- Auto-detected output devices

### Stream Ripper (Windows → Stream Ripper, or Libraries → YouTube → Rip URL…)
- A window that docks with the others. Paste a URL (Rip URL… pre-fills it from the clipboard), pick
  **Audio** or **Video**, and press **Rip**. Several rips run at once; video encodes take turns.
  The Windows menu shows how many are running, and closing the window never stops a rip.
- **Audio**: **Original (Opus)** or **Original (AAC)** (YouTube's own stream, no re-encode),
  **FLAC**, or **MP3** at 320/256/192/128 kbps (never above the source's bitrate). Tick **Edit tags
  when done** to fill in title, artist, album and the rest, saved into the file; tick **Add to
  Library** to add it to the local library, split into tracks when the video has chapters.
- **Video**: a resolution cap (720p–4K, Max) and **Original** (copied when a 4K Chromecast plays it
  as is), **HEVC**, or **H.264**.
- **Jobs** shows progress, time left, Cancel, and Play / Reveal in Finder when done; **History**
  keeps every finished rip across launches, with Retry. A failed rip always shows an alert; **Show
  in notification panel** (off by default) also lists running rips at the top right.
- Needs a system-installed `yt-dlp` and `ffmpeg` (`brew install yt-dlp ffmpeg`).
- Writes a `.cue` sheet when the source has chapter timestamps.
- See the **stream-ripper** skill for internals

### Lyrics (Windows → Lyrics)
- A window that docks with the others and shows the playing track's lyrics. It looks in this order:
  the track's own server (Jellyfin, Navidrome/Subsonic, Emby, Plex), a `.lrc` file beside the track
  (`Song.flac` → `Song.lrc`), the lyrics saved in the file's tags, then, only if you turn it on,
  lrclib.net.
- Timed lyrics (LRC) follow the music: the line being sung is bright and kept in the middle, and a
  file with word timings fills in each line word by word. Seeking moves the highlight. Lyrics
  without timings just scroll.
- Right-click → **Search Online (LRCLIB)** (off by default) looks up tracks that have no lyrics of
  their own. It sends the track's artist, title, album and length to lrclib.net, and keeps each
  answer, so a track is looked up once.
- Right-click → **Save Lyrics to File** writes the lyrics shown as a `.lrc` beside a local, non-cue
  track whose folder is writable. It is disabled for a cue track, even when lyrics are shown. It
  never replaces a `.lrc` that is already there, and never changes the audio file.
- Skins open it too: Big Bento Modern's lyrics buttons, and an AIMP skin's lyrics key. An AIMP skin
  with its own lyrics display (SocueLyricSkin's lyrics page, Soot's current line) shows the same
  lyrics there.
- See the **lyrics** skill for internals

### Recording (AIMP skins)

An AIMP skin's Record key records whatever NullPlayer plays (local files, streams, radio, video
audio), with the EQ and effects, at a fixed level whatever the volume. The key lights while
recording. Record again, or Stop, ends it: the recording is encoded and the tag editor opens, with
an Add to Library checkbox. The player menu's **Recording** submenu sets it all up before you
record:
- **File Type** (MP3, AAC, FLAC, Apple Lossless) and **Bitrate** (MP3 320/256/192/128, AAC
  256/192/128; greyed out for the lossless types, which keep the recording exactly);
- **Cassette Effect** (Off, Light, Medium, Heavy): makes the recording sound like a cassette, more
  worn the heavier it is, with **Tape Hiss** and **Wow & Flutter** each switchable;
- **Remove Hiss** (Off, Light, Medium, Heavy): for recording a real tape;
- **Save To:** the folder recordings go in, `~/Music/NullPlayer Recordings/` until you choose one.

Needs macOS 14.2, the System Audio Recording permission, and ffmpeg.

### Playlist tabs (AIMP skins)

Many AIMP skins show playlists as tabs: the playlists of the source the library is on (local, Plex,
Subsonic, Jellyfin or Emby), by name, the one playing lit. When the queue came from none of them, it has
a tab of its own before them, "Now Playing".

- Double-click a playlist's tab to play it. It replaces the queue, as **Play and Replace Queue** does. The tab
  shows a spinner until the playlist's tracks are in, which for a long one on a server takes a few seconds.
  A playlist whose files are all missing leaves the queue as it is.
- A server's playlists show once NullPlayer has connected to it.
- Where more tabs than fit, scroll over them with the wheel or a trackpad swipe, or use the skin's own arrow keys
  for them, if it has any.
- A skin's "Playlists list" key (W10's three lines at the end of its tabs) lists them all in a menu.

### Mini Player (AIMP skins)

Most AIMP skins ship a Mini Player. The skin's Minimize key swaps the player for it, where the
player stood (drag it anywhere from there), and every other NullPlayer window hides with it; the right-click menu's **Mini
Player** does the same. Many Mini Players have a floating bar that shows while the pointer is over
them; their pin key keeps it shown. Its own player key, **Windows ▸ Main Window**, or unticking
**Mini Player** brings the player and its windows back where they were. A skin without one minimizes
all windows to the Dock, as before.

## Command Line (CLI)

`nullplayer --cli` is a scriptable media control command: it connects sources (local files and
library, Plex, Subsonic/Navidrome, Jellyfin, Emby, internet radio) to targets (this Mac's outputs,
Sonos, Chromecast, UPnP/DLNA, other Plex players; video casts to Chromecast and DLNA TVs only). It is not a daemon or a
remote-control protocol; for an AI client driving the running app, see *AI Control* below.

- **Query commands** (`--list-sources`, `--list-devices`, `--list-playlists`, `--search`, …) print
  and exit; add `--json` when the output feeds another step.
- **Playback commands** resolve media, start it locally (`--output <device>`) or on a network target
  (`--cast <device> --cast-type sonos|chromecast|dlna|plex`, `--sonos-rooms` to group), and stay attached
  for keyboard control.

```bash
nullplayer --cli --list-devices --json
nullplayer --cli --source plex --playlist "Dinner"
nullplayer --cli --source radio --station "KEXP" --cast "Living Room" --cast-type sonos
nullplayer --cli --source local --album "Kid A" --cast "Office TV" --cast-type dlna
nullplayer --cli --file ~/Movies/sample.mkv --cast "Living Room TV" --cast-type chromecast
nullplayer --cli --source jellyfin --show "The Office" --episode "Dinner Party" --cast "Bedroom TV" --cast-type dlna
```

Describe it as a "headless playback and casting command" or an "automation-friendly CLI for
multi-source media routing", not a "CLI browser". Every flag: the `cli` skill.

## AI Control (MCP Server)

**nullPlayer ▸ MCP Server** in the app menu (off by default) lets an AI client
drive the running player: Claude, Claude Code, or any Model Context Protocol host, including small
local models. Clients connect to `http://127.0.0.1:8766/mcp`, or run
`/Applications/NullPlayer.app/Contents/MacOS/NullPlayer --mcp-stdio`, which opens NullPlayer in the
background if needed. Only this Mac can connect. Setup for Claude Code, Claude Desktop, OpenCode, Cursor, VS Code, Codex,
Gemini CLI, Zed and LM Studio: `../mcp-server/reference/clients.md`.

The client can play anything by name from every source, start radio mixes, manage the queue and save it (or search results) as a named playlist on its
server or as an `.m3u` in `~/Music/NullPlayer Playlists`, set
volume, shuffle, repeat, speed and EQ, send audio to an output or a Sonos, Chromecast or DLNA device,
and switch skins, windows, visualizations and playback options. Ask it for recommendations ("what
should I listen to tonight?"): it reads your top, recent and long-unplayed artists from the play
history and checks its picks against your library. Details: `../mcp-server/SKILL.md`.

**Model Analysis Index** (under MCP Server in the same menu) lets the client answer questions
about everything you own: "what's my collection like?", "which of my albums have I never played?",
"what artists am I missing that I'd like?". While the MCP server is on, NullPlayer keeps an index of
every library on every source, refreshed in the background when MCP starts if the index is more than a day old. The menu shows its status
and has **Sync Now** and one checkbox per library. Your own libraries start ticked. A friend's
shared Plex library starts unticked; tick it to include it. The index stays on this Mac, in
`~/Library/Application Support/NullPlayer/analysis_index.db`. Details:
`../mcp-server/reference/model-analysis-index.md`.

## Phone Remote

**nullPlayer ▸ Phone Remote ▸ Allow Phone Remote** in the app menu (off by default) lets a phone or tablet on
the same network control the player from its browser. There is no app to install. Switching it on shows a QR
code: scan it with the phone's camera and the page opens. **Show QR Code…** shows it again, with **Copy Link**
for any other browser. On the phone, **Add to Home Screen** keeps it as an icon. **Not running** in the menu means
another app had the port when nullPlayer started: switch Allow Phone Remote off and on to try again.

- **Now playing**: cover, song, position and output, with play, pause, next, previous, seek and volume.
- **Shuffle**: Off, Songs or Albums, and Next Album and Previous Album. **Repeat** switches as it does in the app.
- **Sleep**: pause after 15 to 90 minutes, or at the end of the song or the queue.
- **Search**: artists, albums, songs and stations from every connected source, and a server's playlists; a local
  playlist isn't found here. Tap one to play it; **⋯** has Play and Replace Queue, Play Next and Add to Queue. A
  server is searched in the library selected on the Mac, so select a music one there; the page names each source it
  could not search. After another library or server is selected on the Mac, tap the keyboard's Search key to search
  again.
- **Queue**: every track, in order. Tap one to play it.

Only a browser that opened the code's link can control the player. **Unpair All Phones** shuts every one of them out
and makes a new code. The connection isn't encrypted, so use it on a network you trust. Details: `../phone-remote/SKILL.md`.

## Audio Features

### Equalizer
- **Classic UI**: 10-band graphic EQ (-12dB to +12dB per band)
- **Original/Original-Metal UI**: 21-band graphic EQ (-12dB to +12dB per band)
- Preamp control
- Anti-clipping limiter
- **Original/Original-Metal UI**: 7 compact preset toggle buttons in the button row (FLAT, ROCK, POP, ELEC, HIP, JAZZ, CLSC); clicking a preset auto-enables EQ if off; clicking the active preset deactivates it (reverts to flat); dragging any fader clears the active preset
- **Original/Original-Metal UI**: integrated glowing `PRE` control in the graph strip replaces the old preamp slider; drag to adjust preamp, double-click to reset to `0 dB`
- **Original/Original-Metal UI**: double-click a fader to reset that band only to `0 dB`
- **Original/Original-Metal UI**: AUTO button applies genre-based preset for the current track and auto-enables EQ if off
- **Original/Original-Metal UI**: all 21 frequency labels are visible in-window, using compact labels like `1K`, `1.4K`, `2K`, `11.2K`
- **Classic UI**: PRESETS dropdown with all presets including "I'm Old" / "I'm Young"

### EQ Profiles
Named 31-band equalizer curves (ISO ⅓-octave, 20 Hz–20 kHz) with separate left and right curves and
preamps, applied per track, album or artist. A profile runs before the Equalizer window's EQ; the
Equalizer window never changes a profile, and a profile never changes it.

- **Making profiles — Windows ▸ Equalizer Studio.** Two channels, LEFT above RIGHT, each with 31
  faders, a 4-band parametric EQ, a preamp and its own spectrum analyser. Edits are heard live while the Studio is open and
  are discarded unless saved. Opening it loads the playing track's profile, or a new flat one, shown
  as *New EQ Profile*. Its buttons are drawn as the Library's tabs in the running skin family.
  - **Link** (on by default, remembered): moving a fader on one channel moves the same fader on the
    other by the same amount, so channels that already differ keep their difference. While linked,
    the LEFT and RIGHT names light up as the Link tab does. Unlinked, **Flat**, **Bypass** and
    double-click act on one channel only.
  - Under each channel's name: **Flat** and **Bypass** (that channel heard with no profile, for this
    session); while linked, either one acts on both channels.
  - Header: **Headroom** (sets each preamp so the channel's peak response is 0 dB — `PK` under each
    channel name shows that peak; greyed when there is nothing to change), **Save**, **Save As**,
    **Rename**, **Delete**, **Revert**, and **View** to switch the faceplate between Console and
    Boutique. Save, Rename and Delete are greyed for a profile not yet saved — Save As names it.
    Boutique's analyser fills with heat in the skin's level colours, and on a dark skin its analyser,
    fader caps and response graph glow. Click the name display for the list of profiles and New.
    Double-click a fader to reset it. Every fader track is notched at ±12, ±6 and 0 dB.
  - **Graphic / Parametric** (header, remembered) shows the faders or the parametric strip. Both are
    always heard as one curve, and the mode is not saved in the profile, so switching loses nothing.
    The strip, per channel: **HPF** (ON, frequency 20–500 Hz, 12 dB/octave) and **LF**, **LMF**,
    **HMF**, **HF**, each with frequency, gain (±12 dB) and Q dials; LF and HF have **SHELF**, which
    dims their Q. Drag a dial up or down to turn it; double-click resets it. Above the dials, a graph
    shows the curve with a dot per band. In GRAPHIC mode each fader is drawn on the curve (its own
    setting plus the strip's at that frequency), and dragging changes only its own setting.
  - The analyser shows the source plus the profile for local files (a bypassed channel shows the
    source alone); for streams it shows the final output.
  - Colours come from the skin and every label is contrast-guarded against what it sits on. On an
    Original-Metal skin the faceplate sits on the main window's own brushed surface, and a lit tab
    is the green LCD.
- **Assigning — right-click ▸ Assign EQ Profile (Track / Album / Artist) ▸** on library rows (tracks,
  albums, artists, playlists and folders), queue rows, radio stations, and YouTube videos with a
  downloaded audio file (greyed with *Download the audio first* otherwise). Choices: **Inherit**
  (remove this level's setting), **Off** (no profile here, even if the album or artist has one), or a
  profile. The current setting at that level is ticked (a dash when the selected rows differ), and
  a setting inherited from a lower level is shown at the top as *Inherited: Warm (artist)*; **Inherit**
  stays ticked then, since nothing is set at this level itself. Every row shows it except library
  playlists and folders, which have no single level. A server album row reads its album artist, so a
  compilation whose tracks were assigned under their own artists shows nothing ticked. In the
  Classic, Original and WMP queues, a right-click on a row outside the selection selects that row
  first, so the menu acts on the row clicked; inside the selection it acts on the whole selection.
- **Which applies:** track over album over artist. Assignments are per source (Local, each media
  server, YouTube, Radio) and are kept until changed. A playlist or folder assigns to the tracks it
  holds at the time — tracks added later get none. An assignment follows the path, name or server
  id it was made against: moving or renaming a file, retagging an album or artist, or re-adding a
  server under a new id stops it matching, and that content falls through to the next level.
- **Seeing it:** a queue row whose track has a profile running shows **∿** before its title — as
  does a Library row (track, album, artist, station or downloaded video) whose every track runs one — and
  **File Info** ends with an *EQ Profile:* line (e.g. `Warm (album)`, `Off (track)`, `None`).
- **Turning it off — Playback ▸ Effects ▸ EQ Profiles ▸ Enabled** (on by default): off, no assigned profile
  is applied; assignments are kept. The Studio still plays its edit while open.
- **Clearing assignments — Playback ▸ Effects ▸ EQ Profiles:** **Unassign Profile ▸** lists each assigned
  profile with what it is set on (`Warm — 1 artist, 2 albums, 5 tracks`; an album counts once, Off
  is not listed) and, after a confirm, removes it everywhere. **Remove All Assignments…** clears
  every assignment, Off included. Both keep the profiles, cannot be undone, and stay available
  while casting.
- Profiles do not apply while casting unless EQ Cast is on (below), and never to video.

### EQ Cast
Casts a track with its EQ profile. Sonos and Chromecast play the original file, so without
this the profile is lost when casting. Only the profile is rendered: the Equalizer window's EQ and
other local effects are not.

- **Output ▸ EQ Cast ▸ Enabled** (off by default). Turning it on with no folder chosen asks for one
  first. Turning it off casts originals again and keeps the rendered files.
- A track with a profile is rendered into a FLAC in the cache folder, then cast. Local files and
  Plex, Jellyfin, Navidrome/Subsonic and Emby tracks are covered (server tracks are downloaded
  first). Radio, `.cue` tracks, video and sources with more than two channels are cast without it.
- The first track waits for its render; the bar at the top of the main window shows *EQ Cast:
  preparing … — first track takes a moment…* (or *downloading …*) with a percentage. The next
  three tracks, in shuffle order when shuffle is on, are rendered in the background while you
  cast, so later tracks usually start at once.
- A render is reused until the profile's curve changes; editing a profile re-renders what is coming
  up. Setting a track to **Off** or turning off **EQ Profiles** casts the original; its render stays.
- To Sonos, files Sonos can't play (ALAC, AIFF, above 48 kHz) are skipped as before and never
  rendered. Renders are 16-bit, so hot boosts can clip; lower the preamp (**Headroom**) if you hear it.
- **Cache Size** shows the folder's size. **Choose Cache Folder…** moves future renders (the old
  files stay put; a folder the library scans is warned about, since renders would be imported as
  duplicates). **Show in Finder** opens it. **Delete Cache…** removes every render except the one
  being cast.

### Playback Options
- **Shuffle ▸ Shuffle**, in the right-click and Playback menus: turns shuffle on and off
- **Shuffle ▸ Shuffle by Album**, in the same menus: plays whole albums in random order,
  each in its queue order. Turning it on turns Shuffle on, and the album now playing is finished first; turning it
  off goes back to shuffling songs. A skin's Shuffle button switches it off and on like any shuffle.
  An album is neighbouring rows with the same album name, from the same server. Files added with Play File, Play Folder,
  the playlist's Add or a saved playlist carry no album name, so each counts by itself; dropped files and those from
  the library or a server have one
- **Shuffle ▸ Next Album** (⌥⌘B) and **Previous Album** (⌥⌘Z), in the same menus: skip the rest of the album, to the next in the
  queue or a random one under Shuffle by Album; go back to the album's first song or, from there, to the
  album before. While shuffling songs they are Next and Previous
- **Gapless Playback**: Seamless track transitions (local files)
- **Sweet Fades (Crossfade)** submenu, always shown; its options grey out while **Enabled** is off:
  - **Enabled**: crossfade between tracks
  - **Fade Duration**: 1, 2, 3, 5, 7 or 10 s
  - **Fade Out Only**: instead of overlapping, the track fades out over its last Fade Duration
    seconds and the next one starts after it at full volume from 0:00, so an intro that opens on a
    kick keeps it
- **Fade on Pause/Resume** (on by default): pause and resume fade over 0.3 s instead of cutting off.
  The play/pause state changes at once; only the sound fades
- **Effects ▸**: everything that processes the playing signal, in every skin family; also in the
  player's right-click menu, and AIMP skins' `acMainDSPManagerSoundEffects` opens it:
  - **EQ Profiles ▸**: **Enabled** (on/off for assigned EQ profiles; unavailable while casting), **Unassign Profile ▸**, **Remove All Assignments…** and **Equalizer Studio…**; see *EQ Profiles* above.
  - **SRS**: **WOW Effect** (stereo widening) and **TruBass** (bass enhancement), each Off / 25% / 50% / 75% / 100%, plus a **Headphones** toggle that tunes TruBass for headphones (off = normal speakers). App-wide in every skin, shared with a `.wmz`'s SRS controls, persisted across launches, unavailable while casting. DSP: `../wmp-skin-guide/reference/audio-enhancements.md`.
  - **Reference Tuning**: Pitch-shift playback to a different reference frequency. Presets for Off, 432 Hz, 440 Hz, and a Custom… dialog (source/target Hz, ±2400 cents). Applies to local files and HTTP streams; unavailable while casting because remote renderers have no local audio graph to insert the pitch shifter into. Persists across launches; the CLI also accepts `--tuning`, `--tuning-source`, and `--tuning-offset-cents` as session-only overrides.
  - **Playback Speed**: Tempo-preserving speed control from `0.25×` to `4.0×`, with presets plus Custom…. Applies to local files and HTTP streams; unavailable while casting. Persists across launches.
  - **Volume Normalization**: Consistent loudness (-14dB target)
  - **DSP ▸**: the sound effects, its title ticked while any is on:
    - **Echo…**, **Reverb…**, **Flanger…**, **Chorus…**: each opens that effect's own window (a plain
      macOS window in every skin, ticked in the menu while the effect is on): an **On** switch, a
      **Preset** popup with **Save…** and **Delete**, and a row per setting — value field, stepper and
      slider over the whole range. Echo: Mix 1–100%, Delay 10–1000 ms, Feedback 0–90%. Reverb: Mix and
      Room (Small Room, Medium Hall, Large Hall, Cathedral: Apple's presets). Flanger: Mix, Speed
      0.05–5 Hz, Depth 0.5–10 ms, Feedback 0–90%. Chorus: Mix, Speed, Depth 1–20 ms. Mix and the
      sliders reshape an effect without switching it on; only On does. Built-in presets (Default
      first, then e.g. Echo Slapback/Long, Flanger Subtle/Jet/Fast) can't be replaced or deleted;
      Save… keeps the values shown under a name of your own, and Delete removes one of yours. The
      popup reads Custom when the values match no preset. All four are off until turned on,
      unavailable while casting (the window greys with the reason), persist across launches, and are
      what an AIMP skin's Echo, Reverb, Flanger and Chorus knobs turn (the knob is the Mix, 0 off). An
      effect window open at quit reopens in place under Save State on Quit. AI clients set them with
      the MCP `effects` tool.
    - **Sound Effects Off**: turns the four off, keeping their settings.
- **Balance**: Stereo pan submenu (slider plus Left / Center / Right presets), backed by `engine.balance` and mirrored by the classic Balance Slider sprite. Gives Original and Original-Metal UI and menu-only/Compact workflows access to balance without a face slider. Persists across launches.
- **Save State on Quit**: Restores window layout, audio/EQ state, and playlist contents, but not the selected track, seek position, or playing state. See `../app-state/SKILL.md` for the complete persistence and reset policy.

### Sleep Timer
Accessible via **Playback > Sleep Timer** (or the right-click context menu).

**Modes**
| Mode | Behaviour |
|------|-----------|
| **Timed** | Pause/stop after 5, 10, 15, 30, 45, 60, or 90 minutes, or 2, 5, 8, or 12 hours. A 10-second linear volume fade-out fires before the action. |
| **End of Current Track** | Pause/stop when the currently playing track ends naturally. Does **not** fire on manual skip or previous. Works correctly with Sweet Fades crossfade. |
| **End of Queue** | Pause/stop when the last track in the playlist finishes. |

**Behaviour notes**
- The submenu shows a live countdown (`Sleep Timer: 1:23`) while a timed timer is running.
- Selecting the currently active preset again cancels it (toggle behaviour).
- A **Cancel Sleep Timer** item appears at the top of the submenu while any timer is active.
- If the volume is adjusted manually during a timed fade-out, the fade aborts and the volume is left at the new level.
- If a timed timer is cancelled mid-fade, volume is restored to the level it was at when the timer started.
- State is session-local — not persisted across launches.

### Spectrum Modes
- **Accurate**: True signal levels (40dB range)
- **Adaptive**: Global adaptive normalization
- **Dynamic**: Per-region normalization (bass/mid/treble)

## Visualizations

### Audio Analyzer Window
A multi-pane real-time analyzer (Friture-style), available in every UI family. Right-click the window to pick a pane:
- **Scope** — oscilloscope waveform of the live signal.
- **Levels** — per-channel Peak and RMS meters (green/yellow/red) in dBFS.
- **Spectrogram** — scrolling waterfall of the spectrum over time.
- **Octave** — 1/3-octave bar spectrum (20 Hz–20 kHz) with peak-hold markers.
- **Pitch** — detected note, frequency, and how sharp/flat it is (best for vocals/single notes; unreliable on deep bass).
- **Delay** — stereo left/right timing offset in ms and samples (resolves up to ±~5.8 ms).

Only the visible pane runs, so the window is light on CPU and idles when closed.

### PeppyMeter (Analog VU Meter)
A skinnable analog VU meter window (a port of PeppyMeter), available in every UI family. Left/right
levels drive rotating **needle** meters or **bar** meters composited from bundled image templates
(25 meters at 480×320: `bar`, `vintage`, `blue`, `compass`, `chillout`, `big-bang`, …). Right-click to
choose a meter or toggle **Random** (auto-switches on an interval). It consumes the shared stereo audio
tap, so it idles when closed. See the **peppymeter** skill for internals.

### Flow (Network Throughput Meter)
Flow is a single-height dockable network throughput meter, available in every UI family. It shows
either download or upload throughput with a live history graph. Double-click the window to switch between
download and upload views, or right-click and choose **Show Upload View** / **Show Download View**. The
right-click menu also selects the network interface or advances to the next interface. See the **flow**
skill for internals.

### Main Window Visualization Modes
Off, Spectrum, Cava, Enhanced, Ultra, Fire, JWST, Lightning, Matrix, Snow, EKG, vis_classic.
Double-click cycles visual modes; select one from **Visuals > Main Window > Mode**. When Cava is
selected, the same submenu exposes its independent Color Preset, Bars, Smoothing, and Bass Tilt
controls. In Winamp Modern (`.wal`) mode the **Visuals > Main Window** entry is hidden — that skin
family drives its in-skin visualizer from the main window's own right-click menu instead.

The **Visuals** menu also has top-level **Spectrum Window** controls and a **Visualizations** submenu for
the ProjectM/Geiss/Tripex/AVS/Goom/Corona/Smear/NullPlayer-Fractal/NullPlayer-Fluid visualization host.

### Art Window (VIS)
30 effects transforming the playing track's cover with the audio — press **V** in the **Art** window
(Windows → Art), or right-click it. The Library Browser no longer has an ART view.

### Every engine's menu
ProjectM, Geiss, Tripex, AVS, Goom, Corona, Smear, NullPlayer-Fractal and NullPlayer-Fluid share one right-click menu, in the Visualizations window, a
`.wal` skin's visualization box and a `.wmz` / Sonique effects area alike: the current preset,
**Next / Previous / Random Preset**, a **Presets** list, **Manual Only / Auto-Cycle / Auto-Random**
with a **Cycle Interval** (5 s to 2 min), then that engine's own options, then **Visualization
Engine** (in a `.wmz` / Sonique effects area the **Effect** menu at the top picks it instead), **Audio Sensitivity**, **Quality**, **Fullscreen** and **Close**. A `.wmz` / Sonique effects area has no Fullscreen or Close, because that surface is a box inside the skin's window. Each engine remembers its
own cycle setting; with Manual Only an engine stays on the preset you chose. **C** steps the cycle
setting in any engine.

### Cast Visualization
In the Visualizations window (Classic and Original skins), right-click → **Cast Visualization ▸** and
pick a Chromecast or a TV: whatever engine and preset is running plays on the TV with the music.
**Resolution ▸** 720p, 1080p (default) or 4K and **Frame Rate ▸** 30 or 60 apply to the next cast and
restart a running one; 4K is 30 fps only, and a Chromecast that cannot play 4K says so. While
casting, the Mac's speakers are muted, and the window goes black under a note naming the TV and the
engine and preset; the TV's picture and sound run behind, and changes can take 15–30 seconds to show there. The right-click menu still
changes the engine, preset and cast; **Stop Casting Visualization** ends it, and so does closing the
window. The first cast asks for *System Audio Recording* permission. Needs macOS 14.2 or later.

### ProjectM/MilkDrop
100+ bundled presets, OpenGL rendering, fullscreen support. Its own menu items: Set Current to
Default, Rate Current Preset and Favorites.

If a preset actually crashes the app while it's on screen — at any point, whether during load or long after — it is automatically disabled so it can't crash the app again on the next launch. Normal quits, force quits, and app kills never disable a preset; only a genuine crash does. To bring disabled presets back, use **Visuals → Visualizations → Restore Disabled ProjectM Presets** — the item shows how many are currently disabled, and is greyed out when there are none.

### Geiss
Port of Ryan Geiss's classic Winamp visualization. ProjectM-peer engine — selected from the same right-click **Visualization Engine** submenu. Right-click for the same preset and auto-cycle controls every engine has (see *Every engine's menu* below), then Geiss's own: Geiss Sensitivity, Gamma, Beat Detection, Sync Color to Sound, Slide Shift, Palette Lock, visMode (Wave/Spectrum), and Randomize Palette. Geiss starts on Auto-Random; choose Manual Only to keep one mode. All settings persist across launches.

### AVS
Winamp's Advanced Visualization Studio, from the right-click **Visualization Engine** submenu (also
in a `.wal` skin's AVS slot and a `.wmz` skin's effects menu). 34 bundled presets; **Choose AVS
Preset Folder…** adds a folder of your own `.avs` presets (searched with its subfolders), and **Use
Bundled AVS Presets Only** drops it again. Right-click for the same preset and auto-cycle controls
every engine has. The preset, folder and cycle setting persist across launches and are cleared by
Reset All Visualization Preferences.

**Edit Preset…** opens the AVS Preset Editor on the preset that is playing:
- **Effect tree** on the left. Each effect has an on/off checkbox; there is **Add Effect**, **Duplicate** and **Delete**, and dragging an effect moves it, including into an Effect List.
- **Settings** of the selected effect on the right: checkboxes, sliders, colours, pop-ups, and code boxes for scripted effects (applied when you click away).
- **Edits show immediately.** Auto-cycle waits while the editor is open.
- **New**, **Open…** (`.avs` or JSON), **Save…** (Winamp `.avs`, which then appears in the preset list) and **Export JSON…**.

### Goom
The classic XMMS-era Goom visualizer, from the right-click **Visualization Engine** submenu. Its
eighteen effects are its presets: right-click for the same preset and auto-cycle controls every
engine has. Goom starts on Auto-Random; with Manual Only it stays on the mode you pick, across
launches, while everything else keeps moving with the music.
Seven are NullPlayer's own: **Spiral**, **Vortex** (a whirlpool), **Flower** (five petals),
**Heart**, whose ripples are heart-shaped and whose audio scope becomes a pair of pink hearts,
**Pentagram**, whose ripples are star-shaped and whose scope becomes a star inside a circle,
**Ooh/Ugh**, a red, black and white hellscape, and **Inkblot**, a black-and-white Rorschach test
that blots ink on the beat and stirs it into flowing, mirrored eddies with rippling contour lines,
like marbled paper. Its mirror line slowly turns and lurches on the beat. While Inkblot shows, right-click → **Inkblot
Colors** picks its colours from seven inks and papers: Black and White, Sepia, Rorschach Red,
Cyanotype, Indigo, Oxblood and Iron Gall. The choice is remembered.
The eighteenth, **2k4**, is the original 2004 Goom rather than Goom2k26: its 3D tentacles,
fireworks, rain and fountains of stars, fractals, zooms and colours, which it changes itself with
the music while it shows.

### Corona
The Sonique-era Corona visualizer, from the right-click **Visualization Engine** submenu: flames of
particles that swirl and leap on the beat over a rippling reflection. Its presets are 31 palettes
(Fire, Ice, Night Sky, Pastel Rainbow, Sepia and more), which it fades between; right-click for the
same preset and auto-cycle controls every engine has. Corona starts on Auto-Random; with Manual
Only it stays on the palette you pick, across launches. **Blaze**, Corona's own item in the same
menu, draws the particles three times a frame for brighter, streakier flames; it is remembered
across launches. Corona also plays in a `.wmz` skin's effects area and Sonique's visual mode.

### Smear
The Sonique-era Smear visualizer, from the right-click **Visualization Engine** submenu, in the
style of G-Force: the picture flows through a scripted move map while waveforms and particles are
drawn into it and a scripted colour scheme tints it. Its presets are its 60 move scripts (Starwave,
Disco Ball, Sunburst and more); right-click for the same preset and auto-cycle controls every
engine has. Smear starts on Auto-Random; with Manual Only it stays on the move you pick, across
launches, and only re-rolls that move's own variations. The colour schemes, waveforms and particles
change by themselves. A new move takes a moment to build before it fades in. Smear also plays in a
`.wmz` skin's effects area and Sonique's visual mode.

### NullPlayer-Fluid
NullPlayer's own fluid-art visualizer, from the right-click **Visualization Engine** submenu: an
acrylic pour. Every four seconds a stream of paint pours into a puddle of coloured rings. A beat or a kick can
bring the next pour forward, to three seconds after the last, but not every pour lands on a beat. The canvas slowly tilts one way, then another, so the paint flows into long ribbons, and cells open in it
with lacy white rims. It stays calm whether music is playing or not. Its presets are palettes: Ocean, Sunset, Galaxy, Pastel, Earth, Neon and Custom. Right-click →
**Fluid Settings…** opens one small panel:
- **Finish**: glossy, resin-coated **Plastic**; **Mercury**, the whole canvas a pool of liquid silver; or **Aluminum**, beads of liquid metal on a pale table that break into droplets as they thin.
- **Palette** and **Colors**: click any colour to change it. Changing a colour of a built-in
  palette copies it into Custom first, so your edits are kept. Mercury and Aluminum are always silver, so these
  are greyed out under it.
- **Intensity** (Subtle, Normal, Strong, Wild): how much paint each pour lays down and how hard
  the canvas tilts. Fluid starts on
Manual Only and keeps the palette you pick across launches. It also plays in a `.wal` skin's
visualization box, a `.wmz` skin's effects area, Sonique's visual mode and the Viz Cube.

### NullPlayer-Fractal
NullPlayer's own fractal visualizer, from the right-click **Visualization Engine** submenu: slow
flights through 3D fractals and zooms into 2D ones, locked to the music's beat and tempo. Its
eleven scenes are its presets: Julia Bloom, Mandelbrot Dive, Kaleido IFS, Newton Roots,
Mandelbulb, Mandelbox Flight, Apollonian Tunnel, Menger Dive (an endless dive into the sponge),
Pseudo-Kleinian, Quaternion Julia and Fractal Planet (a drone flyover of an alien world, faster
with faster music). Right-click for the same preset and auto-cycle controls every engine has.
Fractal starts on Auto-Random; with Manual Only it stays on the scene you pick, across launches,
while the camera, colours and shapes keep moving with the music. **Render Scale** (Auto, 50%, 75%,
100%) trades sharpness for frame rate; Auto lowers the resolution to keep the frame rate up. It
also plays in a `.wal` skin's visualization box, a `.wmz` skin's effects area and Sonique's
visual mode.

### Spectrum Analyzer Window
55 bars, 9 quality modes (Winamp/vis_classic/Enhanced/Ultra/Fire/JWST/Lightning/Matrix/Snow)

## Skins

### Loading Skins
- **Skins > Load Skin...** to open `.wsz` file
- Place in `~/Library/Application Support/NullPlayer/Skins/` for auto-discovery
- Bundled skins: Silver (default), Classic, Dark, Light
- Every skin family's menu lists its options first — **Load Skin...**, **Get More Skins...**, **Open
  Skins Folder...**, **Remove “name”...**, then family extras — and its skins after one divider.
  **Remove** appears only while the current skin is one the user installed; it moves the file to the
  Trash (WMP deletes its installed copy) and falls back to the family's built-in skin, which has no
  menu entry of its own.
- **Skins > Favorites** lists the starred skins of every family, each picked as in its own family's list, with
  **Add/Remove "<skin>"** for the one on screen and **Next / Previous Favorite**. A star is kept by family and
  name: a deleted skin leaves the list and is starred again when a skin of that name, in any letter case, is installed. A look
  without a row in a family's list can't be starred: NullPlayer-Silver, the unskinned players and cPro-Cube; **Cmd+D** beeps there.
- **Skins > Change Skin with Each Song** (**Off** by default) changes to another installed skin of any family, **In Order**
  (Search Skins' order, family by family, on from the skin on screen) or at **Random** (every skin once before one comes
  again, counted afresh after a relaunch). **Favorites Only** keeps
  it to the starred ones; without any, the skin stays. A look without a row in a family's list, cPro-Cube included, is
  never changed to, but a song changes from it like from any other. The change comes about a second and a half after a new
  song starts, so skipping through songs changes the skin once. It waits while a menu or dialog is open or a mouse button is
  down, and for about 4 seconds after a key press or scrolling in the app. It leaves that song alone when the player is
  hidden, minimized, full screen (the cube's Zen Mode too), on another Space or in Compact, Marble, Balloon or Tamagotchi
  Mode, a video plays, the Visualizations window is cast to a TV, or you picked another skin since it started.
- **Skins > Search Skins...** opens a plain window (not skinned, open across skin switches) that
  searches every family's installed skins by name; the family menu beside the field narrows every tab but
  Webamp Classic to one family (Original includes Metal). Clicking a card applies that skin exactly as its
  family's menu row does, switching family first. The card of the skin on screen is outlined. The
  star on an installed skin's card adds it to Favorites or removes it, and the **Favorites** tab shows only
  those. A card's preview is a snapshot of the main window, saved to
  `~/Library/Application Support/NullPlayer/SkinPreviews/local-<mode>-<slug>-<name digest>.png` (family-qualified,
  so an Original and a Metal skin of one name stay apart) whenever the window comes to the
  front, else the nullplayer.fyi thumbnail, else the skin drawn here without applying it
  (`SkinHeadlessRenderer`, when its card is first shown, kept in `SkinPreviews/drawn/`), else an icon: a
  `.wal`, Original or Metal skin is not drawn, and a `.wmz` is drawn as authored, before its scripts. A thumbnail is downloaded only once
  that tab has loaded the catalog, then kept in `SkinPreviews/server/<site host>/<slug>.webp` (per host,
  so a `NULLPLAYER_SITE_URL` test build never fills the real cache) and shown from
  there on later launches with no request, before the catalog loads; a snapshot still wins over it.
  The **nullplayer.fyi** tab lists the site's certified skins (`/app/skins.json`) with their
  thumbnails; one installed here reads **Installed** and applies on click, the rest only show.
  A slug is the site's: family prefix plus the name lowercased, other characters as `-`
  (`SkinCatalog.slug`). `NULLPLAYER_SITE_URL` points it at a local build of the site.
  The nullplayer.fyi tab leaves out Classic skins: the **Webamp Classic** tab searches the Webamp
  Skin Museum's Classic skins instead (`WebampMuseum`: `search_classic_skins` on
  `api.webamp.org/graphql`, 60 a page with **Load More**, NSFW left out, typing waits 0.4 s; an
  empty search shows the museum's popular skins). A skin is named by its file's MD5: its screenshot
  (`r2.webampskins.org/screenshots/<md5>.png`, kept in `SkinPreviews/server/r2.webampskins.org/`) and its
  download are built from that, never taken from the reply. One whose MD5 matches an installed
  `.wsz` reads **Installed** and applies on click. Clicking any other one downloads it, checks the
  bytes' MD5, test-loads it, imports it into the Skins folder as `<name>.wsz` (`<name> (<md5 start>).wsz`
  when a different skin already has that name) and applies it, switching to Classic.

### Original UI Mode
- **Skins > <family> > Switch to…** changes UI mode, returning to that family's last skin
- Switches **live, with no restart** — only the mode-dependent window layer is rebuilt; audio, casting, the video player, and playlist/seek/play state continue uninterrupted. Picking a skin in any family's list, or loading one with its **Load Skin...**, while another family is on screen also switches live to that family.
- Original skins use `skin.json` format
- Portable Original skin bundles use `.nsz` (ZIP) and can be imported via **Skins > Original > Load Skin...**
- **Skins > Original** holds both Original and Original-Metal: the Original skins, then the Metal
  skins, with **Load Metal Skin...** and **Open Metal Skins Folder...** for the Metal family. Picking
  a Metal skin switches to Original-Metal; **Next/Previous Skin** step across both lists.
- Bundled Original skins: NullPlayer-Orange (default), October, NeonWave, Skulls, and more

### Winamp Modern (`.wal`) Mode
- **Skins > Modern** lists installed Winamp 5.x `.wal` skins, imported with **Load Skin...**; **Get More Skins...** opens WinampHeritage.
- **Windows > Window Shadows** (on by default) gives every skin window a soft drop shadow that
  follows the skin's own outline. It is the same switch in every skin family — Classic, Original,
  Modern, Windows Media Player, Audion faces and Sonique — and covers NullPlayer's own windows beside the
  skin too.
- **iTunes Miniplayer** is the default skin that ships with the app — what Modern mode loads on a
  first run, before any skin is imported, and after the selected skin is removed. It is listed in
  the skin menu beside imported skins, so it can be picked again, but it cannot be removed. It is
  the one third-party skin NullPlayer bundles, by
  [spacecowgoesmoo](https://github.com/spacecowgoesmoo/Old-iTunes-Miniplayer), shipped with the
  author's permission.
- Many of these skins draw their own **About page** — the artwork the skin author wrote about the
  skin. Where the skin has one, it opens in the skin's own window: from whatever control the skin
  binds to it (often a logo or corner bolt), or from **Help > About This Skin** in the skin's own
  menu bar. **About nullPlayer** stays where it is and still shows the app's own panel; a skin that
  draws no About page falls back to it.

- **Skins > Modern > Skin Colors...** overrides the colours NullPlayer draws its own surfaces in —
  the embedded Media Library and playlist — when a skin's own palette is hard to read. One row per
  colour role, with the contrast ratio against the surface that colour actually lands on; anything
  under 3:1 is flagged with a warning, never blocked. **Your colour is used exactly as picked**, even
  where the app would otherwise substitute a more readable one.
- Overrides are stored **per skin and per colour theme**, because a skin's themes re-tint the same
  roles differently — the panel's header names the theme you are editing. **Reset** beside a row
  clears that one colour in that theme; **Reset This Skin** at the foot clears every colour under
  every theme of the skin, and asks first.
- The entry appears only in Modern mode with a skin loaded. Classic and Original skins are unaffected,
  and each skin keeps its own colours.

### The ClassicPro Engine (cPro Skins)
- cPro skins are not self-contained: they need the third-party **ClassicPro** engine, which NullPlayer
  cannot bundle. Without it, a cPro skin will not load.
- **Skins > Modern > Download ClassicPro Engine...** opens the download page; **Import ClassicPro
  Engine...** (**Reimport...** once one is installed) accepts the installer `.exe`, a `.zip`, or an
  already-extracted engine folder. The extraction happens inside NullPlayer — the installer is never
  executed. **ClassicPro Engine Installed** confirms it.
- A greyed status line under the menu item says what is installed: **Engine: verified 2.01** for the
  build NullPlayer is tested against, **⚠ Engine: untested build** for any other, and **⚠ Engine:
  unexpected contents** if the tested installer produced an engine we do not recognize (worth
  reporting — it means the extraction itself went wrong).
- Importing an unrecognized engine asks first. **Cancel** keeps the engine already installed, exactly
  as it was; **Import Anyway** proceeds. cPro skins may render incorrectly against an untested build,
  so the first time a skin actually uses one, a warning offers to reimport.
- An engine imported by an earlier build holds a stubbed PlaylistPro definition, which strips the
  **playlist search bar** from `one`-family cPro skins (cPro-Bento among them). Reimporting the
  installer is what fixes it — there is no automatic repair.
- A cPro skin's tabs open and close from the **Windows** menu: each tab's item is ticked while it is
  in the strip (Media Library and Playlist are the **Library Browser** and **Playlist Editor** items),
  and closed tabs stay closed after a relaunch. **Skins > Modern > Restore Default Tabs** puts every
  tab back in its original order.

### UI Size Mode
- **Original/Original-Metal UI**: choose context menu -> **UI Size** -> **50%**, **90%**, **100%**, **105%**, **110%**, **115%**, **125%**, **135%**, **150%**, or **200%**
- **Classic UI**: choose context menu -> **UI Size** or use the classic size control to enlarge
- Scales all windows to the selected percentage. Below 100% with a Modern (`.wal`), Media Player, Audion, Sonique or AIMP skin, only the player and the skin's own windows shrink; NullPlayer's own windows (playlist, library, visualizations) stay at 100%, in the skin's frame or their own. A playlist, library or equalizer window that comes with the skin is the skin's, and shrinks
- Kept through a change of skin, to one of another kind too. A step only AIMP skins offer changes to the nearest standard one (**25%** to **50%**) and stays there, and a **Custom (N%)** size gives way to the last step chosen
- Persists across same-mode restarts; a saved session from a different UI mode starts at 100% with default window geometry
- **Original/Original-Metal UI**: changes live instantly
- **Classic UI**: changes live instantly (no restart)
- **Classic UI and Audion faces, free resize**: drag the classic main window's bottom-right corner, or ⌥-drag an Audion face anywhere but on a button or time digit that takes the click (or drag its grip, the resize cursor at the face's bottom-right-most solid edge), to scale the player to any size within the family's UI Size range (classic and Audion: 50% to 300%), aspect kept; the docked windows follow. Within 2% of a UI Size step it snaps to the step. A size between steps shows in **UI Size** as a checked **Custom (N%)**; choosing a step leaves it. It is restored at launch with the UI Size level (Remember State) and dropped on a mode switch
- **Classic UI and Audion faces, Smooth Pixel Art** (**UI Size** -> **Smooth Pixel Art**, off by default): draws the skin's or face's pixel art through xBR, so edges are smooth and sharp at large sizes instead of blocky; the classic marquee title too. Audion text labels are unchanged

### Hide Title Bars (Original/Original-Metal UI)
- Toggle via context menu or HT button on the main window
- **HT Off (default)**: EQ/Playlist/Spectrum hide titlebars when docked — this is always active, even with HT off
- **HT On**: All 6 windows (main, EQ, playlist, spectrum, ProjectM, library browser) hide titlebars; the main window keeps the same outer size while its internal layout expands to fill the reclaimed space
- Preserves the border line (titlebar area collapses to border width, not 0)
- A window without its title bar closes by clicking its top-right corner (nothing is drawn there); closing the main window this way quits. Winamp Modern windows that have no close button of their own close the same way

## Keyboard Shortcuts

### Playback (main window)
- **Space**: Play/Pause
- **X / C / V**: Play / Pause / Stop
- **Z / B**: Previous / Next track (a playing video: skip 10s, in Classic, `.wal` and `.wmz` skins; in `.wmz` a video being cast ignores them)
- **⌥⌘Z / ⌥⌘B**: Previous / Next album (the Playback menu's, so in every skin and window)
- **⇧⌘B**: Release the balloons, or bring the windows back ([Balloon Mode](#balloon-mode); in every skin and window)
- **⇧⌘T**: Turn into the Tamagotchi, or bring the windows back ([Tamagotchi Mode](#tamagotchi-mode); in every skin and window)
- **⇧⌘G**: Next marble game: Hoops, Bubble Pop, none ([Marble Mode](#marble-mode); drops the marbles first)
- **⇧⌘M**: Drop the marbles, or bring the windows back ([Marble Mode](#marble-mode); in every skin and window)
- **←/→**: Seek backward/forward 5s
- **↑/↓**: Volume up/down 5%
- **Original, Audion and Sonique** main windows (`App/MainWindowKeys.swift`) add **Return**
  stop, **S** shuffle, **R** repeat, and **L / E / P** show/hide Library / Equalizer / Playlist.
  Classic has only the keys above (`MainWindowView.keyDown`).
- **AIMP skins**: every one of the skin's windows takes the Original keys above, plus AIMP's
  **F1 / F2** previous / next, **F3** or **Cmd+F** the skin's quick search, and **Cmd+↓ / Cmd+↑**
  its visualization display's mode. **Return** plays and **Delete** removes the skin playlist's
  selected rows from any of its windows; ↑/↓ move the selection in the window that shows it.
- A key held with **Cmd**, **Option** or **Control** is none of these: Cmd+Z, Cmd+C and Cmd+V
  never skip, pause or stop.
- **Winamp Modern `.wal` and `.wmz`** skins take the Original keys above too, once the skin has had
  its say: the skin's own key handlers run first, then a film the window shows (**Space**, **F**
  fullscreen, **S** subtitles, **A** audio track), then a `.wal` skin's visualization (**R**, **F**,
  **P** and **C**; a `.wmz` skin's takes only the ⌘-arrows). In a `.wmz` skin a control goes before
  those: a slider clicked or reached with **Tab** takes the arrows, a button reached with **Tab**
  takes **Space** and **Return** (one only clicked does not). An arrow or one of these keys that a
  `.wmz` skin's handler reads but does not compare is NullPlayer's (`WMPKeyHandlerScan`). **Return**
  does nothing in a `.wal` skin's playlist window, or after a click on a playlist row in its player,
  and a `.wal` skin's search box takes every letter.

### Visualization Keys (every window that shows one)
- **↓ / ↑**: Next / previous visualization — the main window's mode, the visualization engine
  (ProjectM, Geiss, Tripex, AVS, Goom, Corona, Smear, NullPlayer-Fractal, NullPlayer-Fluid), the Spectrum window's mode, a `.wmz` or Sonique skin's
  effect, or the Art window's effect group
- **→ / ←**: Next / previous preset inside it — an engine's presets, Fire's flame style,
  Lightning's style, Matrix's colour, EKG's style, Cava's colour preset, a vis_classic profile, or
  an Art effect; add **⇧** for a hard cut where the engine blends
- **In the Visualizations, Spectrum and Art windows the plain arrows do this**, with or without ⌘,
  in every skin family — including a `.wal` skin's own visualization window. Art's intensity is in
  its right-click menu.
- **On a main window, hold ⌘** (plain arrows there seek and change the volume). Works on Classic,
  Original, `.wal`, `.wmz` and Sonique main windows (Sonique in visual mode). Audion faces have no
  visualization.
- **F** (or the right-click menu's Fullscreen) takes any of those windows fullscreen, including in a
  `.wal` skin; **Esc** or **F** comes back (in a `.wal` skin's own visualization window, a
  double-click too).
- **P** (Visualizations window): Quality, Optimized 30fps ↔ Full 60fps (also in the right-click menu)
- **ProjectM**: click the lower part of the Visualizations window to rate the preset — **1–5**
  stars, **Delete** clears, **Esc** closes

### vis_classic Profiles
- **Main window**: **, / .** previous/next profile
- **Spectrum window**: **[ / ]** previous/next profile (left/right also cycle profiles in vis_classic mode)
- **Transparent Background**: right-click in vis_classic mode and toggle per window (main and spectrum persist separately)
- **Sensitivity** (Lowest…Highest): right-click in vis_classic mode; one setting for every vis_classic
  analyzer — main window, Spectrum window, a `.wal` vis box and `.wmz` / Sonique effects

### Geiss
- **→ / ←**: Next / Previous effect
- **R**: Random effect
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- All other levers (sensitivity, gamma, palette lock, palette randomize, etc.) are right-click context-menu only — see the Visualizations section above.

### Tripex
- **→ / ←**: Next / Previous effect
- **R**: Random effect
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- The effect list, cycle interval, intensity, audio info and help overlay are right-click context-menu only.

### AVS
- **→ / ←**: Next / Previous preset
- **R**: Random preset
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- The preset list, cycle interval and the preset folder are right-click context-menu only.

### Goom
- **→ / ←**: Next / Previous effect
- **R**: Random effect
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- The effect list is in the right-click context menu.

### Corona
- **→ / ←**: Next / Previous palette
- **R**: Random palette
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- The palette list and **Blaze** are in the right-click context menu.

### Smear
- **→ / ←**: Next / Previous move
- **R**: Random move
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- The move list is in the right-click context menu.

### NullPlayer-Fluid
These keys apply in the Visualizations window. In a `.wmz` or Sonique effects area, **⌘→ / ⌘←** change the palette, plain arrows control playback, and there is no fullscreen.
- **→ / ←**: Next / Previous palette
- **R**: Random palette
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- The palette list and **Fluid Settings…** (Finish, Palette, Colors, Intensity) are in the right-click context menu.

### NullPlayer-Fractal
- **→ / ←**: Next / Previous scene (**⇧** cuts instead of fading)
- **R**: Random scene
- **F**: Toggle fullscreen
- **Escape**: Exit fullscreen
- **C**: Manual Only → Auto-Cycle → Auto-Random
- The scene list and **Render Scale** are in the right-click context menu.
- These are the Visualizations window's keys. In a `.wmz` / Sonique effects area only
  **⌘→ / ⌘←** pick the scene ([Visualization Keys](#visualization-keys-every-window-that-shows-one)).

### Art window
- **V**: Effects on/off; **R** / **C** toggle random / cycle while effects are on
- **F**: Fullscreen; **Esc** leaves fullscreen, else turns effects off
- Click the cover for the rating overlay: **1–5** stars, **Delete** clears, **Esc** closes

### Video Player
- **Space**: Play/Pause; **←/→** skip 10s; **F** fullscreen; **Esc** leave fullscreen or close

### Skins
- **Cmd+] / Cmd+[**: Next / Previous skin in the on-screen family's list, wrapping (Skins menu; never changes family)
- **Cmd+Shift+] / Cmd+Shift+[**: Next / Previous favorite skin, of any family, wrapping (Skins > Favorites)
- **Cmd+D**: Add the skin on screen to Favorites, or remove it

### Playlist
- **Enter**: Play selected track
- **Delete**: Remove selected tracks
- **Cmd+A**: Select all
- **↑/↓**: Move selection (Shift extends); **Home / End** first / last; **Page Up / Down** a page

The Classic playlist's **Winamp Classic** style adds Winamp's playlist hotkeys (Ctrl → Cmd, Alt → Option): **Z X C V B** previous / play / pause / stop / next; **L**, **Shift+L**, **Cmd+L** add files / folder / URL; **Cmd+I** invert selection; **Cmd+Delete** crop, **Cmd+Shift+Delete** clear; **Cmd+Shift+1 / 2** sort by title / filename; **Cmd+R** reverse, **Cmd+Shift+R** randomize; **Option+3** file info; **Cmd+N / O / S** new / load / save playlist; **Option+Up / Down** move the selection. Sort by Path has no key (Cmd+Shift+3 is the macOS screenshot); it is in MISC.

### Library Browser
- **Enter**: Play Now (insert and play)
- **Shift+Enter**: Play Next (insert after current; starts playback if the queue is empty)
- **Option+Enter**: Add to Queue (append; starts playback if the queue is empty)
- **Right-click column headers**: Configure visible columns. Artists shows Artist, Album, and Track sections; Albums shows Album and Track sections. Checkbox clicks keep the menu open; each section has its own reset.
- **Right Arrow**: Expand item (artists, albums, playlists, shows, seasons); if already expanded, move to first child
- **Left Arrow**: Collapse expanded item; if not expanded, jump to parent item
- **Tab / Shift+Tab**: Cycle forward/backward through tabs (Artists → Albums → Folders (Local source only) → Playlists (Plists in the UI) → Movies → TV → Radio → Search → Data)
- **Space**: Play/Pause
- **Type letters**: Jump to first matching item by name (type-ahead, clears after ~1s); Backspace removes last character, Escape clears immediately
- **Escape**: Clear search (in search tab) or clear type-ahead buffer

## Data Storage

| Data | Location |
|------|----------|
| Playlists | `~/Library/Application Support/NullPlayer/Playlists/` |
| Skins | `~/Library/Application Support/NullPlayer/Skins/` |
| ProjectM Presets | `~/Library/Application Support/NullPlayer/Presets/` |
| Settings | `~/Library/Preferences/com.nullplayer.NullPlayer.plist` |
| Credentials | macOS Keychain |
| Local Library DB | `~/Library/Application Support/NullPlayer/library.db` |

## Additional Documentation

The public version of this guide is at https://nullplayer.fyi/user-guide/. Its source is
`user-guide.md` in the separate site repository, `ad-repo/nullplayer-www`; update both when a key
changes.

## Quick Tips

- **Drag & drop** files/folders onto the player to add them
- **Right-click** anywhere for the context menu
- **Shift+Click** for multi-select in playlist/browser
- Windows **dock automatically** when dragged near each other
- **UI Size** offers 50%, 90%, 100%, 105%, 110%, 115%, 125%, 135%, 150%, and 200% in both modern and classic UI; size changes apply live instantly (no restart); AIMP skins also offer 25%, 30%, 40%, 60%, 70% and 80%
