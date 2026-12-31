# AIMP skin format

Reverse-engineered from Kanono (`.acs4` + `.acs4proj`), Soot and Vega MP-120 (`.acs5`), and the 16
`.acs3` decks of the corpus. The Python
reference tools used to decode it are kept outside the repo; `AIMPSkinArchive`,
`AIMPSkinImage` and `AIMPNode` are the Swift readers. Every one reads bytes through `AIMPSkinBytes`
(little-endian, bounds-checked, XOR-aware), inflates through `AIMPSkinZlib`, and reads INI text
(`main.ini`, `.lng`) through the shared `INIFile` (`INIFile+AIMP`, as Delphi's `TMemIniFile`):
sections and keys in any case (AIMP 2 writes `[Skin_OPtions]`), a repeated header carrying on its
section, `;` and `//` lines comments, file order kept, a value's leading spaces kept and its trailing
ones dropped (a `.lng` caption keeps them: `writtenLines`).

## Containers

All four carry the same metadata block after their header (AIMP 3.0's `.acs3` excepted): a `u32`
length, then that many bytes: three UTF-16LE strings (`u16` character count first: name, author,
description), a `u8` preview flag and a Windows BMP. The BMP's own file header can overstate its
size (by about a kilobyte in many `.acs3`): it ends where the block does. The body starts right
after the block.

| Format | Header | Scrambling | Body |
|---|---|---|---|
| `.acs5` | `ACS5`, `u8` 0, `u32` engine version (500), `u8`, `u8` key length (16), the key in plain text | everything after the key, the metadata length included, XORed with the key, indexed by file offset mod key length | `u32` count, then entries `{ name (u16 LE count + UTF-16LE), u8 kind, u32 size, u8 packed, packed ? (u32 packed size, 2-byte zlib header, raw DEFLATE) : bytes }` |
| `.acs4` | `ACS4`, `u8` 0, `u32` engine version (450 or 400), then the marker `3SCA` at 9 under the key | a 4-byte key, byte `i` of the file XORed with key byte `i mod 4`; the marker gives all four away. The metadata (from 17) and the zlib stream are XORed; the metadata length (at 13) and the inflated size are plain | plain `u32` inflated size, then one zlib stream: `u32` count, `{ name, u32 offset, u32 size }` × count, blob (identical files share bytes) |
| `.acs3` | `ACS3`, `u8` kind. 6: `u16` engine version (350), 2 bytes, the marker at 9; 3 and 5: the marker at 5; 1 and 2 (AIMP 3.0): the marker at 5 and no metadata | as `.acs4` | as `.acs4` without the inflated size; kinds 1 and 2 have it right after the marker, at 9 |
| `.acs4proj` | `ACSJ`, as `.acs4` with the marker in plain text | none | `u32` count, then inline entries `{ name, u32 size, bytes }` |
| `.acs` (AIMP 2) | `ACSP`, `u8` version (2 or 3), name (32 bytes) and author (35), NUL-padded, Windows-1251; `u32` entry count at `0x48` | none | no metadata block; one zlib stream from `0x4C`: entries back to back, `{ name, u32 size, bytes }`, the name 32 NUL-padded bytes (version 2) or a `u8` length and the name (version 3) |

The `.acs4` zlib stream's Adler-32 trailer matches its data in only 49 of the corpus's 193 `.acs4`: read the stream as raw DEFLATE after its 2-byte header and ignore the trailer.

Readers before 2026-11-02 read the strings as big-endian from one byte earlier, which matches for
Latin-1 text under 256 characters only: Cyrillic names and long descriptions broke it.

AIMP 3.0's `.acs3` (Vega AIO v1.01, kind 2, and the BMP skins of kind 1) has no metadata. Its name
and author are `main.ini`'s `[FILE]` `SkinName` and `Author`, its preview `preview.bmp`. The forms
are not SXML/BXML trees: see *AIMP 3.0 forms*.

`.acs5` entry kinds, and the extension `AIMPSkinArchive` gives them:

| Kind | What | Name |
|---|---|---|
| 1 | `ACLIMG32` image | `.img` |
| 2 | `SXML` image set (one image per DPI: 96, 120, 144, 168, 192) | `.imageset.xml` |
| 3 | `SXML` form or `Schema` | `.xml` |
| 4 | TrueType font | `.ttf` |
| 6 | language, UTF-16 INI | `.lng` |
| 7 | FastScript syntax tree (`FSXMLBIN`) | `.fsxml` |

`.acs5` images exist once per DPI: `name`, `name-120` … `name-192`. The loader decodes the 96 DPI
ones only.

## ACLIMG32 images

Entries end `.img`, or `.myimg` in some older `.acs4` skins (Sony TC-MR2); same format.

`ACLIMG32`, `u32` version, `u32` chunk count, then chunks `{ 4-char tag, u32 size, data }`:

| Chunk | Contents |
|---|---|
| `bits` | `u32` format (3), width, height, **premultiplied** BGRA, top row first |
| `bitz` | `.acs5`: the same with a `u32` packed size, then zlib |
| `layt` | `u8` orientation (1 = frames stacked), `u32` frame count, 4 × `u32` nine-slice margins (left, top, right, bottom), 4 × `i32` content margins (where a caption starts; signed: FLAT DARK's text keys write -1 above and 1 below), `u8` at 37 as `ASEIMG32`'s fill byte, then two stretch spans `x, width, x, width` (§ *Stretch spans*, below) |
| `draw` | `u32` flags: bit 1 (2, 3) turns the stretch spans off, the picture then filling by its margins and fill alone (Terran's 616-px window frame, sliced 248 and 247, names columns 236–260 and 261–261 that AIMP 5.40 does not draw by; tested with synthetic pictures at 0–5); other bits unknown. `u8` how a frame fills a larger rect: 0 nine-sliced, 1 tiled (Soot's noise grain), 2 centred: with no margins at its own size (glyphs on flat keys; Vega's 9-px scroll dot); with margins nine-sliced the other way round, the middle at its own size and the margins stretched over the rest, shared by their widths (Kvadro Dark's 4-px group header, sliced 1 and 1, a rule the header's width); along a side with no margins it stretches whole |
| `fram`/`ifam`, `XDPI` | per-frame flags (unknown); design DPI (96) |

No `bits`/`bitz` chunk: a solid fill stored as a colour (not decoded yet).

**Stretch spans** (`layt`'s two `x, width` pairs): Columns where they fit across a frame (frames side by side each take them), drawn over the margins and whatever the fill, the picture stretched plainly down the rect; with no margins, rows where they fit down the picture and not across a frame, as CyberLink PowerPlayer's scroll track and WMP 12 BS's strip of four 108×200 hover keys (`Button53`, rows 1–22 and 174–200: AIMP 5.40 draws its glyph its own size in a 500-px key; the corpus has no span that fits only across a tall picture); spans that are on take the margins' place, so a picture with margins and spans fitting only down it is stretched whole (AIMP 5.40, a synthetic 12×60 picture sliced 5 and 5, spans at 20 and 40: every part grown 2.5×), a centred one (`draw` byte 2) only down its rect, its own width at the left (J.R ThunderStorm's right frame, #1380). The extra length is shared half each, the near span the smaller half; a span of no width takes none (Kibtech skin AIO's 20-px top panel, columns 10–19 and 20–20). Rest unknown.

## ASEIMG32 images (`.acs3`)

`.myimg` entries: `ASEIMG32`, `u32` version (1), `u32` pixel bytes, 2 bytes, `u32` frame count (at
18), `u8` 1 where it is hit on a frame's drawn pixels (22; `ASEIMG32` also holds 2, which
takes no click in AIMP 5.40 on the two switches tried, and is read as 0: backlog row 203) and `u32` that frame (23), `u8` orientation at 27 (1 = frames stacked), 4 × `u32` nine-slice margins from 28
(order unconfirmed), 18 bytes, `u32` width and height at 62, then premultiplied BGRA from byte 70,
then a byte per frame (some skins 16 more). AIMP 3.0 calls the same layout `MySknImg`, and keeps a
0×0 one for every object, drawn or not. The `u8` at 44 is how a picture fills and the four `u32` at
45 are two columns `x, width, x, width` that share the extra width while the rest keeps its size
(Vega AIO's transport panel): AIMP 5.40's conversion to `.acs5` copies `ASEIMG32`'s unchanged into
`ACLIMG32`'s `draw` byte and `layt` spans (0 nine-sliced, 1 tiled, 2 centred), as it copies the
margins. `MySknImg` counts its fill from 1 (0 and 1 nine-sliced, 2 tiled, 3 centred), and the
conversion lowers it by one (Lost Minimal, ESET NOD32): Crysis 2 Nanosuite's hex wallpaper, 2,
repeats down its playlist. NullPlayer reads the fill and the columns so, for every fill. The rules
for `draw` 2 and for the spans (above) were found with synthetic `ACLIMG32` pictures in AIMP 5.40
under Wine (ad-repo/nullplayer#874).

## AIMP 3.0 BMP pictures

`.acs3` kind 1 keeps its pictures as Windows bitmaps (`AddBtn.bmp`): `BITMAPINFOHEADER`, uncompressed,
mostly 32 bits with straight alpha (every alpha byte 0: opaque), else 24 bits, rarely 8 with a
palette; bottom-up. What `ASEIMG32` keeps in its header is the object's `main.ini` section:
`SkinFrames`, `SkinLayout` (1 stacked, 0 side by side), `Margins` (left, top, right, bottom),
`StretchMode` and `TLC`/`TRC`, the two stretched columns as `left, top, right, bottom`
(`TRC=281,0,281,0`, empty, for none). A bitmap stretches by its columns whatever its `StretchMode`,
as an `ASEIMG32` does: AIMP 5.40 keeps aero_style's oval (`texture1`, `StretchMode=0`, columns at
its two transparent ends) its own width under the transport keys (ad-repo/nullplayer#1104; 20 of
the installed bitmap skins give such columns, 4 of them drawn wider than the picture at their
opening size). `SkinHitTestMask` 1 with `SkinHitTestMaskFrame`, as `ASEIMG32`'s bytes 22 to 26, says
a button or a switch takes clicks only where that frame draws: any of its frames, often its resting look,
a state's, or a leftover one that is only a mask. AIMP 5.40 takes none beside it (Crysis 2 Nanosuite's Next), nor anywhere where the
frame is blank (PCB's Repeat and Shuffle labels, lamps only), and the control under it gets them
(Gentator's transport keys under its mute ring). `SkinHitTestMask` 0, or a frame it does not have, leaves
it to the layout: a switch its whole rect (ESET NOD32's mute), a button its own pixels first
(ad-repo/nullplayer#1242). Only keys and switches read it here, not sliders (backlog row 203). One decoder (`AIMPSkinBitmap`) reads these and
AIMP 2's: magenta `FF00FF` is clear in both (`AIMP 2 (.acs)` below).

## AIMP 3.0 forms

`AIMPSkinAIMP3` reads them straight into the model, no AIMP 4 XML between: `main.ini`'s objects
become typed `Object`s (a `Kind`: text, time, status, spectrum, AIMP's own object…), the layout
documents a tree of `Shaped` items holding a `Spec` per control, and `Build` reads those into
`AIMPSkinItem`s and `AIMPSkinControl`s, numbered as an AIMP 4 form's are. What the format decides
of layout is `AIMPSkinDialect`'s (`sizesBySkinState`, `listKeepsRoom`, `controlsOutliveItems`).

- `MainFrame.xml` is the item tree, attribute style: `<item Class=… Name=… Align=… AlignLevel=…
  AlignMargins=…/>`. `TAIMPLayoutContainerItem` has a picture named after it,
  `TAIMPLayoutTextureItem` is a picture, `TAIMPLayoutItem` groups, `TAIMPLayoutDockSiteItem` holds
  a frame: `<Name>.xml` (`PlaylistFrame.xml`; `EqualizerFrame`'s is `EqFrame.xml`), the playlist
  tabs (`TabCtrl`) or the playlist (`Container`). No `Align` is top; lower `AlignLevel` docks first.
- `main.ini` (UTF-16) places the controls. `[Parents]` names each one's item; its own section has
  `PlaceAnchors`, `PlaceMargins` (Delphi, as `PlaceInfo`), `PlaceWidth`, `PlaceHeight`, `ZOrder`
  (back to front). Unused objects are parked left of or above their item; objects past its right
  or bottom edge show when the window grows (Vega AIO's EQ, right of its info panel). An item with
  `ClipChildrens="1"` shows and clicks its objects only within its rect (AIMP 5.40 opens AIMP Win7
  at 596x522 with no equalizer sliders under its cover panel; they show once the panel grows over
  them); without it they outlive the item.
- `[MainFrame] SizingHitTestAreaWidth` makes the window sizable from its edges (the root item's
  `SizingHitTestAreaWidth`; the window drags from its right and bottom edges, no smaller than the
  natural size, and keeps the size per skin). `AIMPEQDisplay` is the EQ curve: `EQVISE` the curve,
  `EQVISL` the preamp line.
- What a control is: `[CustomObjects]` (`ClassTextLabel` with `Template`, `Font`
  `name,BGR,height,style`, `TextAlign` 0 left, 1 right, 2 centre; `ClassNumLabel;4` time,
  `Static=1` the duration, `;5` bitrate, `;6` sample rate; `ClassStatusLabel;2` a picture per play
  state; `ClassSeekBar`, `ClassAnimator`, `ClassSpectrum` with `Peaks` bars, each revealing
  the `<name>Peaks` picture (the display lit) where the skin has one, else filled with `Color`;
  `Orientation=1` hangs them from the top, the picture as stored (AIMP 5.40 on ABP Black and ABP
  White: their dark and pale gradients, never the orange `Color`; AIMP's own `Spectrum` object is
  read the same way; with `SkinHitTestMask=1` its own picture is the bars, unless that picture
  draws nothing: aero_style's all-key-colour `Spectrum` lights `SpectrumPeaks`, as its catalogue
  screenshot shows, A146); `ClassCoverArt`; `ClassLevelGauge`, and the Mini Player's `TrayLC`/`TrayRC`
  with the same keys, a level meter: a `Gauge` on `prvVisual.LevelL` (`Source=0`) or `LevelR` (`1`;
  with no `Source`, a Mini Player meter's name says), its `Style` the gauge's `Kind` (0 a bar from the
  left, 1 from the right, 2 from the bottom, 3 a filmstrip: `layout.md` § Controls), eased at its
  `ReactionSpeedLevelUp`/`Down`, as AIMP's conversions make them (Gentator v1.0's needles, 220V AIO's
  and A simple series' bars; 189 objects in 48 of the 359 AIMP 3.0 and AIMP 2 skins installed,
  2026-12-24, and the Mini Player meters of 318 of them); `ClassRating`
  the playing track's rating, five stars of its picture `IndentBetweenDigits` apart (AIMP's
  `IndentBetweenFrames`), bound as AIMP's conversion binds it to `prvPlayingFileInfo` `Mark` and
  `MarkAvailable`, shown while a local file plays, rated or not, as AIMP shows its unrated sample's
  five empty stars), else `[Clones]` (a copy of AIMP's object), else
  AIMP's object by name: `PlayPauseBtn` (play's four frames, then pause's), `PrevBtn`, `Shuffle`
  (a switch: three frames off, three on, a mask), `VolumeBar` (`Orientation` 0 upright, 1 across,
  2 a knob through its frames), `MenuBtn`, `AddBtn` and the other popup keys, `AIMPOptions`,
  `FileCopy`, `FindBtn`, `PlsManBtn`, and `SleepBtn` (`acOptionShutdown`), `HelpBtn` (`acHelp`),
  `Utils` (`pmUtilities`), which NullPlayer does not do and so dims with "Not available in
  NullPlayer" (`AIMPSkinLayout.unavailable`). AIMP's conversion leaves `NextPLS`/`PrevPLS` out
  (Siveria v1.2), so they stay pictures that take no click.
- `[Playlist]` gives the playlist's fonts (`Nrm`, `Act`, `Sel`, `SelAct`) and colours (`BK`, `ABK`,
  `SBK`, `SABK`); `[TabCtrl]` the tabs' (`ActiveTab`).
- `Infobar` is the running line. Its picture's first frame lies under the text, a second over it
  (220V AIO fades its line out before its lamp; A144). A click on it opens File Info, as the
  `FileInfo` key does (A151).
- `PlaylistScroll_up` and `PlaylistScroll_down` are the bar's arrow keys, named the other way round
  from where they stand: `_down` (every one seen is ▲) at the top, `_up` at the foot (aero_style,
  Light WMP12 Aero, CMD, Eternal v1.0 in AIMP 5.40). Each is four states across unless its section
  says; the track picture runs under the whole bar, the thumb between the keys, and a click on one
  scrolls a row (A145).
- `PlsLBrdr` and `PlsRBrdr` are the list's side borders: drawn down the `Container` site's edges, the
  list and its `PlaylistScroll` bar between them, as AIMP 5.40 draws them (A simple series' 9 and 10
  px, Siveria's, Granatum's; AIMP 2 skins' `.bmp` alike). An AIMP 3.0 list is no shorter than the taller
  of them; the measured counts are in `docs/aimp/backlog-archive.md` (A136). An AIMP 2 list keeps
  `playlistMinimum` instead (below).

## AIMP 2 (`.acs`)

`AIMPSkinArchive+ACSP.swift` reads the package, `AIMPSkinBitmap` the pictures, and `AIMPSkinAIMP2`
turns `main.ini` into AIMP 3.0's `Object`s and a typed layout (`AIMPSkinAIMP3.Layout`, no AIMP 3.0
document between), which AIMP 3.0's `Shape` and `Build` read into the model. Its list is AIMP 5.40's
(group headers, two-line tracks, the skin's own list colours), opened at one group and one track's
height (`AIMPSkinDialect.playlistMinimum`, 54 px, measured on Yellow v1.1, T-Black and EuphoriaLux v1.0;
82 of the 161 paired skins open within 3 px of AIMP, and the list room AIMP adds on the rest follows
nothing in the skin's files, A134). With no floor 84 of 161 match, but Yellow and T-Black lose, so 54
stays; the best file value for the added room (`PlsLBrdr.bmp`'s height) fits 33 of the other 91;
AIMP's own `.acs5` conversions of the skins match 8 of 161;
an equalizer the layout leaves out is a window of its own (`EquaForm`).
Version 3 (124 of the catalog's 166) leaves the header's name empty and credits it in `main.ini`'s
`[FILE]`; one package (version `0x20`, Dark Lagoon) is scrambled and stays `AM0011`.

- **Pictures.** Windows bitmaps: `<Object>.bmp` (version 2: `<Object>_skin.bmp`), 24-bit mostly,
  32-bit with straight alpha, a few 1-, 4-, 8- and 16-bit, some with a core header. Magenta `FF00FF`
  is the key colour (clear). They decode when drawn, as every picture does; the layout below re-cuts
  them from their headers. States
  sit side by side: `SkinFrames` of them, else as many as the object's width fits. A slider's lit
  track is `<Object>_sel`, its thumb `<Object>_thumb` (one frame). Digit strips (`time`, `BRINFO`;
  `SRINFO` borrows `BRINFO`'s) are 13 glyphs as AIMP 3's. The equalizer's bands share
  `AIMPSlider9`'s picture when they have none. `PlaylistRating` is four states of one star, the first
  an unrated track's. The Mini Player's level meters (`TrayLC`, `TrayRC`) are two states one below the
  other, unlit then lit, in 211 of the catalog's 212 (#1297). A panel's picture often keeps a flat red or
  brown where an object goes: seeing it means that object, or one state of it, is not drawn.
- **Panels.** An object's `[Parents]` value is its panel: `MAIN` is `MainClient` over `BottomDock`
  (two stacked states, the second docked to the playlist; the dock keeps its own width, even past
  `MainClient`'s: Hameleon All-In-One's 348 px under a 338-px player), `EQ` is `MainEquaFrame`
  (version 2: `Client`), `TOP`/`BTM` the playlist's `TopPanel`/`BottomPanel`, `ContainerN` a skin's
  own panel (`[CustomObjects]` `ClassContainer;PlaylistFrame` or `;MainLayoutBox`). `TCCTRL`
  (picture `TrayCtrl`; version 2: `[TC_PARENTS]` empty) is the Mini Player (`TrayControl`) and
  `TCINFO` (`TrayInfo`; version 2: `INFO`) the strip 2 px over it (`TrayControlFlow`), as AIMP
  5.40's conversions of Azenis 2, EuphoriaLux v1.0 and Millenium v1.0 write them (#1170). An AIMP 3.0
  skin lays the two out in `TrayControl.xml` and `TrayControlFlow.xml` (194 `.acs3` skins have the first,
  111 of them the second; Desktop Player's catalog picture shows both, #1301): `Shape.miniPlayer` makes
  both kinds, and a layout that takes no room is none.
  `QFIClient` (quick file info) and `PlaylistFrame` (the detached playlist's title bar, over
  `PlsTopDock`) are AIMP's windows; `PlsMenu` and `PlsClose` are that title bar's keys even where `[Parents]` names
  `MAIN` or `BTM` (AIMP 5.40's conversions of 24 skins, #1169). A panel clips what lies outside it.
- **Layout.** Version 3: `MainLayout.xml` and `PlaylistLayout.xml`, sibling `<item Align Level
  Control>` elements with no root (`Control` a panel, `MainFrame`, `EqualizerFrame` or
  `PlaylistFrame`). The playlist frame is `PlsLeftBar`, `PlsRightBar` and `PlsBottomBar` round the
  playlist layout (`TabCtrl`, `TopPanel`, `BottomPanel`, `Container`). An equalizer the main layout
  leaves out (`AllInOneMode=0`) is a window right of the player (`[EquaForm]`) that `EQBtn` and the
  equalizer's `HideBtn` show and hide. Version 2 has no layout files: the player over the playlist,
  its tabs over the top panel when `[SKIN_WIDTHS]` `TabCtrlIsUp`.
- **Tab row's height.** With no bar picture of its own it is as tall as its tab, unless it docks in an item
  drawn with a picture, whose height it keeps (Millenium v.2.0: 30 px under a 31-px tab).
- **Tab row.** `[TabCtrl]` (version 2: `[SKIN_WIDTHS]`, the font in `[SKIN_FONTS]`): the lit tab starts
  `Offset` px in, its caption centred between `ActiveTabMargineOffset` + 2 px at each side and
  `ActiveTabTextOffset` down, as AIMP 5.40's conversions write it (#1169). The keys that scroll the tabs
  are `TCP` (‹) and `TCN` (›), four states a picture, at the row's top: both at its right end with
  `ScrollBtnPlacement` 0 or none, one at each end with 1, the tabs in the room between; dim (the fourth
  state) while every tab is in view. Matches AIMP 5.40 on 14 skins, both placements (#1298). An AIMP 3.0 skin
  with no `[TabCtrl]` keys gets `TabRow`'s defaults (no offsets, left-aligned, the standard font);
  AIMP's own are not measured, as no corpus skin lacks them.
- **Sizing.** Version 3 sizes by height unless `[File] FormDisableResizing=1` (6 of 124 skins; 98 leave the
  key out): AIMP 5.40 drags Black Lineage 3 (290x218 to 290x338) and Breeze v1.2.1 (383x248 to 383x368) from
  the bottom edge, neither with the key (#1296). Version 2 has no such key and sizes by height too: AIMP 5.40
  drags Azenis 2's deck from its bottom edge, 275 to 475 px, its width locked (`windowWidthFixed`); its
  equalizer window does not size (#1170,
  `AIMPOracle/pairs/2026-12-22-azenis2-sizing`). Only Azenis 2 is measured against AIMP;
  Black Ice v1.02 and Yellow v1.1 grow cleanly on NullPlayer, the other 38 are not looked at. AIMP's floor is 275, which NullPlayer does not enforce yet (A134).
- **Objects.** Version 3: a section per object, `Bounds` (left, top, right, bottom in the panel),
  `ParentBounds` (the panel as saved), `Align` (0 keeps the left edge, 1 the right, 2 both, 3 the
  proportion), `Font`, `TextAlign`, `Digits`, `Orientation` (0 upright, 1 across); empty bounds for
  unused objects. Version 2: `[SKIN_OBJS]` bounds, `[PARENTS]` (none for the equalizer's),
  `[SKIN_WIDTHS]` `<Object>_align`, `<Object>_HORIZONTAL`, `<Object>Digits` and the playlist's
  `Switch_*` colours, `[SKIN_FONTS]`, `[SKIN_TEXTALIGNS]`, `[SKIN_RECTS]` `<Panel>_TLC`/`_TRC`,
  `[SKIN_VIRTUAL_OBJS]` (clones), `[TC_PARENTS]` (tray). The list's body is `Switch_BK`,
  `Switch_SBK` the selected row; a `Switch_BK` of -1 gives the body to `Switch_SBK` (Yellow v1.1;
  #1170). Object names match AIMP 3's in any case; AIMP 2's built-ins become AIMP 3.0's custom
  objects (`time`, `BRINFO`, `SRINFO`, `PlayerMode`, `Spectrum`, `seekbar`,
  `iTitle`/`iArtist`/`iAlbum`/`iGenre`; `ClassTextLabel;N` shows title, artist, album, year, genre
  for N 1–5, inferred from the labels' widths).
- **Stretching.** A panel's `TLC` and `TRC` (`x1,0,x2,0`) are the two columns that take a wider
  rect's width (`AIMPSkinImage.StretchColumns`).

## Documents

`AIMPNode.parse` takes all three encodings.

- **`SXML`** (`.acs5`): `u32` offset of the name table (from byte 12), `u32`, `u8` version, root node.
  A node is a varint name index and flags (1 attributes, 2 children, 4 text), then text (varint
  length + UTF-16LE), attributes (varint count, `{ varint name index, varint length + UTF-16LE }`),
  children. The name table is a varint count of `{ varint length + ASCII }`.
- **`BXML`** (`.acs4`): `u32` version, root node. A node is a `u16` ASCII tag and the same flags,
  then text (`u32` length + UTF-16LE), attributes (`u32` count, `{ u16 ASCII, u16 length + UTF-16LE }`),
  children (`u32` count). Only an `.imgset`'s `<image dpi="96">` carries text (its picture's name);
  `scripts/aimp_test_skin.py`'s BXML reader and writer return every corpus `.acs4` form and image set
  byte for byte; its `pack` writes only `.xml` entries back as BXML, so an unpacked image set is packed
  as text XML.
- **Text XML** (`.acs4proj`, `.acs3`; AIMP 3.0's attribute-style layouts).

## Scripts

FastScript (Fast Reports' embeddable interpreter), PascalScript dialect. `.acs4` (`*.script`) and
`.acs5` (`*.fsxml`) both ship FastScript's syntax tree in binary (every one of the corpus's 2,339
`.script` files in 193 `.acs4` skins, 2026-12-11; none is source): `FSXMLBIN`, then nodes of
`{ u16 + UTF-16LE tag, u16 + UTF-16LE attribute text, u32 child count }`. A `var` parameter is
`varparams` then `var` inside `parameters`; an initializer is `init` holding an `expr` after a
`var`'s `type`. How they run: `layout.md` § *Scripts*.
