---
name: plexamp-skin-guide
description: Plexamp skin family (.plexampskin bundles and skin.json, the Caldera skin format) — where the published spec is, what the corpus uses, the engine's path from file to screen and its threads, what each key does in NullPlayer, a symptom-to-file table, the corpus and the Plexamp-desktop oracle, and the backlog. Use before Plexamp skin work, when a Plexamp skin looks or behaves wrong, or when reading a skin.json.
---

# Plexamp skins

Read this before Plexamp skin work. The family pattern is `skin-subsystem-blueprint`; the locked
decisions are `docs/plexamp/phase-0-decision-record.md`; the backlog is `tasks/PLEXAMP_TASKS.md`.

**The rule for this family:** the format's owner publishes its spec for skin authors, and that spec,
the skins' own files and Plexamp's screen are the evidence. Never decompile, read or run Plexamp's or
the skins site's engine (`canvaskit.wasm`, the engine `skin-lint.mjs` fetches).

Plexamp desktop is the fixed reference: a diff against its captures is a defect, not unclassified
(`skin-subsystem-blueprint` § *A sweep diff is unclassified*).

| What | Where |
|---|---|
| the format, what the corpus uses, what was decoded | `reference/format.md` |
| corpus, census, probe flags, frame cost, the oracle | `reference/harness.md` |
| what the spec changed, the gaps against it, a new engine level | `plexamp-compatibility` |
| shapes: a skin out of its box, planes, meshes, clicks through a clear window | `reference/shapes.md` |
| engine: reaches no player and no window | `Sources/NullPlayer/PlexampSkin/` |
| window, player inputs, pointer, accessibility | `Sources/NullPlayer/Windows/PlexampSkin/` |

## From file to screen

1. **Load** (off the main thread, `PlexampSkinMainWindowController.loadSkin`): `PlexampSkinLoader` reads the file
   within the loading limits, a bundle straight into memory. `PlexampSkinExpansion` places `parts` and `styles`;
   `PlexampParser` and `PlexampCompiler` turn the program into closures over a `PlexampMachine`, which holds every
   variable. `PlexampPresentedSkin` adds the colours NullPlayer's other windows wear (`PlexampSkinPalette`: one frame
   drawn at 390×760; the ground is the player's body, the colour at its sides).
   They are worked out again for each cover and setting, taking only what the cover changes of the skin's own drawing.
2. **Inputs** (main thread, once a frame): `PlexampSkinHost.update` writes the player's state into the machine's
   inputs and returns a `PlexampSkinContent`: the words, the cover and the queue.
3. **Frame** (frame thread): `PlexampSkinStage.frame` shares the window between player and queue
   (`PlexampWindowLayout`), runs `main()`, lays the tree out with Yoga (`PlexampScene`) and paints it
   (`PlexampRenderer`, Core Graphics; shaders, wide blurs and 3D turns on Metal through `PlexampShaderRuntime`).
4. **Show** (main thread, next display tick): `PlexampSkinMainView.settle` puts the picture in the layer and keeps
   the frame's `PlexampFrameSnapshot`.

## Threads

- While a frame is drawn, the stage and its machine belong to the frame thread (`NullPlayer.PlexampFrames`). On the
  main thread, read `shown` (the last snapshot) and write through `change { stage in … }`. Never reach into the stage.
- Only a skin switch and a change of size wait for a frame, and a live resize's steps mostly don't (harness § *Frame cost*). A second of identical frames (`restFrames`, as the spec has it) puts the skin at rest, about 4 fps; whatever
  changes outside the skin must call `onContentChange` or `drawFrame` to be seen at once.
- That thread's stack is 512 KB and a skin's code is untrusted. Any new recursion or loop driven by a skin goes
  through `PlexampLimits`.
- Audio is analysed on the thread that posts it (`PlexampSkinAudio`, behind its lock); covers, ratings and track
  details are fetched in the background and redraw as they arrive.

## The queue and ratings

- A skin's queue is the playing track and 30 either side. Entries are named by their place in the whole playlist:
  `PlexampSkinContent.entry(at:)`, never `queue[i]`.
- It sits beside the player in a window at least as wide as tall, else below it, unless the skin says otherwise.
- A rating key steps only from `PlexampRatingState.known`. One still being read, or that couldn't be, does nothing:
  a step from a guess would overwrite the real rating. A failed read is retried after 60 s.

## What a key does here

`PlexampAction` reads a key's `action`; `PlexampSkinHost.perform` does it. A program calls some of the same through
`skin.…()` (`PlexampBuiltins.skinAction`).

