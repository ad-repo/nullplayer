# Winamp Modern (`.wal`) — Corpus Runner Plan

> **Edited only through `skills/skin-intake` § *Changing the plan*.** That section lists every edit
> this file takes and when; anything it does not list — progress, session notes, rewrites — goes
> elsewhere or nowhere.

**Status (2026-10-19): instruments frozen; the work is fixing.** The corpus tooling is built and
documented in `skills/winamp-modern-skin-guide/reference/harness.md`. What is open is the backlog
in `tasks/WINAMP5_TASKS.md` — that file, not this one, records what is done.

## The loop

This loop is for **backlog rows**. An intake batch runs by `skills/skin-intake`; rows its pass
files come back here.

1. Take the top row of *Corpus plan queue* in `WINAMP5_TASKS.md`. Skin-dead loader gaps
   (B175–B181) first, then the MAKI method rows (B182–B201, B206–B207).
2. Batch rows that share a seam — several effort-S method rows are one session.
3. Implement, with a unit test per method or loader rule.
4. Re-measure: `scripts/wal_demand.sh` for method rows, the quarantine census for loader rows, and
   the sharded render sweep (`scripts/wal_render_sweep.sh --shards 10`) as the regression gate.
5. Close the row into `backlog-archive.md` with its before/after number. Nothing else to update.

**No new instruments.** A row may need a probe to find its cause; that probe serves the row and is
not a plan step. Parked (§7): the rest of the menu sweep, state-space enumeration, the
supported-surface manifest. Re-open one only when the queue runs dry or a fix needs it.

**Parked rows:** B208–B210 are investigations from noisy suspect rules (a `Timer` also drives clocks
and tooltips). Re-run `wal_motion_sweep.sh` / `wal_interaction_sweep.sh` after the method batch
lands — many of those suspects are handlers aborting on the methods above — and only then decide.

### Done: the B169 intake, promoted to gold (2026-10-22)

The 25 skins B169 admitted to Silver were tried in the app, fixed skin by skin, and **promoted to
gold on 2026-10-22** (manifest tier, files moved to `WinampModernCorpus/gold/`), with rows on
`skin-compatibility.md` (24 B, 1010 Fullscreen C). Each fix is
general, so it applies to every skin with the same shape, named after the skin that showed it.

| Skin | What was wrong | Fix (where) |
|---|---|---|
| Mac OS X Panther, New_Night | A library or browser wider than either side of the player was clamped onto the player. | The tiler also tries the region's corners and takes the least-covered candidate, counting the player 4× (`WinampModernTiler`, `App/WinampModernTiler.swift`) |
| CopperdeckII | Every window hung 178px off the player; the shade collapsed to 1px; the video window opened 2147 wide | Tiling uses the player's `snapadjust*` edges; a `linkwidth` entry keeps the entered layout's declared height; the content fit ignores an axis the skin sized with an absolute number |
| Anunaki | The LCD was empty | A sizeless `<CustomObject>` takes the size of the group it hosts |
| WinampAzenis2 | Switch, Prev, Next and the search buttons were blank | A plain `<button text=…>` draws its label; an `embed_xui` wrapper passes its label down |
| NEO_CLASSIC | The 259px album-art pane was missing; the invisible crossfade toggle drew a font sheet | A sizeless group redefinition keeps the earlier size; a bare `image=` falls back only when `activeimage` is set |
| Symplicipod | The library mounted twice (once blank white) and the playlist had no window | A container's actual contents outrank a `component=` that contradicts them; `:componentname` resolves inside a longer title |
| Official_Tristania | The ticker drew small, in the default font | An `embed_xui` wrapper passes typography down to its `<text>` |
| BOOM (97 skins) | Window titles were not uppercased | `forceuppercase`/`forcelowercase` |
| krazyPlayer | Every frame title read `@COMPONENTNAME@` | `@COMPONENTNAME@` resolves |
| Prakrit | The equalizer window was an empty frame; the player body was see-through | A plain `<group>` gets `onSetXuiParam` for the params it does not use itself; a `sysregion="1"` `<rect>` is backed black |
| Simple | Every button drew its symbol's group id as a label | `onSetXuiParam` arrives in document order |
| Nitrous_Audio_CTI_2_Glass | Monitor mode never moved; the title bar was under the menu bar | Only a write after its own origin was read counts as a round trip (B61); monitor height leaves out the menu bar |
| 1010_Fullscreen | The transport left the canvas; the window was taller than the screen | `getGui*` on a relative axis returns the skin's markup value, not the resolved box; viewport is the work area; a window taller than the screen keeps its top on screen |
| --Vortex-- | The 505-wide player became a 180×1169 strip | A write to a layout that is not showing is not applied to the window; winhelper crops a glued window group |
| Alpha_Media_Player_X5 | The player scaled itself past both screen edges | A skin's `setScale` is capped at the largest UI Size that fits on screen |
| wTunes | The right 25px were cut off | Layout sizes are trimmed (`w=" 300"`) |

Second pass, the remaining eight (Dronev11, JRS, shark5, cPro2__minimal_1_1, Zygote,
CPro_Winamp_for_Mac_Sync, LogicallityV1_0, machina):

| Skin | What was wrong | Fix (where) |
|---|---|---|
| machina | The help window drew on the bare desktop; its switch button drew 0 tall | A standard frame in a backgroundless layout paints `wasabi.frame.basetexture` (`WasabiRenderer.frameBaseTexture`); a labelled `<Wasabi:Button>` with no `h` is 20 tall |
| machina | An empty video window opened at launch, missing from the Windows menu | The B97 video exemption reads the container's own `hold=` — the catalog is not built yet at that point (`applyDefaultContainerVisibility`) |
| JRS (~220 skins) | The playlist had no Add/Rem/Sel/Misc/List anywhere | A playlist frame's `<LayoutStatus>` gets the command bar, hidden where the skin has its own `PE_Add` (`WasabiStandardFrames`) |
| Dronev11 | The compact player could not be dragged anywhere | Ghost artwork is window: `hitTest` counts it and `pressTarget` hands the press to the layout (`WinampModernMainView`) |
| Mac OS X Panther, Core-X5, Ebonite | Cover windows never showed a cover, local or streamed | One recogniser for "a cover beside the playing file, or the file itself" answers all three script families from the host's artwork, a late cover is offered again, a missing `Map` is 64x64, `new PlEdit` is the singleton (`WinampModernTrackFolderImage`) |

The other skins showed nothing more on a first look. Left: Dronev11's playlist info sits high in its
bar (cosmetic), and its own cover script (`behaviors.m`, `file://` only) still finds no cover. Filed from the code review: B216 (check `.wmz`
placement after the tiler change, then move the tiler out of `WindowManager.swift`) and B217 (one
type-name accessor; one button-label rule).

Third pass, at promotion (2026-10-22):

| Skin | What was wrong | Fix (where) |
|---|---|---|
| Nitrous_Audio_CTI_2_Glass, 1010_Fullscreen, ClassicPro maximize | Monitor/party mode opened 1.35× the screen at 135% UI Size | `getScale()` answers UI Size (`hooks.uiScaleQuery`); the skins size to `viewport / getScale()` |
| 1010_Fullscreen, corneramp_redux, Shield_Amp | EQ bands bunched left; theme buttons cut to "Pr…" | A literal `relat*="%"` is percent mode (`WasabiGeometry.percentFlag`) |
| 1010_Fullscreen, impulse | Clock colons drew as gaps | A bitmap colon draws its whole atlas cell; only the advance narrows to `timecolonwidth` (`BitmapRun`) |

Left open on 1010 Fullscreen (graded C): its song title draws ~12px low and overlaps the clock.
Aligning skin-shipped TrueType by cap top fixed it and moved ~50 other skins wrong (corneramp, Winamp
2000, CPro for Mac), so it was rolled back; the cause is unknown without a Winamp reference.

