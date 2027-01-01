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
(`docs/plexamp/phase-0-decision-record.md`). The target is level 41
(`PlexampSkin.engineLevel`; raise it with the target). What the spec has added
since, and the refresh of the local copies, is `plexamp-compatibility`'s.

## Containers

| Form | What it is |
|---|---|
| `skin.json` | the whole skin, shaders inline: every bundled demo |
| `<name>.plexampskin` | a zip of the folder below: every gallery skin; some bring fonts, pictures, shader files or sounds (`harness.md` § *The corpus*, step 4) |
| a folder | `skin.json`, `shaders/<name>.sksl` (an inline shader wins), `pictures/`, `sounds/`, `fonts/`, `preview.png` |

The preview (`.png` or `.jpg`) is never read by the engine. A downloaded skin carries a `published`
block (`skin`, `version`, `requires`: the lowest engine level it needs, `url`, `feed`); the bundled
demos carry none.

## How a skin is built

| Layer | Spec section | NullPlayer component |
|---|---|---|
| node tree: `root`, `landscape`, `below`; `parts`/`use`/`with`, `styles`, `hovered`/`current`/`landscape`/`buffering` blocks | skins.md § *Parts, blocks and styles* | `PlexampSkinExpansion` |
| layout: `style` is Yoga, plus `contain`, `safe`, `spill`, `step`, `baselineGrid`, `cap` sizes | skins.md § *Every node* | `PlexampYogaStyle`, `PlexampBaselines` and `PlexampScene`, over `CYoga` |
| `program`, `library`, node `"=…"` expressions, item programs | language.md | `PlexampParser`, `PlexampCompiler`, `PlexampBuiltins`; run by `PlexampMachine` |
| shaders: Skia runtime-effect SkSL, `half4 main(float2 p)` | skins.md § shaders | `PlexampShaderTranslator` → Metal |
| inputs: the player, the music, the queue, the window | language.md § *Inputs* | `PlexampSkinInputs` (the table), filled by `PlexampSkinHost` |

## Decoded: what the documents leave out

- **Shaders are Skia runtime effects.** `p` is the node's local point, in points from its top left,
  y down; `resolution` is the node's size in points. The returned `half4` is premultiplied, and
  `image.eval(p)` returns premultiplied colour (`mirror` multiplies the whole sample by a strength).
  Evidence: `ipod-nano-4th-generation` `shaders.wheel` returns `half4(c*a, a)`.
- **A colour uniform** (`float3`/`float4`) takes a program `color` as 0–1 channels: `metal` in
  `alloy` is `out color metal` (`#079de8`).