| `action` | In NullPlayer |
|---|---|
| `toggle`, `prev`, `next`, `shuffle`, `repeat`, `mute` | the player's own; `repeat` is off or all |
| `nextAlbum` | **Shuffle ▸ Next Album**: skips the rest of the album; in a shuffle of songs, the next track |
| `play` | on a queue row, plays that row |
| `skipBack`, `skipForward` | 10 s back, 30 s on |
| `rate`, `rate:<n>` | one more star, cleared after five; sets n (0–10), or clears it when it is already n |
| `queue` | with a queue below, scrolls to it and back; beside, nothing; a skin that draws none toggles the Playlist Editor |
| `close`, and the round arrow drawn on a skin without one | opens or closes the library; the red traffic light minimizes |
| `menu` | the player's menu |
| `lyrics` | puts the lyrics up or away in every skin (`plexampLyricsOn`); hidden for a track with no timed ones. The words are the app's own (`skills/lyrics`), looked up only for a skin that reads them (`PlexampSkin.readsLyrics`) |
| `open`, `play`, `playNext`, `addToQueue`, `menu` on a library list's entry | `open` shows the album in the library browser; `play` replaces the queue; `playNext` and `addToQueue` enqueue its tracks; `menu` opens the album menu (`PlexampSkinLibrary.perform`) |
| `pick`, `back`, `unpick`, `show:<screen>`, `<key>:picked` | into an entry and back out, a library screen up, and the entry keys above for the picked one (`PlexampSkinLibrary+Places.swift`); Escape is `back` |
| `cast`, `speakers` | the output and cast menu; `speakers` shows only while there are Sonos rooms |
| `signalPath`, `eq` | Audio Analysis; the Equalizer |
| `endFormat` | the time's end as time left or whole length |
| `flip:`, `set:`, `cycle:` | the skin's own variable |
| `showArtist`, `showAlbum` | opens the library if it is closed, on the playing track's own source (the browser's saved source moves to it, as picking a source in the browser does), and selects its artist, or its album under the artist: the library's Go to Artist and Go to Album (`LibraryBrowserModel.reveal`) |
| `dj`, `room` | nothing: hidden through their `…Control` input |

## Symptom → where to look

| Symptom | Start at |
|---|---|
| a skin refuses to load | the alert's `PLX` code; the decision record § *Loading limits* |
| it loads but pictures, fonts or shaders are missing | the log's `PlexampSkin: '…' has problems:` |
| parts freeze or colours are wrong, and the log says `cut short` | `PlexampLimits`; harness § *The render sweep* (`operations=`) |
| a node has the wrong place or size | `PlexampYogaStyle`, `PlexampBaselines`; format § *How a skin is built* |
| the whole player has the wrong scale, or the queue the wrong side or width | `PlexampSkinMetrics`, `PlexampWindowLayout`; harness § *Measured from the oracle* |
| a program or expression has the wrong value | `PlexampBuiltins`, `PlexampOperators`; the input in `PlexampSkinHost` |
| a shader draws wrong or fails to compile | `PlexampShaderTranslator`; format § *Decoded* |
| text, font or an icon is wrong or missing | `PlexampText`, `PlexampTemplate`; `PlexampIcons` (fetched once, blank until then) |
| a click, drag or scroll does nothing | `PlexampSkinMainView.hit` and `+Pointer`; the table above |
| the queue is empty, stuck, or scrolls to the wrong row | `PlexampSkinStage.scrollColumn`, `PlexampSkinHost.loadedPositions` |
| a shader shows an earlier track's cover, or stale arrays | `PlexampShaderRuntime.Tag`: everything a run is made from has to be in it |
| a rating or cover is missing or late | `PlexampSkinHost.readRating`, `loadCover`; only the playing track's cover is looked up online |
| a track change animates when it shouldn't, or over black | `PlexampSkinHost`: `artId` (another picture, not another file), `artCurrent`, `queueMoves`, `queueStep` |
| the window stutters | harness § *Frame cost* |
| VoiceOver misses a control | `PlexampSkinMainView+Access` |
| in a shape only: a click lands beside its control or doesn't go through, or a menu opens in the wrong place | `reference/shapes.md` § *Rules* |

## Debugging a live defect

Read `skills/live-ui-testing` before diagnosing anything that only reproduces on screen, and
`winamp-modern-skin-guide/reference/harness.md` § *Debugging a live defect*, the reference
implementation of that workflow. This family adds the oracle: wear the same skin in Plexamp desktop
at the same window size and state, and compare its screenshot (`reference/harness.md`).