Follow-up on `fix/wal-scale-events` (PR #593), for the two rows the promotion filed:

| Skin | What was wrong | Fix (where) |
|---|---|---|
| Alpha_Media_Player_X5 | Its 135% UI Size stayed for every skin after it, in any mode and after a relaunch (B238) | `WindowManager` keeps the user's level beneath a skin's `setScale` level; the next skin load goes back to it, and mode switch and Save State carry the user's level |
| Nitrous_Audio_CTI_2_Glass | Monitor mode stayed sized for the old UI Size after a change (B239) | A UI Size change sends `onScale(newScale)` to each showing layout (`dispatchLayoutScale`) |

Left open from it: B244 (a layout hidden during the change misses `onScale`) and B245 (the host
playlist under Nitrous overflows the screen at 135%).

### Done: intake #2, promoted to gold (2026-10-24)

The 25 skins admitted at `2987be4e` were worked by `skills/skin-intake` on `feat/wal-intake-2`, all
passed by the user in the app, and promoted to gold on 2026-10-24 (manifest tier, files moved to
`WinampModernCorpus/gold/`), with rows on `skin-compatibility.md` (21 B, 4 C). The per-skin record is
`intakes/intake-2.tsv`. Each fix is general, named after the skin that showed it.

| Skin | What was wrong | Fix (where) |
|---|---|---|
| DDtank Glass, Fuzzy Muffins | Equalizer and about drew on the bare desktop; an opaque mask showed through panes | A layout paints its backing whatever `drawbackground` says (`138f9161`) |
| hm_Touch | Big timer drew nothing | A negative `<bitmap>` x/y pads with transparency instead of clamping |
| Winamp Single GUI | Films opened outside the player; lower body lost | `isVideo()`, an in-player holder beats a declared Video container, Video Player detaches; region cuts after fills (`9c2ab6cb`) |
| RODE 3 Lite | A transparent slider panel swallowed 24 controls | A group hit-tests through its background's alpha |
| ArmorAmp | Spectrum spilled over its bezel; EQ drawer button dead | An unpainted group clips to its background's alpha; numeric character references decode (`94789d61`) |
| MIDISUI | Vis drawer slid over buttons; LED dots over labels; back button quit the app | Animated groups clip to their children's union; a group's `image=` is not art; the fallback close yields (`a62f4b5e`) |
| MD Ganbare Rakkatan, M3 | Player opened 816 wide / cut off | An alphabackground layout sizes by its art (B254) |
| Moon Groove | LCD, ticker and playlist bar wrong | `setActivated` raises `onActivate` only; one-shot `play()`; 114px command bar; `setAlternateText` expires (B255–B258) |
| Mad Magazine, EMP2 | Playlist under its title bar; library 450 wide | A frame's border is its strips' opaque art (B260) |
| Vision, H2O Liquid | Frames see-through; Configuration text cut at the top | Untextured frames take the list colour; an overfull paragraph top-aligns (`c0e927a2`) |
| CPro_iPhone3gv2, Big Bento Win10 | Every clicked tab stayed lit; icon under the active layer | Toggles flip on press; a wrapper's image replaces the embed's placeholder (`d78034ce`) |
| CPro_iPhone3gv2 | Shadow drew four phones | Overfull grid edges clip instead of squashing (`3c90943d`) |
| Slimline XP | Fallback playlist 3.7× and screen-wide | `.wal` fallback windows do not read the player width as a zoom (`c706a1b4`) |
| cPro KAO, Big Bento | Analyzer gaps: an uneven comb at `thin`, seams between colour bands | Thin bars abut; ramp slices on whole pixels (B264) |
| Winamp Portrait | "Collapse" tab label ran off the window | A text's em is a whole pixel, rounded down — moved 126 skins' text by under a pixel (`283c15b2`) |

Left open: B253 (Windows → Equalizer inert on an embedded EQ; Moonkore, Love is War Miku ×2),
B259 (split `WinampModernScriptRuntimeObject.swift`), B261, B262 (CPro_iPhone3gv2 notifier strip),
B263 (host-chrome About has no close).

### Done: intake #3, promoted to gold (2026-10-26)

The 25 skins admitted at `fc3043cf` were worked by `skills/skin-intake` on `feat/wal-intake-3`, all
passed by the user in the app, and promoted to gold on 2026-10-26 (manifest tier, files moved to
`WinampModernCorpus/gold/`), with rows on `skin-compatibility.md` (22 B, 3 C). The per-skin record is
`intakes/intake-3.tsv`. Each fix is general, named after the skin that showed it.

| Skin | What was wrong | Fix (where) |
|---|---|---|
| (batch) | `Layout`/`Group.getMousePosX/Y` answered only on `System`; Clock's calendar blocked 56 gestures on it | Both answer (`6ebd89e5`) |
| Clock V2.76 | Day of year, fallback EQ width; lower wedges filled in; comment box see-through | `getDateDoy`, fallback EQ width (`190bd606`); a layout marked whole is composed from its marks (B268); a plain edit is an opaque field (`1666778e`) |
| Circlo_T_roniC | Browser buttons ran into each other and hid Stop; song title did not scroll | A strip's flat band is body fill; title floor; `:componenttitle` (`8d6b6168`); a forcefixed text still scrolls on a ticker (`e4652ba7`) |
| Nebular, BLAKK | Configure check boxes drew without their text | An unsized `embed_xui` around a `relatw` child spans its parent (`762e8b85`) |
| Winampple | Four holders cut 85% of each window; playlist dropped as a stub; logo smeared; art stretched; centre lost after a skin switch | A cut alone never takes most of the window (`3a5a8d27`); a tiny default size is a starting size (B269); `center_image` draws at its own size (`e8b92046`); art keeps its aspect (`e8de2eca`); a switch's carried-over close is not remembered (`d72cb73b`) |
| Freeform Simpsons | Check boxes blank; options buttons dead | Stock check-box art (`31aa800c`); `onActivate` reaches the `embed_xui` wrapper (`627831ff`) |
| Celica Amp, Official Trapt, 28 Days Later, Ebonitefix | A finished glass lift covered eight controls; a clear layer, the volume knob and a cover took the wrong clicks | A self-playing animation is hit where it is (`6485f309`); a clear hooked layer is its rect (`a90a8baf`, `d6c56792`); a clear mousetrap is claimed only by its button (`2f842e13`) |
| LCDx | Plus player and Thinger cut short | An object with only `default_w/h` is that size; a clear frame strip is no border (`7e7a16be`) |
| WoopieAMP3, WooHoo-FER | Thinger drawer bound nothing; playlist logo off centre | A bracket is not a script group (`4560a2a2`) |
| Aria of the Soul | Skin Info empty | A list shows its markup items until a script writes rows (`4e9c3355`) |
| cPro Creed Full Circle | File info drawn over the song title | `ClassicPro.applyStyle` (`370b2264`) |

Left open: nothing filed by this intake.

### Done: intake #4, promoted to gold (2026-10-27)

The 25 skins admitted at `18622d92` were worked by `skills/skin-intake` on `feat/wal-intake-4`, all
accepted by the user in the app, and promoted to gold on 2026-10-27 (manifest tier, files moved to
`WinampModernCorpus/gold/`), with rows on `skin-compatibility.md` (17 B, 8 C, from a census at
promotion). The per-skin record is `intakes/intake-4.tsv`. Each fix is general, named after the skin
that showed it; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Official_Zwan_Skin | No player window (a container re-declared inside itself lost its layouts); intro strips sat on their last frame | The loader keeps the inner layouts (B270); a once-only markup self-play stamps its start when first shown (B280) |
| Ryoko_Asakura | White player; volume readout frozen; playlist rows under the art; notifier without text | B271; the synchronous at-target move no longer loses `onTargetReached` (B281, B293); a layer over a playlist holder no longer hides its rows (B292), with `fitparent` keeping an axis restated with `relat*` (B295) |
| iCandy-2, StarTrek_LCARS_AMP_PADD_II, NEO | Empty band below the body (B273); frames painted over content (B276, iCandy-2, The_Music); NEO's Repeat/Shuffle dead (B279), no playlist scrollbar (B284), `44khz` song info (B283) | Layout extent from the drawn art; the content slot is not painted; bound n-state buttons flip their flag; the playlist draws a skinned scrollbar; the rate field is `44.1 kHz` shaped |
| iCandy-2 | Closed remote drawer showed its LCD beside the body | Clipped to the layout (B297) |
| StarTrek_LCARS_AMP_PADD_II | One `Rew5s` click skipped five tracks | A lookup narrows to the script group's own layout (B298) |
| GlassAMPfinal, cPro__Mecha, Quadelic, Silverskin_3 | See-through panes (B274); clipped centred text (B275); Mecha: dark smudge on the narrowed player (B286), About over its art (B287); Quadelic: plain-border buttons (B288), `vol +/-` dead (B299); Silverskin_3: `updating...` LCD (B302) | One fill rule for the panes; centred overwide text keeps its start; a non-`desktopalpha` region follows its contributing objects; the engine About hides credits at rest; nine-slice Wasabi buttons; `VOLUME_UP/DOWN` actions; the LCD scripts' events delivered |
| -MfS3- | Two checked toggles never hit (B272); black-on-white text invisible (B289); ghost second string (B301) | Named colour `black` parses (B289); B272 fixed under its row; B301 closed, not a defect (the skin's own cross-fades) |
| MultiButtons, WINyaMP3 | EQ without sliders (B277); thinger icons under the arrows (B278); `PE_Info` read items/total (B291) | Draw order and `PE_Info` selected/total |
| The_Music | White box in frames (B276); `44KHZ` song info (B283); timer look (B285) | B276 and B283 fixed; B285 closed as the v0.8 reference's own look, no code change |
| G2, OrbFace, LG_Free, Ar-Za-Jo, Manchester_United, MIPOD, The_Duk_Side, Silverskin_3 | Drawer dead and config unreachable (B303, B308); lights glow faint (B315); close button hidden (B304); seek (B312); hosted bar (B305); EQ toggle reversed (B307); mini analyzer and timer (B310); EQ (B311); top buttons dead (B313); title shows `Playlist Editor` (B314) | B304, B305, B310, B314 fixed; B315 fixed in part (the glow lit), the rest measured faithful to the skin; B303, B307, B308, B313 closed, not defects; B311, B312 closed, not reproduced |

Left open: B306 (-MfS3-'s oscilloscope shows no trace), B309 (GlassAMPfinal's notifier cover and text
11 px up-left of the panel), B282 (Silverskin_3's frame titles wider than their windows), B290
(MultiButtons' fontsize-less title draws small), B300 (cPro__Mecha's long tab labels cut).

### Done: intake #5, promoted to gold (2026-10-31)

The 27 skins admitted at `adfef300` were worked by `skills/skin-intake` on `feat/wal-intake-5`, all
accepted by the user in the app, and promoted to gold on 2026-10-31 (manifest tier, files moved to
`WinampModernCorpus/gold/`), with rows on `skin-compatibility.md` (23 B, 4 C, from a census at
promotion). The per-skin record is `intakes/intake-5.tsv`. Each fix is general, named after the skin
that showed it; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Bubble_Tea_-_Updated | Playlist body empty (B322) and no command bar (B324); spectrum drawn outside the cup (B323) | A standard frame's content is built when no declared script calls `newGroup`; a container hosting only the playlist gets its command bar; a vis outside the region is cleared |
| Braun_CC_50 | About window a blank pane (B321) | A path climbing out of `@DEFAULTSKINPATH@` retries against the skin's own root |
| _Mercury | Playlist a black pane under a 116 px window (B325) | The degenerate-extent threshold for a component holder is 24, not 32 |
| Xenon | Round EQ a black rectangle (B331); trays unreachable (B332); time never drawn (B335) | `Enable desktop alpha` answers 1; `onmousemove` reaches the object under the pointer and a size-less group is not a coordinate space; a font whose OS/2 descent has its sign bit set falls back to `hhea` |
| XP_Blue_ver2 | Faint e-mail over the playlist after About (B333) | A hosted component draws at the static alpha down its tree, not the group's focus fade |
| HALOAMP | Two strings drawn on the desktop below the window (B334) | Text touching no artwork on an `alphabackground` layout is dropped, for drawing and hit testing |
| iPlay | Title scrolled two ways at once (B320, GitHub #643) | Bitmap-text overflow is tested by advances alone (`BitmapRun.advanceLength`) |
| QL2 | Title bars read `:COMPONENTNAME` (B336); thinger icons missing (B337) | A script-set text resolves its placeholder; margins that eat a bucket still show one icon |
| Midnight_Club_2 | Shade layout an empty box (B338) | A composed window region draws the layout's own painted backing |
| Stargate | Dial drew outside its circle (B345) | A wrapping rotation about the centre draws through the unwrapped affine path |
| Kepler_1.1 | Could not be dragged (B342) | An inert button (the title logo) is a drag surface |
| American_Rag | Stuck in the shade layout (B348) | A `switch` naming its own container returns to its first layout |
| Draculas_Helmet | Opacity options did nothing (B349) | An `embed_xui` naming no id embeds the group's only slider |
| GoldenBeauty | EQ bars never drew the bands (B339); library button reads EQ | A group show/hide reaches its descendants and an EQ drag dispatches `onSetPosition`; the button art is the author's |

Closed as not defects or the skin's own design (class H): B318, B319, B326, B328, B329, B330, B340,
B341, B343, B344, B346, B347. The other 13 skins were accepted as they were.

Left open: B317 (the interaction sweep reads a host volume change as silent; class H, no skin row
waits on it), B327 (GoldenBeauty's floating text below the main window, not reproduced).

**Next:** the open intake, by `skills/skin-intake`. Where it stands is
`scripts/wal_intake_status.sh` over its ledger (`docs/winamp-modern/intakes/`), never this file.
B212 needs a second display; B216's `.wmz` census waits on a go-ahead.

### Done: intake #6, promoted to gold (2026-11-06)

The 25 skins admitted for batch 6 were worked by `skills/skin-intake` on `feat/wal-intake-6`, all
accepted by the user in the app, and promoted to gold on 2026-11-06 (manifest tier, files moved to
`WinampModernCorpus/gold/`), with rows on `skin-compatibility.md` (22 B, 3 C, graded from the ledger
notes and backlog rows). The per-skin record is `intakes/intake-6.tsv`. Each fix is general, named
after the skin that showed it; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Psonidelic | EQ shade opened as a 275x116 opaque black box (B362) | A layout naming a missing background and no box is sized from its content's own extent |
| The_Official_Lex_Luthor_Winamp5_Skin | Frame titles drawn plain, without the skin's shadow outline (B363) | A `<text>` declaring `shadowx`/`shadowy` is drawn first in `shadowcolor` at that offset |
| Metaskins_net_-_GrayZ | Shade button left the main window on screen (B364) | A script's `show()`/`hide()` on the player's own container shows or hides the main window |
| Official_Honda_Element_Skin | Volume arc set maximum wherever clicked (B365) | A press's x/y and `getLeft`/`getTop` are measured from the nearest sized ancestor |
| WinPlain_ALLRES_V1_4b | Media Library an empty grey window (B369); stuck in its mini layout (B376) | The stock `library.content.group` is supplied when a frame names it and the skin leaves it undefined; `SWITCH default` with no such layout goes to the container's first |
| Vex, Rammstein_Reise_Reise | 5-second rewind/forward did nothing (B374); Vex's prefs button did nothing | `REWIND_5S`/`FFWD_5S` seek 5 s inside the track; the Preferences GUID opens the main menu |
| Enya_Winamp_3_Skin | EQ faders hard to grab (B378) | A slider's drawn thumb is clickable, even past the slider's box |

Closed as the skin's or not defects (class H/D): B361 (Herbie's volume knob handler), B368, B370, B371,
B377, B379, B380. The other 14 skins were accepted as they were.

Left open: B366 (Playlist and Media Library in NullPlayer's plain chrome, not the skin's frame: The
Sims, Java Duke), B367 (uDesignIT's 21-container composite placed by `default_x`/`default_y`, which
the tiler ignores), B372 (uDesignIT's `relatx=40` puts the list outside its window), B373 (The Sims:
the fallback playlist guard erases the skin's marks), B375 (warp: timer ~30 ms holds, VU volatility),
B381 (GrayZ: the skin's `onVolumeChanged` stores 0 during its own mute; closed 2026-12-31, #1412), B382 (Official_Fantana_Skin:
declared boxes overlap; B290 fontsize).

This batch changed the process: scans run by `window-census.sh --shots` and `wal_live_smoke.sh` with
no worker, one fix pass fixes every open row of the batch, and `wal_fix_check.sh` picks the sweeps a
fix needs (`skills/skin-intake/SKILL.md`; § *The live round* became § *The scan* on 2026-11-07).

### Done: intake #7, promoted to gold (2026-11-08)

The 25 skins picked for batch 7 by `wal_intake_pick.sh` were scanned live (`wal_live_smoke.sh` with its
Library pass, `window-census.sh --shots`) on `feat/wal-intake-7`, accepted by the user, and promoted to
gold on 2026-11-08, with rows on `skin-compatibility.md` (21 B, 4 C, graded from the ledger notes and
backlog rows). The per-skin record is `intakes/intake-7.tsv`; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Tuneup_v1 | Playlist button and Windows menu did not reveal its inline playlist (B385) | A reveal that finds no visible holder dispatches the skin's `onLookForComponent` |
| Battlefield_Vietnam | The click sweep missed its drawer handle (B384) | The sweep scans a target's box for a hittable point |
| Winamp-2006 | A navigate URL of a Windows path offered as a web link; bottom band clipped to its tile (B391) | A Windows path is never promoted to a web address; a painted-tile group with a width and no height is as tall as its content |
| Hitchhikers_Guide | The robot played its frame range once and stopped | An animation played over a frame range replays unless `autoreplay="0"` |
| CC_Red_Aler_2 | EQ sliders snapped back on every drag (B386) | A slider the skin's own script handles counts 0..255 |
| Kyoko_Fukada | The eye visualizer ignored clicks (B387) | A click on a bare `<vis>` steps its mode |
| Project_DU_Television | The face took no clicks (B388) | A markup intro animation gets `onFrame`, so its script hides it |
| Würlitzer | Vis window over the player, left behind on shade, closed by its own toggle; cover ticker over the buttons (B390) | User layout switches raise `onSwitchToLayout`; `getObject` returns the nearest match; a hide of an inactive layout is dropped and a show switches to it; a glued host-surface window the leader's art is transparent over stacks under it, and a click on it never raises it |

Closed as not defects: Project_DU's time position (the skin's markup), Winamp-2006's MSPP page text
(clips only at the default window size). Left open: B366 (AniTransformers, Star_Wars_Player,
Official_Powerade_Skin, NightWing_II: Media Library in NullPlayer's plain chrome), B389 (Software:
the volume bar needs the window shaped by its background art's alpha).

This batch made the intake lean (§8 *Decisions*, 2026-11-07): picked by rank, no headless crawl,
the smoke and census as the scan, and the user's go accepts the batch without testing every skin.

### Done: intake #8, promoted to gold (2026-11-09)

The 25 skins picked for batch 8 by `wal_intake_pick.sh` were scanned live (`wal_live_smoke.sh` with its
Library pass, `window-census.sh --shots`) on `feat/wal-intake-8`, accepted by the user, and promoted to
gold on 2026-11-09, with rows on `skin-compatibility.md` (18 B, 7 C, graded from the ledger notes and
backlog rows). The per-skin record is `intakes/intake-8.tsv`; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Tokyo_Drift | The transport buttons took no clicks (B393) | An alpha-0 animated layer is not hit unless a script presses it |
| AR-7 | The main window cut off its right edge (B395) | A layout whose origin-placed art a control overruns grows to that art |
| -Lithium- | The drawer button slid the UI off the right of the screen (B397) | A `resize` x write is a round trip only after a `getLeft` read, per axis; the fallback close corner yields to a scripted layer |
| EI_V2 | The clock overran the display and cut its hours and minutes | A filename `font=` the skin ships loads that file; a signed field reserves its own width; a clock the clip would cut shrinks to fit |
| Just_Buttons | The closed thinger left a pink one-pixel lip | A rightward x target animation rests one pixel short of its target |
| Lara_Flynn_Boyle_The_D3vil_Inside | Labels sat against the control above them | A bitmap-font text with no `fontsize` or `h` is at least 13 px tall |
| Olimpiadas | The notifier's first toast opened in the middle of the screen | A window a script has moved counts as placed, so its first show does not tile it |

Closed as not defects: sa's EQ sliders (B394, a smoke artefact), Just_Buttons not draggable (as in
Winamp; ⌘-drag moves it), remote's split hover buttons (the skin's `hover.png`), Cyclop's empty right
circle. Left open: B366 (The_Chronicles_of_Narnia, Thanog_, Lara_Flynn_Boyle_The_D3vil_Inside,
Freddy_vs_Jason, Fast__Furious_Winamp5_Skin, Pax_Amp: Media Library in NullPlayer's plain chrome),
B396 (the census hangs on Wii, and timed out on cPro_SC), B398 (Pixelated's notifier tiled at startup).

This batch changed the process: the user round's fixes are swept once, together, when the user says
the round is done (`skills/skin-intake/SKILL.md` § *Hand over*).

### Done: intake #9, promoted to gold (2026-11-10)

The 25 skins picked for batch 9 by `wal_intake_pick.sh` were scanned live (`wal_live_smoke.sh` with its
Library pass, `window-census.sh --shots`) on `feat/wal-intake-9`, accepted by the user, and promoted to
gold on 2026-11-10, with rows on `skin-compatibility.md` (24 B, 1 C, graded from the ledger notes and
backlog rows). The per-skin record is `intakes/intake-9.tsv`; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| _Scythe, Dr_Who, MERCURY, blackwhite, Lapis_Lazuli, Lou_Reed | The Media Library opened in NullPlayer's plain chrome (B366) | A frame with artwork and no content script is the synthesizer's last resort; the initializer fills its client |
| Minima | The display panel was not drawn (B400) | The stock `wasabi.window.embedded` group is seeded as a nine-slice grid of the skin's `wasabi.window.*` bitmaps |
| Lapis_Lazuli | A grey bar across the top of the triangle (B401) | In a document declaring a version below 1, a container's bitmaps resolve where it is declared |
| AmpTunes_III | The viz button changed the window's size (B406) | `linkwidth`/`linkheight` carry the size across every layout the link graph reaches |
| AmpTunes_III | Two tabs went black (B407) | A same-size layout switch mounts the new layout's hosted surfaces |
| AmpTunes_III | Video opened in its own window before its tab (B408) | An embedded reveal switches to the container's layout holding the component |
| Helloween | The nose appended a blank playlist entry (B409) | `System.playFile` titles a nameless stream URL by its address |
| LiquidStar, Lou_Reed, Enter_the_Matrix | A click in a see-through hole in the body went to the app behind (B410) | Enclosed holes are backed and claimed by `hitTest`, except in script-made overlays; the smoke reports them |

Closed as not defects: ipamp14's two-window Library (B399, the skin's frame over its content),
cPro2__HOLOlike's About background (B402, its rotate/zoom animation). Left open: B403 (Dawson's Creek,
LCD_hm1_m, Nokia_7210_Amp: a video or browser button with no surface of the skin's), B404 (Minima's
panel black, not navy), B411 (Lapis_Lazuli's title and backdrop band past the triangle), B396 (the
census hangs on cPro2__HOLOlike), M87 (Helloween's dead stream shows no error), B309 (ipamp14's
notifier placement), B405 (an animation speed setting, filed from HUD).

This batch measured that the WAL version is not a Winamp3 marker: 141 of 315 gold+silver skins
declare `0.8`, so a rule keyed on it must be checked against its whole match set (B401, B411).

### Done: intake #10, promoted to gold (2026-11-11)

50 skins were picked for batch 10 by `wal_intake_pick.sh 50` (cap raised from 25) and scanned live (`wal_live_smoke.sh` with its
Library pass, `window-census.sh --shots`) on `feat/wal-intake-10`. 49 were accepted by the user and promoted to gold on
2026-11-11, with rows on `skin-compatibility.md` (46 B, 3 C, graded from the ledger notes and backlog rows). The per-skin
record is `intakes/intake-10.tsv`; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| ChewingAmp | Did not load: an unclosed `<include>` swallowed the main container (B412) | A bare `<include>`/`<elementinclude>` is empty |
| Tewnz_2.0 | Windows > Library could not re-show the embedded library once the skin hid it (B413) | The holder reopens what the script closed |
| Blogz, Official_Angel, K-Tech_SFX, Simple_Amp_, Nokia_6600, X_Sphere, Act3scene2 | The EQ Studio opened squeezed, panels overlapping (B415) | A hosted window grows to its client floor |
| Washed | The ticker drew spaces as boxes (B416) | The space is the font sheet's first blank cell from column 28 |
| Slim | The title-bar cap stopped short of the right edge (B417) | A `static` frame flavour is taken only when it is the skin's only frame |
| Danielle_Fishel | The Photo Extension window drew nothing (B418) | A fully blank background yields to the layout's painted backing |
| Qwest_V2 | Color Themes opened empty (B420) | The stock color-themes group is appended |
| WGlass | The EQ Studio and Library wore the playlist time (B421) | A frame displaying `PE_*` is the playlist's |
| BigBerthaSanctuary | The seek thumb was not drawn (B423) | A slider thumb declared `w="0" h="0"` is the whole file |
| gtutorials.dap.ro | The time readout could not be clicked or dragged (B424) | A slider drawn at alpha 0 no longer claims presses through its thumb's overhang |

Closed as not defects: Wurlitzer_v2's playlist title wrap (B419, the host marquee), Halloween2003's pulse (B425, faint by
design, confirmed by the user). Held back in silver: Wurlitzer_v2 (B414 its Library in plain chrome, B422 its skin frame
drawn short on our windows), both open.

### Done: intake #11, promoted to gold (2026-11-11)

50 skins were picked for batch 11 by `wal_intake_pick.sh 50` and scanned live (`wal_live_smoke.sh` with its Library pass,
`window-census.sh --shots`) on `feat/wal-intake-11`. All 50 were accepted by the user, five of them with open rows, and
promoted to gold on 2026-11-11, with rows on `skin-compatibility.md` (49 B, 1 C, graded from the ledger notes and backlog
rows). The per-skin record is `intakes/intake-11.tsv`; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Official_Austin_Powers_3_Skin | The click smoke hung the app: the aim search pinned the main thread in `opaqueBounds` (B428) | `opaqueBounds` keeps one answer per `CGImage` in an `NSCache` |
| heart_ | A teal slab drew behind the heart: the drawer's frame background (B429) | A `sysregion` wrapper restores a leaf's artwork shape, not its box |
| mcgen v1.2 | The Playlist Editor showed no tracks: the list's box was negative (B430) | A holder that only exists on a grown canvas counts as degenerate on that axis (`negativeHolderExtent`); the fit's result reaches an already-built window |
| sucksdotcomwinamp, sx-2 | The Library opened with no close control (B432) | Their frames carry no `CLOSE` art: the window closes from the base rule's fallback corner, and the smoke presses it |
| T3-Amp | PL, EQ, TH, ML and the seek bar read unreachable (B433) | Not an app defect: Switch Mode swapped the display group; the smoke presses a control back when its click took later targets off screen |
| Akbank, New_York_Minute | The spectrum drew outside the player, off its left side (B435) | A painted group that directly holds a `<vis>` clips it to the background's alpha (`groupRegionMask`) |
| VISION_WINAMP_SKIN_ | The slide show and picture buttons showed nothing (B437) | Not an engine defect: the scripts run, but the pictures are `c:/vision/` files the archive does not ship |
| nine cPro skins (Candeo, Expensive_Hi_Fi, WinampVista, smplwhite, Windows_XP, cirQ, cMP10, cMP11, Blue_Green_Whale_Amp) | The smoke maximized the window and the skin persisted it, so the next launch opened at 1800x1130 (B440) | The sweep restores the skin's stored settings when it finishes, and presses back a click that resizes the window |
| EI | The clock was cut off at the top and bottom of its 18 px box (B441) | A `display="time"` clock taller than its box is not scissored to it vertically (`band`); tickers and labels keep the box |

The fixes (B429, B435, B441 among them) were swept over the corpus on 2026-11-11/12: render, interaction and motion against an
`origin/main` 4d139aba baseline, every diff classified clean except one: Draculas_Helmet's library lost a 1x399 px column at x=698, cause not
confirmed; the render after the B429 alpha fix had 29 image diffs, all intended or justified, and two interaction flips
were noise in fresh re-runs.

Open, promoted with the skin: B431 (VISION_WINAMP_SKIN_'s Playlist Editor rows too big), B434 (heart_'s `button#pl` takes no
press), B436 (Austin Powers' drawer opens on black, its video is not played), B438 (iTunes_Mini_PowerMetal2's buttons
reported off the art, not reproduced), B439 (Skimple's spectrum sits left of its well); also B396 (the census hangs on
the nine cPro skins) and B403 (Auriga_V5 and Buffy_the_vampire_slayer__the_codex declare no video surface).

### Done: intake #12, promoted to gold (2026-11-16)

100 skins were picked for batch 12 by `wal_intake_pick.sh 100` (the cap raised to 100 for this round) and scanned live
(`wal_live_smoke.sh` with its Library pass, `window-census.sh --shots`) on `feat/wal-intake-12`. Three fix passes ran, the
second and third after the user's own looks at the hand-over items. All 100 were accepted by the user, one with an open row, and
promoted to gold on 2026-11-16, with rows on `skin-compatibility.md` (100 B, graded from the ledger notes, backlog rows and
a `wal_skin_census.sh` run over the batch). The per-skin record is `intakes/intake-12.tsv`; the row ids are in
`backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Classix_Player_1_1 | The Library opened in NullPlayer's plain chrome although the skin ships a frame (B442) | A single-window skin's inventory synthesizes the Library (`synthesizableKinds` answers `[.library]`) |
| Client_V2, nematicfinal | The Playlist Editor showed one row: the other five drew black on black (B443) | `listPlate` falls to white when the list text is under 2:1 on its last-resort plate; also whitens Apill, Casio-G-Shocked-V2, Software and Star_Wars_Player |
| LayerONE | A transparent window opened over the player at launch (B447) | A `default_visible` container whose layout is still `alpha="0"` once its scripts have started is not opened (`WinampModernContainerTopology.isInvisible`) |
| Biohazard_V2, January_29, nematicfinal | Volume slider drags did nothing (B448) | Not an engine defect: the smoke dragged a vertical slider along its width; the sweep follows the slider's orientation |
| Palillo | EQ bands 1-3 and the Thinger icons misfired (B449) | An object faded to alpha 0 takes no press |
| capsuleII | The EQ button's press went to an undrawn Thinger bucket, so the panel never opened (B450) | A component bucket yields to a control drawn after it |
| JetBlue_Card_Winamp5_Skin | The opening card slide had already run before the window showed (B452) | A once-only self-playing layer restarts when the window first shows (`WasabiAnimation.restartAtFirstVisible`) |
| LayerONE | The player was cut off on its right and bottom (B453) | A layout that declares no size shape-fits to its sysregion art (not a dynamic container) |
| Official_LOTR_The_Two_Towers_Skin, Mizuho_Winamp_Skin | A bitmap clock or readout taller than its box lost its bottom or top (B455, B459) | A bitmap ticker taller than a non-empty box keeps its whole cell |
| The_Ninja_Star | Its animation stuttered at a low frame rate (B456) | The click-through-hole fill is pointer loops and refills at most 4 Hz, with a trailing frame to settle it |
| 666HIM666 | The volume readout drew over the song title (B457) | A text its padding has closed keeps its box |

The scan gained a headless clipping check after LayerONE's cut-off (`OVERFLOW`, `TEXT-CLIP` in the render dump; `harness.md`).
Explained, no code change: Nikki_Nova_V3's tail follows the VU meters and its eye blinks once (B454); the motion sweep's other
still layers are transparent or played by no script (B458).

Closed as not defects: Simple_Skin_V5's and FedererAmp's title clipping (B444, accepted as drawn by the user); CCZ-45's
blank Playlist Editor (B445, read on a locked screen) and Scattershot's unopened windows (B451), neither reproducing on
an unlocked screen.

Open, promoted with the skin: B446 (YST's paired frame window over each content window, not yet seen on screen).

### Done: intake #13, promoted to gold (2026-11-17)

150 skins were picked for batch 13 by `wal_intake_pick.sh 150` (the cap raised to 150 for this round) and scanned live
(`wal_live_smoke.sh` with its Library pass, `window-census.sh --shots`, about 85 s a skin) on `feat/wal-intake-13`. One
fix pass ran. All 150 were accepted by the user, two with an open row, and promoted to gold on 2026-11-17, with rows on
`skin-compatibility.md` (146 B, 4 C for a Media Library in NullPlayer's plain chrome, graded from the ledger notes, backlog
rows and a `wal_skin_census.sh` run over the batch). The per-skin record is `intakes/intake-13.tsv`; the row ids are in
`backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| M3 | A see-through band down the Library's right side (B461) | The synthesized frame's content group carries `nullplayer.client`, so `buildWindowRegion` keeps it |
| KTENSION | Library rows and tabs teal on teal: the skin's `ml.frame.layout` background painted over the library plate (B462) | A Library in a window of its own redraws its plate over the scene (B292's playlist recipe); about 20 skins' Library windows now cover later skin layers, accepted by the user |
| (M)XP Green Flavour, every `.wal` skin | The Visualizations window's MilkDrop view kept the Modern skin's rounded corners inside the square frame | `ModernProjectMView` answers corner radius 0 while hosted, and applies it when hosted |

Closed as not a defect: Angel_Beats!'s blank Playlist and see-through Library (B460), not reproducing in two fresh census
runs or the dump. Left as the skin draws it: CocaCola_Musica's title does not scroll (its markup spells `tikcer`).

Open, promoted with the skin: B446 (Azenis_2 and WM_Player join YST: a paired frame window over each content window, not
yet seen on screen).

### Done: intake #14, promoted to gold (2026-11-17)

200 skins were picked for batch 14 by `wal_intake_pick.sh 200` (the cap raised to 200 for this round) and scanned live
(`wal_live_smoke.sh` with its Library pass, about 50 s a skin; `window-census.sh --shots`, about 75 s a skin; a headless
`wal_dump.sh` for overflow and text clips) on `feat/wal-intake-14`. One fix pass ran. All 200 were accepted by the user,
four with an open row, and promoted to gold on 2026-11-17, with rows on `skin-compatibility.md` (197 B, 3 C, graded from
the ledger notes, backlog rows and a `wal_skin_census.sh` run over the batch). The per-skin record is
`intakes/intake-14.tsv`; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| SOS_Brigade_Winamp5_skin | Library, Playlist, Visualizations and Play History opened 2600 px wide (B468) | A bare layer that is a direct child of a standard frame (its 2600 px `line.jpg`) no longer counts toward the content fit |
| Tattoo_Amp, LayerONE, LayerONE-2 | The 450 pt tattoo title drew nothing; title bars and notifier text drew in the fallback sans (B470) | `font=` looks ids up in a font index of their own, so a `<color>` with the same id no longer shadows a `<truetypefont>`; the `fontsize` cap is 512 |
| Epsilux | The Library frame's `exit` button lies under a cover layer `panel.maki` ghosts only on hover; the smoke found no close (B467) | The smoke hovers a covered CLOSE before clicking it |
| Sony_Media_Tower, Watchmen_-_Modern | A clicked control's script quit the app, ending the smoke (B469) | Debug builds refuse a script's `shutdown()` while the sweep runs (`quit-refused`) |
| Steamed up 1.0 (user round) | The track marquee jittered (B472) | A target move shorter than one frame lands at once |
| Steamed up 1.0, uDesignIT, Dr Who ×3, Samurai_Champloo (user round) | A pink placeholder showed under the preamp dial; uDesignIT's playlist sat outside its window (B473, B372) | Only `relat*` `1` and `2` are relative; any other number is absolute |
| Steamed up 1.0 (user round) | No clock, bitrate or sample rate (B474) | A font no longer takes the id of a same-name bitmap; `getObject` searches below its receiver; `findObject` may answer its root; `play()` keeps a playing layer's clock |

User round, working as the markup asks: Project_DU's closed-looking panel is its EQ door (EQUALIZER opens it); iAmp's faded title edge and vis/clock overlap both show in its own `screenshot.png`; iPhone's spectrum box covers the middle of its seek bar (noted on its compatibility row).

Closed as not a defect: LayerONE-2's empty Color Themes window (B466, its layout is `alpha="0"` and nothing raises it,
like B447) and Andromeda_Winamp5_Skin's unframed windows (B463, not reproducing in two census runs). The 2026-11-17 scan
also lost the ClassicPro engine store (moved into `WinampModernSkins/old/`), which reads as every cPro skin failing to
load; `classicpro.md` now says never to move it.

Open, promoted with the skin: B464 (Trance_Critic_v2_0's opaque frame plate leaves an 11 px content band) and B465
(Center_Fresh, EGG, Anime_Shogo: some hosted windows intermittently open without the skin's frame).

### Done: intake #15, promoted to gold (2026-11-23)

The last 129 bronze skins in `intake-6.ranking.tsv` were picked for batch 15 by `wal_intake_pick.sh 200` and scanned
live (`wal_live_smoke.sh` with its Library pass, `window-census.sh --shots`, a headless `wal_dump.sh`) on
`feat/wal-intake-15`; the ranking is now exhausted. One fix pass ran. All 129 were accepted by the user, one with an open
row, and promoted to gold on 2026-11-23, with rows on `skin-compatibility.md` (127 B, 2 C, graded from the ledger notes,
backlog rows and a `wal_skin_census.sh` run over the batch). The per-skin record is `intakes/intake-15.tsv`; the row ids
are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| Manutd, Gintama__Gintoki_&_Katsura | Playlist rows white on white, and navy on blue (B476) | An unselected Playlist row under 2:1 on its plate falls back through the skin's current and selection text to black or white; other lists keep their author colours |
| GonchiSkin | The Images button opened nothing (B477) | A `TOGGLE` whose own script already showed or hid the named window no longer toggles it back |
| Red_Pearl, Laboratory_Clinical_Art (and six more of the template) | The Playlist button opened a web page to the author's site | A window that holds only a `<browser>` no longer claims the `component="guid:pl"` it copied; the playlist is synthesized in the skin's frame |
| SUPER_BLACK | Only the VU Meter beat style drew; the other five were blank | An animated layer wider or taller than its strip is cut one frame across on that axis, in the renderer and in `getLength()`; Live_Times_Square, YoYoBoy, Lobe, Kyoko_Fukada and Bingo gain art that drew nothing |

User round, working as the skin is built: Vista_Player's title sits at the bottom of its grey band, where the skin's own
text box puts it; cPro_GUNS_N'_ROSES shows its promo picture until the player is wider than 557 px, the engine's
`beat.m` rule, and its beat meters work dragged wider.

Open, promoted with the skin: B475 (Official_Coldplay_skin's Thinger icons sit low under the status bar; the fix that
works for it moves hundreds of gold frames, so it waits on a rule).

### Done: intake #16, promoted to gold (2026-11-24)

With bronze empty, `wal_intake_pick.sh` adopted the 34 skins left in silver: the 33 of the B167 seed set that no intake
had taken, and Wurlitzer_v2, held back from #10. They were scanned live on `feat/wal-intake-16` (`wal_live_smoke.sh`
with its Library pass over all 34, a headless `wal_dump.sh` with no `OVERFLOW` or `TEXT-CLIP`); `window-census.sh
--shots` captured 12 and was stopped there, and no sheet was reviewed, because the user knows these skins. One fix pass
ran. The user accepted the batch without a hand-over round, and all 34 were promoted to gold on 2026-11-24; the 33 keep
their `skin-compatibility.md` grades and Wurlitzer_v2 joins as C. `wal_fix_check.sh` was not run, at the user's call:
the B481 change reaches the four skins that declare a container `visible="0"`, unmeasured by a sweep. The per-skin
record is `intakes/intake-16.tsv`; the row ids are in `backlog-archive.md`.

| Skin | What was wrong | Fix |
|---|---|---|
| EPS_High-End_System_v1_test | Open Directory and the playlist File button did nothing (B480) | `EJECT_DIR` opens the app's Open Folder panel; a button's `MENU:WA5:<id>` opens the menu a `<Menu>` entry with that id opens |
| Wiimote (and M3, Opulent_Records_Player, hm_Touch_m_1) | The home button opened nothing (B481) | A container declared `visible="0"` starts closed but is still a window, so the skin's own `TOGGLE` opens it |

Deferred to B403 (a video toggle with only audio playing opens nothing): The_Nokia_5220_XpressMusic, TomK, jvc.tape.v0.5,
Wurlitzer_v2. Open, promoted with the skin: B422 (Wurlitzer_v2's skin frame draws short on NullPlayer's own windows).

### Intakes (2026-10-22)

The lifecycle, branch rules and progress ledger are `skills/skin-intake`. One intake of 25 took
about a week of in-app work and ~950 candidates remain, so at that pace the whole set is ~38 weeks.

**Not every candidate gets a week's share.** By the B169 curve only 123 candidates cleared gain ≥ 3
and 594 added nothing. Every fix is general (see the tables above), so a skin that adds no feature
is covered by the fixes its look-alikes earned. Intakes run while a batch still clears the gain
floor (re-measured after the re-weighting); once it doesn't, the rest is certified by the census
and the pre-merge render sweep, with a hand pass only where `wal_reach.sh` shows a feature that no
gold skin has. That certification is a known limit: intake #1's census and sweep missed most of its
in-app defects (`skills/skin-triage/misses.md`).

Below is reference: the pipeline as designed (§3), what was built (§7), and the corpus-scale
decisions (§8).

---

## 3. The pipeline

Five stages. Every stage is headless, unattended, and emits **JSON** — the human-readable text dumps
stay for drill-down, but triage at corpus scale has to be queryable. Target: point it at a folder of
N skins, walk away, come back to a ranked table.

### S0 — Ingest and tier the corpus

Skins are **never committed** (see the provenance rules); the corpus lives in a local folder plus a
committed *manifest* of names + SHA-256 + source URL + observed licence, so runs are reproducible and
comparable between machines without redistributing anything.

Three tiers, and they earn different amounts of attention:

- **Gold (~10–15)** — the ones we have fixed and understand. Pinned in the regression sweep by render
  hash. Today: the nine in `skills/winamp-modern-skin-guide/skins.md`. Each Gold skin also gets a **reference
  capture** recorded once — the author's own `screenshot.png` if the archive ships a usable one, plus
  any demo video or skin-site gallery page. The archive can tell you what a skin *contains*; only an
  external reference tells you what it is *supposed to look like*, and that is the only ground truth
  Class B has. Defix's multiple animated VU displays were discovered from a YouTube video, not from
  anything in the repo.
- **Silver (~50–100)** — deliberately chosen for *diversity*, not popularity: one per era, per skin
  family (Bento/cPro, mmd3-style, standard-frame, single-window SUI), per feature cluster (heavy
  animation, script-built UI, own-EQ, own-library). This is the measurement corpus that drives ranking.
- **Bronze (all the rest)** — smoke-loaded only, for the load/crash/limit statistic. A skin here never
  gets individual attention; it exists so "does an arbitrary skin load?" is an answered question.

### S1 — Load census

Every skin, headless, through `WinampModernSkinLoader`. Emit per skin: level (`full`/`degraded`/
`unsupported`), findings by category with counts, container/layout topology, node counts, resolved vs
unresolved bitmaps, hard failures with their `WalSourceLocation`, wall time, peak memory.

This is nearly free — `WinampModernCompatibilityReport` is already `Codable`, and the loader is already
the single headless entry point. **Build this first.** It converts "some skins fail" into a
distribution, and it is also a standing fuzz corpus: any trap, hang, or limit breach on real-world
input is a security bug, not a compatibility one, and jumps the queue.

### S2 — Static demand extraction (the missing instrument)

The key insight: **a skin declares what it needs, and you can read that without running it.**

- **MAKI:** every program carries a method table (`MakiProgram.methods` → class GUID + lowercased
  name). Parse-only, no execution, no events to drive. `staticDemand − implemented(signature(for:))`
  is a complete per-skin list of methods the skin *can* call, including every path nobody ever clicked.
  This alone dissolves the "the blocking list is a queue, not a set" problem at corpus scale: the queue
  only exists when you discover demand by execution.
- **Wasabi XML:** census the expanded document (see [Appendix A](#appendix-a--how-do-we-even-know-what-functionality-a-skin-contains) for the full inventory) — every tag name, every attribute name per tag, every
  `action=` value, every `display=` binding. Diff against a curated **supported-surface manifest**
  (tag → attributes we actually honour). Authoring that manifest is the one genuinely new piece of
  work here, and it is worth it: it is also the thing that makes "unimplemented" reviewable instead of
  folkloric.

Static demand is an *upper bound* (a skin may never take that branch) and the runtime tally is a
*lower bound*. Rank on static, confirm impact with runtime — the gap between them is itself the signal
for "which of our stubs are lying".

### S3 — Motion and interaction census (animations + custom controls)

This is the stage aimed squarely at the user-visible complaint. Two sweeps, both fully automatic:

**Motion sweep** — and it has **two independent time axes**, which is the thing to get right or the
sweep manufactures false suspects:

- **The render clock** (`RENDER_CLOCK`). `WasabiAnimation` makes an animated layer's play head a pure
  function of elapsed time since `play()`, so a pinned clock ladder does capture pure sprite animation
  deterministically.
- **Wall time and the run loop** (`RENDER_SETTLE`). Anything driven by a script `Timer` — Love is War
  Miku's whole opening animation (a 300 ms timer moving the display panel and character), Defix's
  `if (anim.isRunning()) return;` gated tab transition — advances only when the run loop is actually
  pumped. A ladder that moves the render clock and never pumps reports both of those as **dead**.

So each rung is a *pair*: settle for the wall-clock interval, then render at the matching pinned clock
(t = 0, 0.25, 1, 4 s). Hash each frame and record a per-object frame/attribute delta. Note the known
caveat from Phase 26 — pumping can also let a timer *undo* a transition — so a rung that goes back to a
previous hash is "timer-reverted", not "static". Then cross-reference declarations:

> A skin declaring `animatedlayer` / `autoplay` / a script `Timer` whose pixels are **byte-identical
> across the ladder** is a suspect. Zero motion where motion was declared is the machine-detectable
> signature of a dead animation.

That converts "lots of animations don't work" from an impression into a per-skin, per-object list —
and it distinguishes the three real causes (never played, played but not repainted, played but drawn
at frame 0) which currently look identical on screen.

**Interaction sweep** — for every object a script hooks a mouse event on, drive input and record: did
the hit test reach it, did a handler run, did it fail on a missing method, did any attribute change
anywhere in the graph, did any pixel change. Emit the **dead-control list** per skin.

"Click the rect centre" is not sufficient input, and assuming it is would mark whole categories of
working control dead. The sweep needs **gesture classes**, chosen from what the object declares:

| Control shape | Gesture |
|---|---|
| Button / togglebutton / `rectrgn` trigger | click, and **double-click** where a handler exists |
| Slider / seek / volume strip | **press → drag → release** along the control's axis. T800's volume is a layer whose own script owns the drag and tracks the mouse across a strip most of which its region has clipped away |
| Rotary knob (`Map`) | drag an **arc**, and expect the script to read `getMousePosX`/`Map.getValue` — a centre click carries no angle and legitimately does nothing |
| Anything with a script `onRightButtonUp` | right-click, and capture the menu it builds |

**Menu sweep** — menus deserve their own pass, because there are two unrelated families and they fail
differently:

- **Script-built** (`new PopupMenu` + `addCommand`/`addSubMenu`/`popAtMouse`/`popAtXY`). Implemented,
  and a right-click gesture surfaces one that fails to open at all.
- **Host menus** (`action="MENU" param=…`). The skin is asking *Winamp* for a menu we may simply not
  have. The playlist ADD/REM/SEL/MISC buttons are the known case: they draw, they hover, they respond,
  and nothing opens. Detected statically from the `MENU` param census above — no run required.

The gap the click sweep alone leaves is **what is inside a menu and whether choosing it does
anything.** A menu can open, look correct, and have every item dead — Love is War Miku's visualization
menu writes `oscstyle`/`fliph`, so its items "appear to do nothing" even though the menu itself is
perfect. That is invisible to any sweep that only checks whether a menu appeared.

`WinampModernScriptRuntime.popupPresenter` is an injectable closure returning the chosen command id,
which makes the fix cheap: the harness installs its own presenter that (a) captures the entire built
tree — titles, ids, checked/disabled state, submenus — instead of showing an `NSMenu`, and (b) answers
command *k* on successive runs, so **every item gets selected** and its effect measured with the same
instruments as a click (handler chain, attribute deltas, pixel deltas, missing-method failures).

The output is a per-skin **menu inventory**: menu → items → per-item outcome (works / silent no-op /
blocked on an unimplemented method / host menu we do not provide). That is the artifact that answers
"Defix has several menus and one of them works" with a list instead of an impression.

Two sampling rules that go with it: pick the point from the object's **artwork alpha or declared
region**, not the rect centre (a centre pixel can be transparent, or outside the region entirely), and
supply a real mouse position at the point so `isMouseOverRect` and the `Map` lookups answer truthfully.
Pump the run loop between gestures, or a timer-gated control measures as one that only works once.

Both sweeps deliberately provoke the runtime demand that S1 cannot see. Expect the post-sweep
compatibility report to be much larger than the load-time one — that is the point.

### S3.5 — State-space enumeration (the part that finds what nobody knew was there)

Both sweeps above explore **one** state: the skin as it comes up. That is not the skin. Defix ships
**nine display styles** — the cassette is only the default, and several of the others are animated
analog VU meters — plus 31 background materials, all selected from its own configurator, all behind a
`TOGGLE` that was itself unreachable until Phase 26. A motion sweep of the default state renders the
cassette, reports it animating, and says nothing at all about the eight other displays. The engine's
own record of this is one line in `skins/defix-hi-end-200.md` ("the analog VU meter styles configure a per-pixel warp we
accept and ignore"); nothing has ever rendered one.

So enumerate the states, and get them from the skin itself:

- **Layouts** — every `<layout>` of every container, not just the default one (shade, mini, alternate
  arrangements).
- **`cfgattrib` value spaces** — every config attribute the skin registers, driven through its range.
  Booleans are two states; enumerations are discoverable from the configurator's own controls, since
  each declares the attribute it writes and the value it writes.
- **Tabs, drawers and script-switched groups** — anything the interaction sweep found that changes
  visibility. Explore breadth-first from the default state and record the transition that got there.
- **Script-invented preference spaces** — the hard case. Defix builds background ids by prefixing
  `getPrivateString(getSkinName(), "BG", "")`, a value that exists only once its configurator has been
  used. These are **not** statically enumerable in general, but the candidate values are usually
  sitting in the MAKI constant pool (the string variables the program ships), which is worth harvesting
  as *suggestions* even though it is a heuristic rather than a proof.

Then re-run the motion and interaction sweeps **per state**. This is the stage that turns "we support
Defix" into "we support one of Defix's nine displays, and here are the eight we have never drawn".

### S4 — Aggregate and rank

Invert everything per-skin into corpus-wide tables:

- **Demand index:** capability → number of skins that declare it, split Gold/Silver/Bronze, with a
  sample of skins to test against.
- **Impact score per skin:** a crude but honest "how dead is this skin" — `unresolved bitmaps`,
  `dead controls / interactive controls`, `still objects / animated objects`, `surfaces routed to
  classic fallback`.
- **Coverage per skin — the metric that would have found the VU meters:** *what fraction of the
  objects this skin declares has ever been made visible in any explored state?* A skin whose default
  scene draws 69 of its 240 declared objects is not a skin we have measured; it is a skin we have seen
  the front page of. Rank low-coverage Gold/Silver skins for state-space work the same way missing
  capabilities are ranked, and treat a large declared-but-never-rendered set as an explicit unknown
  rather than as absence of a problem.
- **Severity classes**, in descending order, because they are not comparable:
  1. **Skin-dead** — fails to load, crashes, or renders nothing
  2. **Surface-dead** — a whole window/tab/pane blank or unreachable
  3. **Control-dead** — individual controls inert
  4. **Motion-dead** — animation declared but static
  5. **Cosmetic** — wrong colour, wrong metrics, wrong font

**Ranking formula** (deliberately simple, tuned by hand afterwards):

```
priority = skins_affected × severity_weight × visibility ÷ est_cost
```

with `severity_weight` from the ladder above and `visibility` distinguishing "on the main window at
rest" from "three clicks into a configurator". Publish the top 20 as the work queue. **The queue is
the artifact** — no phase should start without pointing at a row in it.

---

## 7. Build order (frozen 2026-10-19)

Built:

1. **Corpus runner + S1 load census** — `wal_skin_census.sh`.
2. **S2 MAKI static demand** — `wal_feature_index.sh`, `features.tsv`.
3. **S4 aggregation + demand index** — `wal_demand.sh` (B182–B201).
4. **S3 motion sweep** — `wal_motion_sweep.sh`, `impact.tsv`, `ranking.tsv` (B209–B210, parked).
5. **S3 interaction sweep, click and drag gestures** — `wal_interaction_sweep.sh` (B206–B208).
7. **Pre-merge gate** — the sharded render sweep, ~25 s over Gold+Silver.

Parked, not owed: arc and right-click gestures, the menu sweep and its inventory, host-menu
detection, S3.5 state-space enumeration and coverage, the supported-surface manifest and XML
census, motion hashes in the gate.

---

## 8. Scaling the corpus past ~1,000 skins (locked 2026-10-19; built 2026-10-19 — history)

**History.** B166–B172 are closed into `backlog-archive.md`, and every command below is documented
in `reference/harness.md`, the copy to keep current. The decisions stand; the instructions to
sessions are spent.

**Why.** `scripts/wal_corpus_crawl.py` found 906 modern skins not in the 89-skin corpus
(winampheritage, archive.org `winampskinsmodern`, wincustomize). Admitting them as-is breaks every
corpus-wide action, so S0 is finished as below and the actions are re-scoped by tier. The work was the
**B166–B172** rows, in that order; this section is their spec, and each
row is closed against its own done-criterion.

**Superseded (2026-10-23):** row progress lives in `WINAMP5_TASKS.md` and the archive, intake
progress in the intake's ledger, and this section changes only by `skills/skin-intake` § *Changing
the plan*. The copy rule below still applies.

**Then hand the session's skins over for in-app evaluation.** Every skin the session admitted to
Silver or Gold is **copied** (never moved) into `~/Library/Application Support/NullPlayer/WinampModernSkins/`,
the app's own skin folder, so the user can try them in the app; the session's closing note lists them
by file. Copied, because the corpus copy is the measured input and must not change with the user's
use of the app. A session that admitted no skins (B166–B168 do not) hands over none, and says so.

### How deep each skin is evaluated

Four depths, and only the first is part of this plan for every skin:

1. **Automatic first round — every candidate, every tier.** The census (load, rating, surfaces, hosted
   windows) plus the static feature index. Headless, deterministic, no human. This is what rates and
   admits a skin (B169).
2. **Targeted runs — any tier, by selection.** Impact-selected sweeps (`--touching`, B170) re-render the
   skins a change could affect. Still automatic.
3. **Intake pass — every skin in an intake batch** (changed 2026-10-22). The `skills/skin-triage`
   pass: headless over every window, button and component, then live. This is what promotes a
   batch to Gold.
4. **Full audit — Gold, and Silver on request only.** The graded report (`/wal-skin-report`).
   Never for Bronze, and not part of this plan's work; admission to Silver makes a skin eligible for
   an audit, not owed one.

B166's per-skin log files are none of these — they change *where* the existing dump output is written
so a corpus run can't lose lines, not *what* is measured.

### Progress

- **B166 closed 2026-10-19.** Every skin's dump lines go to `png/<skin>.log`; two consecutive
  89-archive passes had zero damaged logs and matched the stdout-era pass for every skin it had not
  damaged. The table row "Damaged logs" below no longer scales with the corpus: there are none to
  re-run. No skins admitted, so none handed over. Next: B167.
- **B167 closed 2026-10-19.** The corpus is copied to `WinampModernCorpus/{gold,silver}/` (56 + 33)
  and recorded in `corpus-manifest.tsv`; every corpus script defaults to gold+silver. A sweep over the
  new location matched one over `WinampModernSkins/` at the same rev bar the two documented
  nondeterministic items. **Decision changed:** Gold is the `skins.md` status-table set, 56 archives,
  not ~10–15 — the table is what we have worked on. `WinampModernSkins/` still holds all 89 until the
  user prunes it to their own installs; nothing reads it as the corpus any more. No skins admitted, so
  none handed over. Next: B168.
- **B168 closed 2026-10-19.** `scripts/wal_feature_index.sh` writes `features.tsv` (`harness.md` →
  *The static feature index*). It ran over gold+silver (89, all load) and the 906 candidates (54 do
  not load and keep their XML rows) with no skipped skin, byte-identical twice, and four archive
  reach figures reproduced against an extract-and-`rg`. **Decision changed:** the MAKI half reads
  every `.maki` the archive ships as well as the bound programs, because a script in an
  uninstantiated `<groupdef>` is never bound at load — exactly the demand S2 is for. For B169: value
  should count `maki-*` and `xml-*` features but not `family`/`load`, and the bronze/quarantine split
  can start from the 54 `load failed` rows. No skins admitted, so none handed over. Next: B169.
- **B169 closed 2026-10-19.** `scripts/wal_intake.sh` rated all 906: **25 silver, 827 bronze, 54
  quarantine** (the 54 `load failed` rows). Two runs byte-identical, 48 min each — the census's
  hosted pass is ~40 of that, ~2.5 s a skin, so a full Bronze census is a batch job as planned.
  Post-admission sweep (the new baseline): 114 skins, 93 s of test time, the 25 new ones 28 s of it
  (~1.1 s a skin). **Gain curve** (new features per pick, first 60): `290 131 125 103 97 94 93 91 91
  81 72 62 61 52 52 47 42 39 39 37 36 35 35 34 33 | 31 30 27 24 23 21 19 19 19 18 17 17 17 16 16 16
  16 15 15 14 14 14 13 12 11 11 10 10 10 10 9 9 9 9 9`; 123 candidates clear gain ≥ 3, 55 clear 10,
  594 add nothing. So **the budget of 25 bound, not the gain floor** — rank 25 still added 33.
  **For the next intake, re-weight gain before raising the budget:** ~1,600 of the ~2,000 features
  the picks added are `tag@attr`, so one new tag with its attributes scores ~15 (rank 25, `machina`,
  is two new tags; rank 60 is one), and a typo (`container@miminum_h`) scores 1. Count a new tag once,
  `tag@attr` only on tags the corpus already has, and the gain floor becomes a real filter. Handed
  over (copied into `WinampModernSkins/`): the 25 silver files listed in the B169 archive entry.
  Next: B170.
- **B170 closed 2026-10-19.** `--touching <feature,…> --index <features.tsv>` sweeps every tier's
  skins whose index rows name a feature (`Wasabi:Frame`: 9 of 995, exact); `--shards K` splits the
  sha256 order over K `xctest` processes after one build. Gold+silver: 81 s at K=1, 30 s at K=4, 22 s
  at K=10, memory flat at under 3 GB, every K equal to K=1 bar the known nondeterministic pair. The
  core count is the ceiling, so **use `--shards` = cores** (10 here). **Decision changed:** shards
  run `xcrun xctest` on the built bundle, not `swift test` — SwiftPM's `.build` lock serialised K
  `swift test`s to the K=1 time. The pre-merge gate is now ~25 s, so the Silver budget is no longer
  bound by sweep time at this corpus size. No skins admitted, so none handed over. Next: B171.
- **B171 closed 2026-10-19.** `scripts/wal_reach.sh <kind> <regex>` prints reach per tier with the
  manifest rev, from an all-tier index at `WinampModernCorpus/index/features.tsv` (995 skins, 375,489
  rows). It reproduced B170's `Wasabi:Frame` 9 (4/1/4) and a per-file `getEndFrame` count (3/2/20).
  **Decision changed:** the manifest lists four byte-identical archives twice, in gold and as silver
  re-adds, so tier is joined by content and a duplicate counts once at its better tier — silver's
  denominator is 54 distinct skins, not 58 rows. No skins admitted, so none handed over. Next: B172.
- **B172 closed 2026-10-19.** The docs name `WinampModernCorpus/` as the corpus and
  `WinampModernSkins/` only as the install folder; the tier rules and the hand-over copy moved into
  `harness.md`, and the triage playbook's §3 marks S0 and S2 built. No skins admitted, so none
  handed over. §8 is complete.
- **Intake #2 admitted 2026-10-22** (`feat/wal-intake-2`, rev `2987be4e`). Gain re-weighted first:
  a new tag counts once, `tag@attr` only on a covered tag. Run over the 827 bronze: **25 silver, 802
  bronze, 0 quarantine**, 45 min. **Gain curve** (first 60): `31 27 16 16 14 14 12 11 11 11 10 10 10
  9 9 9 9 9 9 8 8 8 7 7 7 | 7 7 7 7 7 6 6 6 6 6 6 5 5 5 5 5 5 5 5 5 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4`.
  Against the old weighting's top of 290, the floor now filters: a pre-run check over the all-tier
  index had 89 clear gain ≥ 3 and 12 clear 10. The budget still binds (rank 25 adds 7), so ≤ 25 / ≥ 3
  stands; by this curve ~64 more clear gain ≥ 3 — about three batches, the next ending near gain 4.
  Post-admission sweep (the new baseline): 139 skins, 29 s at `--shards 10`, no failures. Batch:
  DDtank_Glass_Winamp_Skin, RODE_3_Lite, hm_Touch_m_1, MIDISUI_1_1,
  MD__Ganbare_Rakkatan_the_Sixth_(fixed), Metaskins_net_-_H2O_Liquid, Winamp_Single_GUI,
  wasabi_player_skin, Official_Mad_Magazine_Skin, MusicshowB_version, Moon_Groove_1-1, ArmorAmp,
  MetAlchemy_III_Wa3, MD_-_Ayanami_Rei_the_Fifth_v1, Vision_V1, Winamp_Portrait__WMP12_1, cPro__KAO,
  Ashen_Player_for_Winamp_1_1, EMP2, The_Crow__v1, RazorEdge_V1, Moonkore,
  The_Official_YoYoBoy_Skin, CPro_iPhone3gv2, Slimline_XP_final (`.wal` each); copied into
  `WinampModernSkins/`.
- **Intake #2's in-app pass** is tracked per skin in `docs/winamp-modern/intakes/intake-2.tsv`.
  Fixes that landed before the ledger, from defects seen in the app:
  ArmorAmp's spectrum and EQ drawer, MIDISUI's drawer, LED rows and library, Winamp Single GUI's
  films and their detach, Moon Groove's LCD, ticker and playlist bar (B255–B258), alphabackground
  layout sizing (B254), frame borders from strip art (B260), Vision's untextured frames, H2O
  Liquid's overfull paragraph, hm_Touch's timer digits. Filed: B253, B261. The branch's code-quality
  review filed B246–B252 and B259.
- **Intake #3 admitted 2026-10-25** (`feat/wal-intake-3`, rev `fc3043cf`). Run over the 802 bronze:
  **25 silver, 777 bronze, 0 quarantine**, 47 min. **Gain curve** (first 60): `7 7 7 7 7 6 6 6 6 6 6
  5 5 5 5 5 5 5 5 5 4 4 4 4 4 | 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3
  3`; 66 candidates clear gain ≥ 3, so 41 remain after this batch — batch 4 fills at gain 3 and
  batch 5 would be a partial 16 at the floor. Post-admission sweep (the new baseline): 164 skins,
  37 s at `--shards 10`, no failures. Batch: Sencillo_1_1, Abducted, WoopieAMP3, Angrenthoron,
  CardiumII, Avalon_Winamp_Modern, Apill, Aria_of_the_Soul, Circlo_T_roniC, Official_Trapt_Skin,
  Winampple_1_1, Clock V2.76, intellidesign, BeatSugar, Nebular, METASKINS-WooHoo-FER, Hybridv10,
  LCDx, cPro__Creed__Full_Circle, Celica_Amp, Ebonitefix, Official_28_Days_Later_Skin, Invicta,
  TAL_96, Freeform_Simpsons_Skin (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #4 admitted 2026-10-26** (`feat/wal-intake-4`, rev `18622d92`; the census stage logged
  `dfef14da`). Run over the 777 bronze: **25 silver, 752 bronze, 0 quarantine**, ~45 min. **Gain
  curve** (first 60): `4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 3 3 3 3 3 3 3 3 3 3 | 3 3 3 3 3 3 3 3 3 3 3 3 3
  3 3 3 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2`; 41 candidates clear gain ≥ 3, so 16 remain after
  this batch — batch 5 would be a partial 16 at the floor, as batch 3 predicted. Post-admission
  sweep: not run at admission. Batch: iCandy-2, Quadelic, Silverskin_3, StarTrek_LCARS_AMP_PADD_II,
  Official_Zwan_Skin, The_Music_-_Official_Skin, Jenna_loves_mambo, -MfS3-, MBOS, G2, WINyaMP3,
  The_Duk_Side_V3, LG_Free_touch_the_music_, cPro__Mecha_1_1_1_1, MultiButtons_v0.02, MIPOD,
  Sepultura_Dante_XXI, Manchester_United_Red_Devils_Skin, OrbFace, pumaSKIN, Ar-Za-Jo,
  GlassAMPfinal, Ryoko_Asakura__Winamp_Skin_1_1, PAD, NEO (`.wal` each); copied into
  `WinampModernSkins/`.
- **Intake #5 admitted 2026-10-30** (`feat/wal-intake-5`, rev `adfef300`). Run over the 806 bronze:
  **21 silver at gain ≥ 3, 785 bronze, 0 quarantine**, ~50 min. **Gain curve** (first 60): `7 6 6 5 5
  5 4 4 3 3 3 3 3 3 3 3 3 3 3 3 3 | 2 2 2 2 …` (2 to rank 72); gain 2: 51, 1: 99, 0: 635. The floor
  was dropped (*Decisions*) and ranks 22–25 re-tiered to silver from the same ranking: **25 silver,
  781 bronze**. Post-admission sweep: not run at admission. Batch: Draculas_Helmet,
  Bubble_Tea_-_Updated, Braun_CC_50, -Graviton-, _Mercury, Kepler_1.1, AS-FxS,
  Stargate_Winamp_-_SG1_edition, D-Shock, Electrolium, Winamp_Media_Tower_v11, Official_The_Hives_Skin,
  Official_Foo_Fighter_Skin, Xenon, XP_Blue_ver2, SONY__WALKMAN, HALOAMP, American_Rag, X-Theme,
  The_XP_Style_WinaMP3_Player, QL2, Official_Midnight_Club_2_skin, GoldenBeauty, SpongeBob_Squarepants,
  MD_-_Iwakura_Lain_the_Fourth_v1 (`.wal` each); copied into `WinampModernSkins/`. i-Skin (rank 323,
  gain 0) added to the batch by the user the same day: **26 silver, 780 bronze**. iPlay (rank 58, gain 2)
  added by the user the same day for GitHub #643 (B320): **27 silver, 779 bronze**.
- **Intake #6 admitted 2026-11-05** (`feat/wal-intake-6`, rev `039b1d2d`). Run over the 779 bronze:
  **25 silver, 754 bronze, 0 quarantine**, ~45 min. **Gain curve** (first 60): `2` through rank 45, then
  `1 1 2 1 1 1 1 1 1 1 1 1 1 1 1`; the 25 silver are all gain 2. Post-admission sweep: not run.
- **Intake #7 picked 2026-11-07** (`feat/wal-intake-7`, rev `4f167819`) by `wal_intake_pick.sh`, no
  crawl: the next 25 bronze of `intake-6.ranking.tsv`. **58 silver, 729 bronze, 0 quarantine.** Batch:
  shark5final2, Battlefield_Vietnam, Winamp-2006, Hitchhikers_Guide, Underscore, EW, Software, Kyoko_Fukada, Chronabie, AniTransformers, Project_DU_Television, Blue_and_Silver_Pro, Star_Wars_Player, Shark_by_HH, W%C3%83%C2%BCrlitzer_V3_1, Official_Powerade_Skin, UltraBM_v1, CC_Red_Aler_2, Compact, EMP, Tuneup_v1, Echo, NightWing_II, Big_Red_House_, Winamp_Skin_Yuki_Morikawa (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #8 picked 2026-11-09** (`feat/wal-intake-8`, rev `b6a8f81d`) by `wal_intake_pick.sh`, no
  crawl: the next 25 bronze of `intake-6.ranking.tsv`. **58 silver, 704 bronze, 0 quarantine.** Batch:
  cPro_SC, The_Chronicles_of_Narnia, Cyclop_VX1, sa, AR-7, Pixelated, Tokyo_Drift, MacOSesque_v1_2, PokerRoyalFlush, Just_Buttons, Thanog_, Lara_Flynn_Boyle_The_D3vil_Inside, GlassAMP2, Nokia_5800_XPressMusic_by_techmafia_1, Freddy_vs_Jason, Fast__Furious_Winamp5_Skin, Wii, Pax_Amp, Turner_Classic_Movies_Winamp5_Skin, remote, Heroes, Catwoman_Winamp5_Skin, -Lithium-, EI_V2, Olimpiadas (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #9 picked 2026-11-09** (`feat/wal-intake-9`, rev `47b00c7b`) by `wal_intake_pick.sh`, no
  crawl: the next 25 bronze of `intake-6.ranking.tsv`. **58 silver, 679 bronze, 0 quarantine.** Batch:
  GUILTY_GEAR_XX_WINAMP5_SKIN, _Scythe, Official_Dawsons_Creek_Series_Skin, NaturallZ, IPHONE_THEME_ALBUM_ART_SUPPORT, LCD_hm1_m, Artzar, Jpod, Dr_Who_--_Monsters_and_Villains, Simplistic_Vision_2, MERCURY_1.0F, blackwhite_version1, Minima, AmpTunes_III, Enter_the_Matrix, Official_Go_Army_Winamp5_Skin, Lapis_Lazuli, Nokia_7210_Amp, HUD, Lou_Reed_-_The_Raven, cPro2__HOLOlike, ipamp14, LiquidStar, HardHouseCafeAmp, Helloween (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #10 picked 2026-11-10** (`feat/wal-intake-10`, rev `287eff6f`) by `wal_intake_pick.sh 50`, no
  crawl: the next 50 bronze of `intake-6.ranking.tsv` (50 at the user's request; the pick's cap is now 50).
  **83 silver, 629 bronze, 0 quarantine.** Batch:
  Liverpool_FC_Winamp_3_Skin, The_ATL_Winamp5_Skin, Blogz, absurd_5, Resurgence-2, Halloween2003, Official_Angel_Series_Winamp5_Skin, Washed, Dawn_of_the_Dead, No-Vita, Psonidelic_v2, Dynamic, X_Sphere, AOL_Broadband_Winamp5_Skin_, gtutorials.dap.ro, Bach, Smallville_Digital_Album, Slim, Batman_Begins, K-Tech_SFX_-_201, Quinto, Magic_Snow_Globe, SleekyXtra, Danielle_Fishel_Double_Diamond_1_1, Wurlitzer_v2, Overdrive, Studiosus, The_Official_Slither_Winamp5_Skin, Clean_AMP, Simple_Amp_, miniplayer, BigBerthaSanctuary_1_1_1, GC_Winamp_Skin, ChewingAmp, Nokia_6600_AWK, RemoteSensing, Energy3, Act3scene2_-_prototype, REM_-_Morning_Team_-, Casio-G-Shocked-V2, cd-FALCON, RayPlayer, 3IO, Xbox_Amp, Tewnz_2.0, Qwest_V2, WGlass, Lelouch_of_Code_Geass, Miyabi_Skin, AIRCELDialer_Tunes (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #11 picked 2026-11-11** (`feat/wal-intake-11`, rev `4d139aba`) by `wal_intake_pick.sh 50`, no
  crawl: the next 50 bronze of `intake-6.ranking.tsv`. Wurlitzer_v2 stays in silver from #10 (B414, B422).
  **84 silver, 579 bronze, 0 quarantine.** Batch:
  cPro_Expensive_Hi_Fi, Akbank, The_Hobbit, iTunes_Mini_PowerMetal2_by_newaveCR, cPro__cirQ, CLS-JO, PUMA_v1.08_Speed_Boot_Winamp5_Skin, Calm_Mind_by_ROBODRON, Keep_on_truckin, cPro__cMP11, T3-Amp, sucksdotcomwinamp, Oddworld_Stranger's_Wrath_1, Skimple, New_York_Minute_Winamp5_Skin, Hals_Eye_1_3, Fuzzy_Muffins, EI, Tessa_Winamp5_Skin, Auriga_V5, mcgen v1.2, Scooby_Doo_2, Sailor_Moon_Modern_version_1, Official_Austin_Powers_3_Skin, Crystal_Skin, Doublehelix, Mini_Me_2_-_Reloaded, PioNner3, Syncrosect_01, Cannes, cPro__Blue_Green_Whale_Amp, Multiplastic, cPro_Candeo, blink182_feeling_this, heart_, batman_on_the_move, Nonstep, cPro__Windows_XP, fnk_32v1R10, cPro_WinampVista, sx-2, cPro__cMP10, Buffy_the_vampire_slayer__the_codex, cPro_smplwhite, True_Blood, VISION_WINAMP_SKIN_, Venus, Snow_AMp, Kaskus_, The_Control_Panel.
- **Intake #12 picked 2026-11-15** (`feat/wal-intake-12`, rev `f6fd28be`) by `wal_intake_pick.sh 100`, no
  crawl: the next 100 bronze of `intake-6.ranking.tsv` (100 at the user's request; the pick's cap is now 100).
  **134 silver, 479 bronze, 0 quarantine.** Batch:
  Electric_Guitar_Skin, capsuleII, Golden_Healer_by_ROBODRON, LayerONE, boxOr, Pepsi_EVo, MIni_Ipod, Nikki_Nova_V3, Helios, Official_How_to_Deal_Winamp3_Skin, Smoking, Official_A_Man_Apart_Skin, nematicfinal, January_29, Official_FreeAmp_Skin, Classic_KilJaeden_The_Deciever, Nokia_3650____Version_2, Friends_nbc, ClipUp_101, cPro_Opera.v.J, The_KidsWB_Winamp_3_Skin, Club_Dread, venom, Green_Machine, Pioneer_Stereo_V1, CALL_OF_DUTY_BLACK_OPS_'NAZ_PLAYER, Palillo, WTM, iTunes_Mini_XiDGAlbook_by_newaveCR, Soundwave, Mizuho_Winamp_Skin, Pebble_-_England, Smokin_Aces, Energy_Hands_by_ROBODRON, _Neptune, Client_V2, _Fiery_Gear_, Mogyoro, Skinit-net, Harmonizer_by_ROBODRON, Jessica_Alba_Modern_Skin_ver_1, cPro_Celluloid, cPro__insekticid, Motorcycle, Simple_Skin_V5, ModernClassic_1_1, Official_LOTR_The_Two_Towers_Skin, Biohazard_V2, Classix_Player_1_1, Simple_skin_V2, Classic_Jesse_McCartney, JetBlue_Card_Winamp5_Skin, BWA, U2_No_Line_on_Horizon, Amp3LCD, cPro__FlaT, Lazer_Magick_by_ROBODRON, Fc_Vaslui, Boarding_House_Winamp3_Skin, OHE3, iRobot, Marko_Egger, Official_Hot_Action_Cop_Skin, Scattershot, Capsule_II, Pink_Alicia_Moore, Chasing_Liberty_Winamp5_Skin, GhostSlate, Official_Smallville_Winamp5_Skin, Official_Rolling_Stones_skin_, Auburn_, cPro__cMP12_1, One_Piece_Lover, cPro_Colors, Queensryche, 666HIM666, FedererAmp, Point_Blank, Atomic_v1-1, YoungJin_Kwak, cPro__Royale_XP, D-K9, MetalEdge_v1, The_Ninja_Star, CANUS__by_d4f_Mac, cPro__POP_1, Cpro_Tokio, CCZ-45, Modern_Bleach, ROBODRONRobert_V_Padron_1, Teenage_Mutant_Ninja_Turtles, cPro_Ebonite, agulial_del_america_skin, Boneless_Knight, FLIGHTPLAN, Metal_Gear_Solid_2_Skin, Reliance_Mobile, cPro_Fluke, YST, Opulent_Records_Player (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #13 picked 2026-11-16** (`feat/wal-intake-13`, rev `fd8a552d`) by `wal_intake_pick.sh 150`, no
  crawl: the next 150 bronze of `intake-6.ranking.tsv` (150 at the user's request; the pick's cap is now 150).
  **184 silver, 329 bronze, 0 quarantine.** Batch:
  Get_Connected, Justin_Bieber_Skin_Winamp, cPro_Cup_Of_Tea_by_Veroka, Proper_Records, Crystal_Power_by_ROBODRON, redsmoke2, Angel_Beats!, The_Official_Ben_Tjibe_Skin_v1, BusterVer2, Mini_Me, MXP_Green_Flavour, Official_Linkin_Park_Skin, Braun_CC_42, J5, -Sonara-, Official_Torque_Winamp5_Skin, The_Amityville_Horror_Winamp_Skin, minnieeee, Noinc, Chicken_Little, Gothic_Metal_v2_1, Tewnz, Manhunt_Official_Skin, cPro_RadioPlay, More_Blogz, Black_Song, Starsky_and_Hutch, Lounge, Nintendo, Kaskus_regional_Kalimantan_Tengah, Act_3_Scene_1_, OXAmp, 1_Giant_Leap, PowerPak_007_Deluxe, ar7, Hong_Kong_Phooey_V3, ZDL_GOLD_STACK, KTENSION, Neo_iPod, Azenis_2, Angelic_Blessings_by_ROBODRON, Juke_Box_1950, Akbank_TP_, evolver, Toby_Keith_Live_from_10-10-220_Skin, Official_Red_Hot_Winamp3_Skin, Hoop_Life_WA3_version, steaua_bururesti_skin_By_dr_cbg, team_mclaren_mercedes_mp423, iTunes_Mini_Silvier_by_javier&newaveCR, The_Official_Ford_Sync_Winamp5_Skin, iCandy, HALO_REACH_ELITE_AMP_1.2F, Airtel__Song_Catcher, cPro__minimal_1_1_1_1, bali, Carma_Clearing_by_ROBODRON, candybar, Live_Times_Square, informatika6, Copter, cPro_Stress, Alpine9243R, --Suicide_Commando_1--, Sony_Ericsson__W595_Sharing_My_Music, Godsend_Winamp5_Skin, Kaskus_Black, Mini_Me_III_Revolutions, WLU, SCCT__DigitalWinamp2011, TKAL96, Mein-Teil, Morning_27, technolizewinamp, team_mclaren_mercedes_mp4-21, XMP, team_mclaren_mercedes_mp4-22, Space_Invaders_by_flatmatt_1, ProtoType, Sacred_Heart, Quadcore, Gs_Skin, CocaCola_Musica_Winamp5_Skin, Official_Witchblade_TV_Series_Skin, Kaskus_Batik_Indonesia, cPro__Braun_atelier_1.02, XForces, cPro_Relax, WM_Player, K-Jofol_V5, Nokia_3300_Winamp3_Skin, Media_Whore, Vista_Green, Blood, cPro__HiFi_73, T_624, Butterfly, MERV_skin_v2, Bingo!_Red_Chilli_Bijli, Smallville_Metropolis_Winamp3_Skin, cPro_Chinese_Democracy, MINCH_YODA_1.0F, I-M-S-72, GNature, Doctor_Who_-_10th_Dr_Adventures, The_Punisher_Winamp_5_Skin, Angelic_Light_by_ROBODRON, Saphire_Glass_m, Technics_SA_-_712_X, Blue_Tech, Black_Heart, cPro_Pure, M3, Jelly_Fingers, sd1, Eeyore-toy1, Spiderman_by_CarlosP, CPro_Fluke_Dark, MetalVista, Fifi__Modern, Pro_Stak_1A, Iron_Cross, CROSSNET_Official_skin, Fenerbahce_Old_Flag_1907, S-teck, C_Pro_gothic_metal, Sisters, Alyson_Hannigan_Hottie_AMP, cPro__Contemporary_Vision_1_1_1, CPro_Winamp3000, Macosx, Nokia_3200_Winamp5_Skin, Official_GTA_Vice_City_skin, HandComputerV2_1, Flashing_Jukebox, RedButton, Monochrome_Factor, Virginia_Tech_Winamp3_Skin, Aya_Kiguchi, 3Sat_Digital_Winamp_1_1_1, Additional_CPro_Steam, ZDL_Gold_Stack_mk-II_REEL-TO-REEL, remote-2, Oven Winamp, arachnid, cPro2_Aluminum_1_1, David_Beckham_Winamp_3_Skin, Bon_Jovi_-_Bounce_-__Winamp_3_Skin, Six_Miller_FTF, SA-2 (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #14 picked 2026-11-17** (`feat/wal-intake-14`, rev `fd8a552d`) by `wal_intake_pick.sh 200`, no
  crawl: the next 200 bronze of `intake-6.ranking.tsv` (200 at the user's request; the pick's cap is now 200).
  **234 silver, 129 bronze, 0 quarantine.** Batch:
  What_a_Girl_Wants, Radiance_Corrected_version, Dill_Mill_Gaye_1.0, Metallica_Metallica, Nokia_5800_XpressMusic, iPhone, Underworld_Evolution, FordGT, Digizaar, ORBAMP, Insomniac_v1, H.o.E._P, Inducer, Orbital, EndlesS, ZDL_ANALOG_STUDIO-5_for_winamp-5, CSA_skin_v1, cPro_FutureUncertain, Alfa_Romeo_History, skin_by_GOKS, The_Unauthorized_Matrix_Skin, Sony_Media_Tower, Walk_Hard_Winamp5_Skin, REVIVAL1.0F, iNTELLI_design, DreddfulAmp, Vista, Epsilux, StreetFighterModern, Loonatics_Unleashed, MusicPadClassic, crysis_modern_skin, Noir_Merielle, cPro__Winamp_Azenis, Radio_Flash_Online, Mini_Me_IV, cPro__Classix, Heart_of_Steel, cPro__Ashen_Tundra, Andromeda_Winamp5_Skin, EGG, Anime_Shogo, Rumbling_Amp, Macosx-2, 44_Magnum, Official_Tom_Petty_Skin, CompactSE, Xplod-Speaker-Sony, Lexicon_1, Roy_Keane_Winamp3_Skin, hpcalc_HP49G, MXP_Silver_Flavour, Steamed up 1.0, asnw, Capped, Leviathan-1_0_b, The_WB_Winamp_5_Skin, Impulse, Max_Payne_2_Official_Skin, Gateway_Valentino_Rossi_-_46, FlipClock, Terminus3000, Trance_Critic_v2_0, WMP11, LichtenStein, MD_-_Ice_Bear_Lain_the_Third, MerryChristmas, Center_Fresh, The_Flames_of_Hell_-_Rurouni_Kenshin, Morlock, Pebble, team_mclaren_mercedes_mp4-17d, Classic_Yasuomi_Umetsu, KON!__Hirasawa_Ui, iTunesMiniAppleheavenmaliktrey, Peanut, Intruder, The_Official_Private_Law_Unlam_0.1_Alpha, --Orion--, XPlod, Godsmack_-_Faceless, Yaxay3, CarlosPs_Nokia_3650, cPro__NV_7382, modern_warfare_2, Baroque_1.0, cPro_Orca, Tattoo_Amp, Dna_RepairVM_by_ROBODRON, Assmosis, Resin, IMAX_Nascar_3D, Arion, Echerry, Angel_skin, SERO_OVERDOSE_Official_Skin, cPro__ACDC__Black_Ice, LayerONE-2, Looney_Tunes_Back__in_Action, House_of_Evil_E.P._Evil_Player, sx, BadSyntax, Radiohead__Hail_to_the_Thief, Nokia_Xpress_Music, cPro_Azior, OpalRedemption01, MXP_Rainbow_Flavour, Sencillo, MoodLogic_Skin, Rapid_Bucuresti_2.0, buffy_the_vampire_slayer, Devay, 15_June, iAmp, Eva_Longoria, Dr_Who_The_Ten_Doctors, BlackRose, Van_Helsing, NationalTreasure, ReelToReel_Machine__Sony_Edition, Type-A, The_WolfPack_Clan, Koalla_2, Gunsinger_Girl_Winamp_5_Skin_1, Ichigo_Mashimaro_(Ind1.0), Winamp_Media_Tower, RADIATE, cPro__iRda, Official_Channel_One_Skin, Nathalie_Hayashi, Electra_Winamp_Skin, GreenDream, Vindow3, MXP_Blue_Flavour, Sonic_Skin, cPro__cMP11B, The_Official_Lara_Croft_Winamp_Skin, MalteseXpSkin, The_Dukes_of_Hazzard, XSP, Drone_v1, Azumanga_Winamp5_Skin, TiMoKi_NET, Project_DU, Optimus_Prime_Transformer, PADD_Musical_Inteface_mk7, Scare-amp, cPro_Aperture, cPro__Satin_Port_1, James_Kellison, Samsung_Corby, Nitrous_Audio_CTI, CNYforWinamp, Ben_Tjibe__SM, team_mclaren_mercedes_2004, Winamp_Modern_Holiday_-_2005, Graviton, Stylize, Probe_V5, cPro__FryAmp, SimpleSkin_1, Aqua_x1, Orbis, Watchmen_-_Modern, TShirts_Fc_Vaslui_1, Ayum_Hamasaki, ProStak_II, S3, Gisel_Idol_, Official_Merv_4_Skin, SOS_Brigade_Winamp5_skin, NewAmp, Electronica_Industriala, donaumarkt_MP3_Festival, The_Dark_Knight_Winamp5_Skin, ZDL-AUDIOPHILE_Stereo-System_5-Plus, Chevy_Number_29_Car, Brown_Sherina, Bleu_Thing_V3, CPro_Plasticine, Sony_MPFX3-WA5x, FRIENDS_1_1_1, Pimeer_v2-2_Ultime, Kaskus_v_1, Zelda3-Links-Tools-V1-02, team_mclaren_mercedes_mp4-20, Winamp_Zune, reflexion w, cPro__Satin_Carbon_Port_1, DOMINO, RpgClubRussia, Resurgence, English_Premier_League, One_piece_winamp, Win_an_iPad!, cPro_Metallica__Death_Magnetic, Seta, The_Chronicles_of_Riddick, AudioRack, TANKCSApDA (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #15 picked 2026-11-23** (`feat/wal-intake-15`, rev `bd5fd909`) by `wal_intake_pick.sh 200`, no
  crawl: every bronze left in `intake-6.ranking.tsv` (129; the ranking is now exhausted).
  **163 silver, 0 bronze, 0 quarantine.** Batch:
  Winamp3_Default_Skin, reflexion, GonchiSkin, amber, Zelda3-Ocarina-V1-02, Eve_01_Amp, Client_V3, Final_Fantasy_X-2_II_Skin, ABPlayer, Miley_Cyrus_Gray_line_1, Harmonized_Water_by_ROBODRON, Barracuda, Nitrous_Audio_CTI2, capsule, AntiqueRadio, SD777z, Official_Batman_Winamp5_Skin, ocrana, iTunes_Mini_LabelOS_by_newaveCR, -Flo-, Classic_Sara_Aspen, 1936_Zenith_Stratosphere, Matrix_Online, Azenis_mimi, Special_Clock, Noir_Kirika_Modern, Customize.RU_Skin, CLIENT, Official_Six_Flags_Theme_Parks_Skin, Xploit_2, Vista_Player, cindy1, Simpsons_Freeform_Skinfinal, Ludwig_Bemelmans_Madeline, Official_Coldplay_skin, CD_Amp, Nokia_5800_Xpress_Music, Ghost_Slate, WinAMPloid_01_Append_1, VANDREAD_WINAMP5_SKIN, Hardware, KMS_v104, Stone_Relic, The_HP_Winamp_Skin, cPro_smpldrk, funktion_v2, cpro__City_Night, cPro__MPxi_remix, Megan_Fox, SKooool, HARMONIA, lexicon2, White_Noise, Vision, cPro_GUNS_N'_ROSES, ASfx21Evo, Classic_Grafiti, Official_Smallville_Skin_-_The_WB, YANNI_English_version, Troy, Nike_total_90_aerow, Bigreds_IOLSC_Bjm_Unofficial_BetaVersion, cPromunchenbywilians, ZunAmp_1, cPro_Zen, Cruz_Azul, Official_Six_Feet_Under_Skin, The_Beerfest_Winamp_skin, cPro_Venus_Port_1, BlockedWIRE, Official_Charmed_TV_Series_WA_5_skin, Qwest_Amp, cPro_Erbium, CPro_Fluke_2, grafika, cPro_Anunaki, Mehmet_Akar, Cyanian_2010, SUPER_BLACK, Almin_Agic_Skin, Manutd, FIFA_WorldCup_Germany_2006, Street_Fighter_Modern_v2, Coca_Cola__My_Coke_Music, BumbleBee, Ichigo_And_Rukia_Modern_Skin, Cell, Airtel__Hello_Tunes, The_Official_Grind_Winamp_3_Skin, Gintama__Gintoki_&_Katsura, Mutant1, Batman_Arkham_Inspiration, Classix_10k_Modern, dark_peace_v3, Chevy_Number_8_Car, cPro__Winamp_Classic, Jeep_Wrangler_Winamp5_Skin, Nokia_X6_Winamp_Skin_by_Brump3.com, Red_Pearl, YounJin_Kwak_(dewytear), Official_MK_Deadly_Alliance_Amp, Massive_Attack_100th_Window, REVIVAL_1.0F, Samurai_Champloo_Modern, cPro_FR19, Sony_S2_Sports_Audio, ccpc, World_Cup_2010, Laboratory_Clinical_Art, cPro__Steam_1_1_1_1, 1933_Philco, Technicalium, Urban_Terror_2_6, Final-Fantasy_X2_Unofficial_Skin, Vodafone_Zoozoo, X-Slant, Two_sides, BIG_PROOF_2, Musique_Macabre, Darkside, Musica_by_pictoratus, ProjectDU_Fridge, Dragon_v3.0, Allsurf_-_Official_Skin, PlastAmp_2, Intensity_3, Ancient_Powers_by_Robodron_1, Shara_Aryo_in_Red, WMP_Aero (`.wal` each); copied into `WinampModernSkins/`.
- **Intake #16 picked 2026-11-24** (`feat/wal-intake-16`, rev `faf75bae`) by `wal_intake_pick.sh 50`, no
  crawl: with bronze empty, the pick adopts every skin already in silver: the 33 of the B167 seed set that no
  intake ever took, and Wurlitzer_v2, held back from #10 (B422 open). **34 silver, 0 bronze, 0 quarantine.** Batch:
  211786-Cpro_Winamp_Modern, 221721-cPro_MMD, 221955-cPro__Winamp_Media_Player_12, Anaheim_Player_01, Cpro__Ayon_Port_1, Diablo IV Skills V2, EPS_High-End_System_v1_test, Firefox, Hatsune Miku x Megurine Luka, Love Is War Miku V2, MMD3-4-5, Megurine Luka, PaddPreview, PionNer_AMP2, PokemonDS, SingItKitty, Study Skinning, TOX Milla, Tekken Lili, The_Nokia_5220_XpressMusic, TomK, Wiimote, Wurlitzer_v2, XENERGY1, cpro_interface_by_jinghis_d301whe, dewytears_v2_5_by_dewytear_d2yn025_BlackGlass, dewytears_v2_5_by_dewytear_d2yn025_PinkGlass, hatsune_miku_5_winamp_by_kaza_sou_d6izotp, jvc.tape.v0.5, k_jr_winamp_skin_by_marisa85_d329ymw, micro, motorhead_by_remib, nullsoft_media_player_10_forked_by_hb860-d7h03zd, pure_inspired_for_winamp_by_marisa85_d35ix2r (`.wal` each); copied into `WinampModernSkins/`.

### Decisions (fixed — re-open only with a measurement)

- **The corpus leaves the app's skin folder.** `WinampModernSkins/` is the importer's install folder
  (`WinampModernSkinImporter.swift`), so everything in the corpus is in the user's skin menu. The corpus
  becomes `~/Library/Application Support/NullPlayer/WinampModernCorpus/{gold,silver,bronze,quarantine}/`;
  `WinampModernSkins/` goes back to being the user's own install.
- **The manifest is the source of truth for tier**: committed `docs/winamp-modern/corpus-manifest.tsv` —
  `file, sha256, tier, source_url, internal_name, admitted_rev`. Skins are never committed.
- **Dedupe is by content, never by name.** ≥90% shared (path-under-skin-root, crc32) entries is the same
  skin. Filenames and `<skininfo><name>` both fail measured cases (three different `T-800`s; `K-jr.wal`
  vs `k_jr_winamp_skin_by_marisa85_d329ymw.wal`).
- **Two scores, never blended.** *Health* = the census rating plus the unimplemented-method count — how
  well we serve the skin. *Value* = static features it adds that the admitted corpus does not already
  exercise — what it is worth as a test case.
- **Admission is greedy set cover on value**, from the gold+silver feature union, ties to lowest sha256.
  Deterministic: a pure function of (candidate sha256s, corpus sha256s, git rev).
- **Tiers.** Gold = the `skins.md` set. Silver = admitted by value, budgeted per intake: **25 skins, the
  first 25 of the greedy order, no gain floor**. Agreed 2026-10-19 as ≤ 25 at gain ≥ 3; the floor was
  dropped 2026-10-30 (rev `adfef300`), when intake #5's run over 806 bronze found only 21 at gain ≥ 3
  (gain 2: 51, 1: 99, 0: 635). Every candidate goes through an intake; past the floor, rank only
  orders the batches. The budget is the sweep's cost. Bronze =
  the rest, census-only. Quarantine = does-not-load, crash or hang — a trap on real input is a security
  bug first (S1).
- **A batch is picked, not crawled, and checked live, not phase by phase** (2026-11-07, rev
  `c5fcc269`). Measured over intakes #5 and #6: the headless Phases 1–4 filed four rows (B317–B319,
  B361) and none was a real defect, while every fix came from the live census, the live pass and
  the user's round; the crawl's greedy gain was ≤ 2 for every remaining candidate and no crawl had
  quarantined a skin. So `scripts/wal_intake_pick.sh` takes the next 25 bronze in the last
  ranking's order, and a batch runs the click smoke (main window, then the Library opened, used and
  closed) and the census visual review, one fix pass, and the user's go — not a per-skin UI round
  (`skills/skin-intake`). A crawl of new candidates still ranks them with `wal_intake.sh`.
- **Tier decides which actions run.** Pre-merge render sweep = gold+silver. Impact-selected sweep
  (`--touching <feature,…>`) = every tier, selected from the feature index. Full Bronze census = batch,
  after an intake or before a release. App-driven tools (`skin-screenshots`, `window-census`,
  `skin-pick-matrix`) = gold+silver only.

### Why each corpus-wide action has to change

Linear from the 79-skin timings in `reference/harness.md`:

| Action | ~80 skins | ~1,000 skins |
|---|---|---|
| Render sweep, the pre-merge gate | ~5 min per capture | ~1 h per capture |
| Census (render + hosted) | minutes | 1–2 h |
| Damaged logs (interleaved writes, ~half of passes) | 1–3 solo re-runs | dozens per pass |
| Reach greps over a hand `7zz` extract, hand-quoted denominator | seconds | not tier-aware |
| App-driven tools, one launch per skin | minutes | many hours |