- **A uniform's number can be written as words**: Blades 360's `"metal": "1"` is 1 (its keys are silver in the
  gallery's picture, and green when it reads as 0). A name the machine knows still binds that variable first.
- **An array keeps numbers, its elements their declared type** (`PlexampCoercion.element`): read as a plain number, a
  `color` array's colour draws white (Hard Bop, #1388).
- **Metal stops the app at a texture past 16,384 pixels a side**, whatever its area. Every picture asks
  `PlexampValue.picture`, and a node turned in 3D that would be larger is drawn flat at a lower density.
- **`data` arrays reach a shader as a picture read by place**, no blending between values (`PlexampRenderer.arrays`,
  `PlexampShaderRuntime.Input.rows`); 9 of the 101 skins use it (an analyzer, a scope, a cover's colours as a mesh).
  `<name>Size` is filled for a skin's own `images` too.
- **`waveL` and `waveR` are the 576 samples sounding now** (`PlexampSkinAudio.wave`, a `WinampModernWaveformTap` on `.audioWaveform576DataUpdated`), at the
  music's pace and up to a tap buffer late, scaled to the recent peak. Taken from the full-rate stereo feed, as the levels and `fft` are, they
  changed ten times a second, and a scope stood still and jumped (#1386). They are 8-bit: a very quiet passage shows their steps.
- **`bass_att`, `mid_att`, `treb_att` and `vol_att` (their mean) ease from frame to frame** (`PlexampSkinAudio.easeAttack`): the tap delivers a
  buffer as seldom as every 100 ms, and read as they came they stood still five frames in six and then jumped. The raw
  `bass`, `mid`, `treb` and `fft` still change only with a buffer, and all read 0 once none has come for 0.15 s.
- **`requires`** in `published` is the engine level; the nano needs 34 (`volumeControl`).
- **A particle's `size` is points**: a `line`'s width (Amp's waveform is 2, Apollonian's glow
  ribbon 7), a `circle`'s diameter (Bloom's pollen 12–30), a `square`'s side; a `path` or `icon`
  fits `size` on its longer side, centred on `x, y`. Unset outputs read as `size` 2, `alpha` 1,
  `x2, y2` the particle's own point, `color` the node's `color` (white without one).
  `PlexampParticles` (`Render/PlexampParticles.swift`).
- **`count` on a `particles` node** is a number, an expression, or a bare name the program keeps
  (`"count": "wdN_n"` in Delay).
- **`persist` is on no corpus `particles` node**: only feedback nodes carry it (Flurry, Dusk,
  Washi, Phonautograph, Marble), so the per-particle memory is measured by its unit test alone.
- **Only Qobuz paints particles with a shader** (`"shader": "balls"`): the shapes clip the shader drawn over the node.
- **A program may call a function defined after it** (Lucid's `hueish`, called on line 127 and defined on 129);
  the site, which takes only skins its engine compiles, published it.
- **An `out` variable keeps its value** until the program sets it again; "worked out each frame" in language.md
  is not a reset. Its own `oneAlbum` example is set only as `queueVersion` changes, Tracer adds to its last
  `tapT`, and Lucid sets `ink` only as its colours change (cleared each frame, its texts were transparent).
- **A skin's queue holds the playing track and 30 either side** (language.md § *The queue's entries*), whatever the
  playlist's length (`PlexampSkinHost.loadedPositions`); `PlexampSkinContent` names every entry by its place in the
  whole playlist, so read one through `entry(at:)`, never `queue[i]`. NullPlayer's playlist window shows
  them all, so the family has no `SkinSurfaceRouter`: one that claimed the playlist left no way to the rest.
- **A skin with no `landscape`** (Groen Scherm, Retro TV) is Plexamp's own player in a wide window; ours stays worn, and
  the window is made tall for it (`PlexampSkinMainWindowController.fitWindow`).
- **A bare demo `.json` brings no files**: Departures' letters (`pictures/flaps.png`), Baize's numbers and Qobuz's fonts
  are missing from our copies, and were from the oracle's too, so its captures of them are as empty. The log lists them
  (`PlexampSkin: '…' has problems:`); the skin is worn without them.
- **A scrolling box its parents don't grow** (Lava's and Liquid's `flex: 1` box in a box without one) still
  shows its rows: Plexamp runs the list to the column's foot, inside its padding, where Yoga alone lays it out empty. One as tall as
  its rows (no `flex`: Canon, Flow, Vinyl, 19 in all) ends there too, or it has nothing to scroll (`testEverySkinsColumnScrolls`).
- **Beside its queue the player's backdrop is the window's** (`PlexampScene.takeBackdrop`): its root's ground and each layer that covers it are
  laid out for the whole window, once, and drawn in their turn among the player's nodes, so a layer after the controls (Phosphor's scanlines)
  lies over them and under the queue's rows. Their `as` is published where they are drawn. Not with `queueBackdrop: own`.
- **`scale.fit` fits under the title band**, and `"safe": true` isn't one of its values (`both`, `top`, `bottom`) and pads nothing: GBA SP writes
  both, and is centred in the whole window.
- **`persist` on a `feedback`** (Marble, Dusk, Washi, Phonautograph, Etch A Sketch; no document says it) keeps its last frame, stretched,
  through a resize. One that crosses into the other layout (500 points, or landscape) starts afresh: its node is another.
- **`bleed`** (`PlexampRenderer.growing`): marked on the root it is the root's own fill alone, so Bleeding Edge, which marks
  nothing else, shows its dark tint in the gap. 21 skins mark none (Flow, Vinyl, Lava) and have their first covering layers grown;
  until 2026-12-30 they showed black. `testAPulledSkinLeavesNoBlackBar` pulls the corpus.
- **`"aspectRatio": "art"` sizes a box without `contain` too** (Lucid's, Bleeding Edge's, Stretch's), by the
  cover's shape, or the artist picture's for an `image: "artist"` node; square until one is known.
- **A dial** (`PlexampDial`, measured in 5.1.0-beta.6): `detent` along a strip is in the skin's points, not the window's; a value
  moves by whole steps from where the drag began, and `dialTurn` by parts of one, one count for every dial, going on past `min`
  and `max`. The few points that make a press a drag turn nothing. A drag from a key on a dial turns the dial.
- **A press finds a node where its `scale` and `translate` draw it, its parents' too, but not where a `rotate` does**: a turned
  key is pressed on its box as it lies unturned. A `drag` follows the turn as well (`PlexampFrameSnapshot.placement`). `t.pos`
  is always the key's middle, where layout put it. A `dial` strip in a scaled box still steps by the skin's points.
- **`drag`** (`PlexampSkinMainView+Drag`): a press alone is held and let go, so `onRelease` runs for a click (Solitaire Amp plays by
  it) and `onDrag` doesn't. By `onRelease`, `drag.held` is false and `drag.id` 0; `d` keeps the place, `uv` and speed. A key on a
  `drag` node, or under one, keeps its press, and a drag from it moves nothing. What a node holds outside its box is no part of it.
- **`opens` counts a covered window coming back into view too**, beside hidden and minimized ones, and not another app
  coming to the front (measured in 5.1.0-beta.6; `PlexampSkinHost.noteVisibility`).
- **Lyrics** (`PlexampLyrics`, `PlexampSkinStage+Lyrics`, `PlexampSungText`), measured in 5.1.0-beta.6 with a song timed by the line:
  - Without timed lyrics `lyricsControl` is 2, `line` -1 and `lineAge` the song's position; `{line}` is the title, `{next}` the artist.
  - A list's `from` is next, as a queue's; 0 is the line being sung. One that leaves that line out begins at its own first line.
  - A list isn't clipped to its box, and PS2 Crystal Clock's lines run over its status text in Plexamp too.
  - The ready-made view is bold, holds its line 0.38 down, and fades: 1 for the line being sung, then 0.49, 0.36, 0.23, 0.10.
  - Scrolling one list scrolls every list of lyrics, and with the music paused it stays where it was left.
  - A line timed whole is one word to `eachWord` (`n` is 1), turned and sized as one block; a partly `lit` one is swept along each of its rows at once.
  - Not seen in Plexamp: a song timed by the word, for which the spec alone was followed.
- **The library's lists** (`PlexampLibraryList`, `PlexampSkinLibrary`), compared with 5.1.0-beta.6 wearing Wii Music Channel (`l38-lists.json`):
  - They hold what the library browser's source has (the user's choice), where Plexamp has the playing track's. Internet Radio and YouTube have none.
  - The playing album is found by its name and artist, so a local file finds its album on a server. `by` the artist means the album's, not a song's guest.
  - `similar` is the server's `/library/metadata/<album or artist>/nearest`, in its order whatever `sort` says: the album itself comes first. Only Plex has it; elsewhere `state` is 3.
  - Without a `sort` a library goes by title, an artist's albums newest first, an artist's songs by title and an album's in its order. Titles go by the
    server's `titleSort`, else without "The", "A" and "An", their numbers as numbers; `year` has those without one first (`probes/list-sorts.json`).
  - `{=item.year}` is 0 and `{item.year}` nothing for an album without one.
  - The whole library is fetched once per source, and again 2 s after the local one or Plex's last changed. A browsed list lays out the rows in view alone, all as tall as the first; its covers go as they leave it.
- **Artists, songs, genres, picks and screens** (`PlexampLibraryItem.swift`, `PlexampSkinLibrary+Places.swift`, `l38-places.json`), each step clicked in 5.1.0-beta.6:
  - Artists are made from the albums, so an artist with no album isn't there, and an artist's picture is an album's cover; Plex's are the
    server's own, pictures and all (`probes/artists.json`), with a cover for one without, where Plexamp shows nothing. Songs are
    fetched with the album or artist they are of, 200 or so; a library's are its first 200, or when browsed a Plex library's first 5,000 and 5,000 more as the listener comes within 500 of their end (`readOn`; a random order stays at those 5,000, and a folder's browsed list is all of them); `length` is
    the library's own total either way. Plex's artists come in the server's order.
  - Styles, moods and several genres an album are Plex's (`PlexServerClient+Tags`), each asked for its albums as it is picked. Another source has genres alone,
    one an album, and only Plex and the local library have a list of every song; the rest read `state` 3.
  - Another entry picked of a list already gone into takes the place of that pick and of all since. Back gives the words, the cover and the
    `by` `picked` lists of the one gone back to; past the last they stay as they were.
  - A list takes the last pick it can be of: an album picked leaves its artist's albums as they are. Before any pick its `state` is 0.
  - With a screen up every key outside it is dead, the player's too. One that `opens` on an entry is left in one step back; `unpick` stays on it.
  - Plexamp refuses a program that reads `.kind` of `lists.x[i]`; ours doesn't. That a screen comes evenly over its `seconds` is taken, not measured.
- **Shelves, rows across, scroll bars, two fingers** (`PlexampListView.swift`, `PlexampSkinStage+Library.swift`, `l38-moves.json`), measured in 5.1.0-beta.6 with a wheel:
  - A shelf moves an entry each `step` points. Let be, it goes to the nearest entry, unless `snap` is off. An up and down wheel does nothing on one that goes across.
  - With `inset` it runs from that entry to as many short of the last; `scroll` is 0 to 1 between those, and `page` its box over the whole list.
  - Of `count` entries half are either side of where it is, so a shelf at its start draws only the right half. `item.index` is 0 for a list's first row in view.
  - Of two places to scroll one list from, both showing, Plexamp uses the first's `step` and a swipe picks nothing; ours uses the one under the pointer. With one showing, as the spec has it, they agree.
  - **Plexamp draws a bar of its own over a browsed list** with more than shows, in window points at any scale: 7 wide at its right or 17 tall at its foot,
    white at 0.1 and its thumb at 0.3 more, the thumb no shorter than 17 (`PlexampRenderer.drawScrollBar`, `probes/scroll-bars.json`).
  - **A `drag` node with `axis: "x"`** is moved by a trackpad's sideways swipe, over a list too: the first event takes hold, then a skin point for each point
    scrolled, at any scale, until it has rested 0.15 s. A node without `axis` isn't (`probes/axis.json`). With the mouse over a list Plexamp never gives it the drag; ours
    does when it goes sideways, as ours follows a list with the mouse too.
  - A scroll bar pressed beside its thumb puts the thumb's middle there; gripped, the thumb keeps its place under the pointer.
  - A mouse drag moves no list in Plexamp on the desktop; ours follows it. `moving` stays 0 under Plexamp's wheel; ours is 1 until the list is let be.
  - Not measured: how long a shelf waits and how fast it goes to its entry, `stretch`, and a pinch's numbers, for which the spec alone was followed.
- **`album.*`, `artist.*`, `rateAlbum`, `rateArtist` and a `rating`'s `for`** (`PlexampSkinOwners`, `l38-proofs.json`): asked for once a track, and only for a skin that reads them.
  `artist.albums` is as many as the artist's list has; a rating is -1 unrated, and its stars then draw nothing in Plexamp, as ours. A key does nothing until the rating
  has been read, nor for a song of a server that isn't the connected one. Never press one in Plexamp: it writes to the library.
- **`playingFrom`** names a playlist or a station. An album's queue has no name or kind in Plexamp 5.1.0-beta.6 either (`probes/from-links.json`). `showPlayingFrom` and the
  name's link select the playlist in the library browser (`LibraryBrowserModel.reveal(_: QueuePlaylist)`); a station's name is plain. The link's number for a `glyphs` program, 7
  here, wasn't measured: only a playlist has one in Plexamp, and playing one there replaces the user's queue.
- **Plays** (`PlexampPlays`, `l41-inputs.json`): `lastPlayed` counts days by the calendar, so three hours ago can be 1, while `{item.lastPlayed}`
  says "3 hours ago"; 48 days are "2 months ago" and 330 "a year ago". Measured in 5.1.0-beta.6, with the same albums read alike in both.
  A local file's and album's plays are read from `play_events` (unskipped, by `track_url`), as playback records them; the queue reads a row once, and again when its song has ended (`playHasEnded`), a server's 5 s later.
  A server's track reads its own server's count (`PlexampPlays.read`); only Plex's says when.
- **`when: "beside"` is the listener's setting, `styleBeside` where the queue is**: Crossbar's queue stays below and it still wears its `beside` caption.
- **The window's round close button** is for a skin with no `close` key in any tree, `below` and the other orientation too; one a `when` hides still
  counts, and one in a part never used doesn't (`PlexampSkin.hasCloseKey`; six probes in 5.1.0-beta.6).
- **A `shuffle` or `repeat` button without children is 44 by 44 points**, whatever its `size`; a `width` or `height` in its style replaces that side.
  On, it has a dot under its icon (`shuffle`, `repeat`, `repeat-one`); seen on shuffle alone. Any other button without children and without an
  `icon` draws nothing in Plexamp, so Groen Scherm has no play key there; ours draws the action's own icon, on purpose (probes in 5.1.0-beta.6).
- **A text's `links`** (`PlexampTextLinks`, `PlexampRenderer+Links`): a `glyphs` program's `link` is the field's own number, not its place in the text:
  title 1, album 2, year 3, `{albumYear}`'s album 4 and year 5, artists from 6. The chip is as tall as the type, whatever the `lineHeight`. Plain words between two fields
  aren't dimmed. `{year}` stays plain here, as NullPlayer has no page of a year's albums, and `{artist}`
  is a link for each credited artist: those the server lists (Jellyfin, Emby, OpenSubsonic; `PlexampSkinTrackDetails.artists`), or the local library splits the tag into (`ArtistSplitter`),
  else one: Plex lists none, and has "A feat. B" as an artist of its own. Jellyfin's and Emby's `Track` names the first artist only, so a skin shows all of them, "A, B & C". Plexamp's `link` for the second artist wasn't measured; 6 here, as the first's.
- **A queue's row is swiped whether or not it holds a key.** What it uncovers is a pill 4 points inside the gap, `rgb(233, 91, 67)`; with `"swiped": "none"` the row's opacity is
  1 − 0.8 × the share it is pulled. Of two lists of the queue, Plexamp moves only the one pressed; ours moves both.
- **`stagger` counts across all the skin's repeats**: the playing entries of each list first, then the next of each. Entries whose pictures never came all start when `wait` is up.
- **A `glyphs` program does nothing in Plexamp in a skin with no `program`**; ours runs it.
- **Each `step` is from the line above where it ends up** (`PlexampBaselines`), needs no `lineHeight`, and no `baselineGrid` moves that text again, and `safe` adds the inset to the node's own padding, `paddingVertical` too.
- **A dotted name** (`player.playing`) is the plain input's slot, resolved as the program compiles (`PlexampCompiler.isPlayer`). `player.track.title` is refused, as in Plexamp.
- **A text that slides is laid out whole**, past its box (`PlexampSceneNode.measure`): cut to it, nothing was left to slide.
- **A field a `glyphs` or `eachWord` program sets for some letters or words only is 0 in the others**, a colour clear (`PlexampItemProgram.unset`).
  A letter's `scale` scales its share of the line too, from the baseline, and `rotate` turns it about where it stands there.
- **`minSize` takes the largest whole size that fits**, and a text of one line keeps the baseline and height of its full size.
- **A line is as tall as its face says, unrounded**: Inter at 21 is 25.4 points.
- **A key whose `…Control` is 2 leaves the layout**, unless it says `keepPlace` (`PlexampScene.shows`). One that is 1 is drawn at 0.35 and does nothing, unless it reads `disabled`; a list entry's is inert and looks as ever.
- **Text**, measured with `l35-fixes.json` and `probes/text-width.json`: its lines stand in the middle of its box, past both ends of one too short. The tracking after a line's last letter
  doesn't count, in the text's own width, in whether it fits or in where it is aligned. A line cut after a space keeps the space before "…".
- **A shadow falls apart from its node only where the node paints more than once** or is a `seek`, `shader`, `spectrum`, blended, or a `shuffle` or `repeat` key. A leaf that is
  one drawing (a fill alone, a stroke alone, a text, an icon) moves by `shadowX` and `shadowY` with its shadow, which then shows only round it. The spec doesn't say so (`PlexampRenderer.fallsWithShadow`). A press is still taken where layout put it.
- **A blended node and its shadow blend as one picture**, the node over the shadow.
- **A `stroke` is centred on the edge**, half of it outside the box.
- **A `knob`** takes 200 skin points of drag for its whole range, whatever its size. The first mouse move that makes it a drag isn't counted, however long: 80 window points take 0.47 in 20 moves, 0.25 in two and nothing in one. **Over a dial**, a wheel up is +1 whatever `reverse` says; sideways to the right is +1, or −1 with `reverse`.
- **A `shuffle` or `repeat` key that is off** is at 0.4 of its colour.
- **`tiltX` and `tiltY` on the desktop** fail even `abs(tiltX) <= 1.0` in 5.1.0-beta.6; ours are 0.
- **`similarTracks`, `relatedTracks`, `discoverTracks`** are the Related tab's lists, which a skin also reads as
  `relatedTracks.length` and `relatedTracks.1.length` (a row's). Only a Plex server fills them
  (`PlexampSkinLibrary+Related`). Measured in 5.1.0-beta.6 with `probes/related.json`: `similarTracks` is the first 12 of the
  track's `/nearest`, their `similarity` rounded up; `relatedTracks` is 10 songs by the playing artist, the most listened to first,
  every copy of a title, then 5 each by the first 4 artists of its `/similar` (Last.fm's tags, not the sound), one of each title.
  `discoverTracks` was empty there too, and always is here. What still differs is P88.

## What the corpus uses

Skins using each, of the 101 on 2026-12-29 (`harness.md` § *The corpus*, step 4, prints it afresh). Every skin has a
program; none uses `frame` statements.

| Node | Skins | Node | Skins | Node | Skins |
|---|---|---|---|---|---|
| `box`, `text`, `button` | 101 | `seek` | 85 | `post`, `seekprint` | 20, 19 |
| `art` | 99 | `volume` | 77 | `dial` | 13 |
| `shader` | 98 | `rating` | 60 | `spinner`, `spectrum` | 4, 3 |
| `repeat` | 94 | `particles` | 30 | `widget` | 1 |
| `path` | 88 | `feedback` | 26 | | |
| `icon` | 86 | | | | |

- **Sounds** of a key or a dial play through the Mac's sound effects (`PlexampSkinSounds`), unless **Skin Sounds** is off. Of the `widget` nodes only `rating` is drawn, the one the corpus uses.
- **Actions:** `next`, `prev`, `menu` 100, `toggle` 99, `play` 93, `signalPath` 85, `queue` 80, `cast` 78, `repeat` 73,
  `shuffle` 72, `close` 71, `speakers` 58, `rate` 26, the rest under 20. What each does here: `SKILL.md` § *What a key does here*.
- **Built-in fonts:** `inter` 49, `mono` 25, `serif` 12, `italic` 10, `pixel` 7, `heavy` 6, the rest under 5. 16 bundles
  bring `.ttf` or `.otf` files.
- **Icons:** `play` 68, `pause` 64 and `source` 52 lead; an `icon` may also be raw SVG path data.

## Feedback, warp and blur as drawn here

`PlexampRenderer+Effects.swift`. Each `feedback` node keeps its last frame (its result with its
children drawn over it) at its `density` in the renderer's `PlexampEffectsStore`, by tree node and
queue entry; a resize or a skin switch starts it afresh. `decay`, `zoom` (about the centre) and `spin`
(turns) are per frame at 60 fps on the skin's clock (`dt`), so a trail holds still while paused. A
`shader` gets it as `previous`, run `iterations` times, and waits for its own result: the live runtime's
frame-late result would build on the frame two back, two interleaved chains the window shows in turn
(Canon's score and waveform jittered so, paused too); a `warp` runs `item()` at each grid point on
the CPU and moves the frame by the grid, bilinearly, in an engine shader written in the skin language.
`blur` is a Gaussian of that many points' standard deviation over the node and its children, padded
three deviations, by Metal Performance Shaders on the shader runtime; `backdropBlur` blurs the drawing under the node
(its edges repeated) and draws it inside its shape. A turned node (`rotateX`/`rotateY`) is warped on the GPU too.
`persist` on a feedback node is read as nothing, and rightly: skins.md defines it for `particles` only (each particle's
`carry` kept across frames). `settle: 3` holds a feedback node's
last frame once 3 s have passed since anything it reads last changed (`PlexampRenderer+Settle.swift`).
