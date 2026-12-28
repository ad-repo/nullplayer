---
name: mcp-server
description: NullPlayer's MCP server — lets an AI client (Claude, local models, any MCP host) drive the running app. Use when adding or changing an MCP tool, debugging a client that cannot connect, or wiring the server into a client. Covers the cheap-model design rules, the 15 tools, both transports, security, testing, and the Model Analysis Index (what the user owns, across every library).
---

# MCP Server

NullPlayer answers the Model Context Protocol so an AI client can play, search, route, skin and
arrange the **running app** — the same player the user sees, not a separate headless one (that is
`--cli`). Code: `Sources/NullPlayer/MCP/`.

It is built for **small, cheap models** (Haiku-class, local 7–8B): every design choice below trades
a little server code for fewer, simpler, more forgiving model calls. Measured on Haiku (2026-12-06,
ten everyday asks such as "play some courtney barnett", "skip this song", "switch to the All Your
Base 2 skin", "use the rock eq preset"): every ask was done in **one** NullPlayer tool call.

## Turning it on

- **nullPlayer ▸ MCP Server** in the app menu, and only there (not in the Playback menu since
  2026-12-12, which made it a duplicate): one checkbox (`ContextMenuBuilder.mcpServerItem`), stored as
  `mcpServerEnabled`. Off until switched on in a release build; **on in a debug build** until
  switched off (`MCPServer.isEnabledPreference`), so agents can drive any debug launch. The
  `option` tool never lists it, so a model cannot switch itself off.
- Launch argument `--mcp-server` starts it for that session only. The stdio bridge passes it.
- Port: `mcpServerPort` (default **8766**). Debug and release builds have separate defaults
  domains (`NullPlayer` / `com.nullplayer.app`), so each finds its own setting. The diagnostic
  scripts read the debug domain: for a release build, set `NULLPLAYER_MCP_DOMAIN=com.nullplayer.app`
  (or `NULLPLAYER_MCP_PORT`).

## Transports

| Transport | Endpoint | For |
|---|---|---|
| Streamable HTTP | `POST http://127.0.0.1:8766/mcp` | Clients that take a URL |
| stdio | `NullPlayer --mcp-stdio` | Clients that launch a command |

**HTTP** (`MCPServer`) is a FlyingFox listener bound to **127.0.0.1 only**. It is a separate listener
from `LocalMediaServer`, which binds every interface for cast devices. Each POST gets one JSON reply.
There is no SSE stream, which the spec allows. Other behaviour:

- A notification gets 202.
- `GET` gets 405.
- A request with a non-loopback `Origin` gets **403**: a web page could otherwise POST to localhost
  (DNS rebinding), and the spec requires the check.

**stdio** (`MCPStdioBridge`) is the same binary with no AppKit app. It handles each line like this:

1. Reads newline-delimited JSON-RPC from stdin and POSTs each line to the HTTP endpoint.
2. Prints each reply to stdout. A notification gets no reply.
3. If nothing answers and the app is **not running**, launches it once in the background with
   `--mcp-server` and retries for up to 20 s. It opens the `.app`, or, for a bare debug build, the
   executable. With that argument the app never activates (`main.swift`, `AppDelegate`) and starts
   **hidden** (`NSApp.hide`, again once restored windows are up): music plays with no window on
   screen, and the Dock icon brings every window back. Measured: 0 windows on screen through the
   first 9 s, the front app unchanged; first reply in ~5 s with five servers to connect.
4. If the app is running but the server is off, replies at once with a JSON-RPC error telling the
   user to turn on nullPlayer ▸ MCP Server. It never starts a second instance.

Client setup, per client (Claude Code and Desktop, OpenCode, Cursor, VS Code, Codex, Gemini CLI,
Zed, LM Studio) and a table of connection failures: [`reference/clients.md`](reference/clients.md).
For example, Claude Code:

```bash
claude mcp add nullplayer -- /Applications/NullPlayer.app/Contents/MacOS/NullPlayer --mcp-stdio
```

## The cheap-model rules

`MCPServerTests.testToolSurfaceStaysSmallFlatAndExplained` enforces rules 1, 2 and 3. Break them
only with a measured reason.

1. **At most 15 tools.** Small models pick worse from long lists. A new capability is usually a
   new `action` value or a new menu item, not a new tool.
2. **Flat schemas.** Parameters are only `string`, `number` or `boolean`, never objects or arrays,
   and at most one is required. A call with no arguments to a list or report tool lists or reports
   something. A setter such as `set_playback` with no settings returns an input error that names the
   settable parameters.
3. **Short descriptions, each ending in `Example: tool {…}`.** At most 160 characters. The example
   teaches the call shape better than prose.
4. **Forgiving input** (`MCPArgs`):
   - Wrong-but-obvious types: `"50"` is 50, `"on"`/`"yes"`/`"hide"` are booleans.
   - Choices ignore case and take synonyms (`skip` means next, `resume` means play).
   - Names are fuzzy (`MCPMatch`: diacritics, a leading "the", prefixes, all-words and edit distance),
     so "aphex twn" finds Aphex Twin and "equaliser" finds Equalizer. A misspelled *tool* name runs
     the closest tool.
5. **Errors are tool results, not protocol errors.** Each says what to do next: *"No artist "x". Did
   you mean: …"*, *"Pass action: play, pause, …"*. JSON-RPC errors are only for malformed messages.
6. **Replies are short text, not JSON**, and every state-changing tool ends with the status line, so
   the model never needs a follow-up `now_playing`:
   `▶ Courtney Barnett – A to B  0:12/1:59 · #6/23 · vol 10 · shuffle off · repeat off · → Kitchen`
7. **Numbered refs.** Every list prints `#N` rows, and `play`, `route`, `skin` and the other menu
   tools accept `ref: N` (or `name: "#N"`), so models never copy ids. The numbering is global
   across pages. `play` takes several at once — `ref: "1-5"`, `"1,3"`, `"all"`, or an array a
   model sends anyway — as one queue edit, so "play all of these" is one call, not one per row.
8. **Capped lists.** 10 rows by default and 50 at most, ending `… 132 more of 142 (offset=10, or
   limit up to 50)`. A track row carries its album, so "which albums have X" needs no second call.
9. **`instructions`** in `initialize` is a short cheat sheet of the shortest route to each
   common ask.
10. **Tools only.** No resources, prompts, sampling or change notifications: cheap models and most
    clients ignore them. Add one when a client needs it.

## Tools

| Tool | Does | Backed by |
|---|---|---|
| `now_playing` | Status line; album, source, format, kbps, kHz and stars; next 3 tracks | `AudioEngine`, `CastManager.activeSession`, `RadioManager`, `TrackRatingService.rating(for:)` |
| `transport` | play, pause, toggle, stop, next, previous | `AudioEngine` (which forwards to a cast itself) |
| `set_playback` | volume (0-100 or ±n), shuffle, repeat, speed, position (`90`, `1:30`, `+30`), `rating` 0-5 stars (0 clears), `sleep` (`30`, `1h`, `1:30`, `track`, `queue`, `off`) | engine properties, `seek`/`seekBy`, `TrackRatingService.setRating`, `SleepTimerManager` |
| `queue` | list, jump, remove, move, clear, shuffle, reverse (1-based rows); `save` a named playlist of the queue or of `ref` rows | engine queue API, `PlaylistSaver` |
| `effects` | EQ: preset (fuzzy), enabled, preamp. Sound effects: `effect` (echo, reverb, flanger, chorus, or `off`) with `on`, `mix`, `preset`, `delay`, `feedback`, `speed`, `depth`, `room`; a change switches the effect on unless `on:false`; every write, EQ or effect, ends with `statusLine()`; a preset is matched by its exact name, case aside, never fuzzy and never a `#N` row (the user's presets change), a blank `effect` is refused rather than read as an EQ call, `effect:"off"` takes no other setting, and a blank `effect`, `preset` or `room` is refused, never dropped; values clamp to the effect's range, and a setting the call names that its target does not take (an effect's setting the effect lacks, or `enabled`/`preamp` with an effect) is refused before anything changes. No arguments lists the EQ presets and every effect; `effect` alone lists its values and presets. Was `eq`, which still runs it (`MCPProtocol.renamed`) | `EQPreset.apply(to:)`, the engine's EQ setters; `SoundEffectsController` and the `SoundEffect.parameters` table (`MCPTools+Effects.swift`) |
| `search` | ranked artist, album, track, playlist and station hits over every connected source; `artist` narrows albums and tracks | `SourceQueries`, `RadioManager.searchStations` |
| `browse` | sources, artists, albums, tracks, playlists, genres, stations, libraries; `taste`, `top`, `recent`, `forgotten` (play history, `period`); `collection`, `unplayed` (`genre`, `decade`, `artist`), `missing` (`names`) from the Model Analysis Index | `SourceQueries`; `PlayHistoryStore` (`MCPTools+History.swift`); `AnalysisIndexStore` (`MCPTools+Index.swift`) |
| `play` | by `query` (best hit, or a URL or path) or `ref` (one row, a range, a list or `all`); mode now, next, queue or replace; shuffle; `to` sends it to a device, checked before playback starts, and a failure after it is reported as partial; `kind` movie/episode (with `show`) casts to the TV in `to`. `next` and `queue` only queue: they refuse `to`, stations and video | `CLISourceResolver.resolve` and `TrackVerb.perform` |
| `radio` | library, genre, decade, artist, album, track, hits, deep-cuts, rating, favorites | `CLISourceResolver` radio modes |
| `devices` | This Mac, outputs, cast devices; ✓ marks the current one | `AudioOutputManager`, `CastManager.discoveredDevices` |
| `route` | to an output or cast device by name or ref; `rooms` groups Sonos; "this mac" or an output ends a cast and resumes here from its position (`endCastResumingHere`; the teardown alone leaves playback stopped at 0:00). A `play` with `to` checks the device before it starts playback | `setOutputDevice`, `castCurrentTrack`, `CastManager.groupSonosRooms` |
| `window` | list, show or hide windows | **Windows menu** |
| `skin` | list or switch skins and families, next or previous | **Skins menu** |
| `visualization` | every visual choice for every window | **Visuals menu** |
| `option` | gapless, crossfade, and under `Effects ›` normalization, SRS, Sound Effects Off… (an effect's own row opens its window, a dialog the walk leaves out: `effects` shapes them) | **Options menu** |

Every menu tool takes `filter`: the rows whose path contains it, or `filter:"current"` for the ticked
rows on the live branch (`MCPMenu.Entry.isCurrent`). The Skins menu ticks the family on screen *and*
each family's remembered skin; at a menu's top level "current" follows only the ticked family, so
"what skin is this?" is one call (`Classic › A › Aj`). Deeper, a ticked submenu is not a branch
choice: the cube ticks the face in front, and all six faces stay current.

- A bare name is matched across families, first family first: `amp` picks AIMP's AMP, not Plexamp's
  Amp. Pick a Plexamp skin by its path, `skin {name:"Plexamp › A › amp"}`, or list the group first
  (`skin {filter:"Plexamp › A"}`) and pick its ref.
- `name:"random"` fires an unticked row among `filter`'s, drawn only from groups of 8+ choices (a
  family's or a face's skins, letter groups pooled), never a setting group like `cPro-Cube › Size`,
  nor a command listed beside skins (`Favorites › Remove …`).
- A filter or a missed name in one menu tool lists the other menu tools with matches
  (`MCPMenu.elsewhere`). "make a cpro cube with random skins" once went to `visualization` (Viz
  Cube) because nothing pointed at `skin`; with the hint, the family list in `skin`'s description and
  `random`, it is 11 calls on OpenCode's default model, down from 38.
- A cube face's title carries its skin ("Face 2: CPro_Fluke_2"), so a pick renames it and a path or
  ref taken before goes stale; `random` with `filter:"Face 2"` does not depend on the old title.

### Library tools reuse the CLI

**Recommendations.** The server does not recommend; the client model does, from its own knowledge,
given taste. The cheap route is one call: `browse {kind:"taste"}` returns five lines (lately, all
time, not played in 90 days, top genres, just played; ~200 tokens), and the instructions say to
`play {query}` straight away, since play names near matches when the library lacks a pick. The
first version had no `taste`: the model read top, forgotten and recent at 25 rows each, then
searched each pick, for 14 calls. For detail, `browse {kind:"top"}` (period week/month/year/all), `"recent"` and `"forgotten"`
(played before, nothing in 90 days) read the Stats window's `PlayHistoryStore`, which records every
source. Their rows are `MCPRefTarget.query`, found by name across connected sources when played, so
`play {ref:"1-3"}` works on them. Asked "what should I listen to tonight… haven't heard in a while",
OpenCode's default model read top, forgotten and recent, checked six picks with search and answered
in 65 s. Test fixture plays (Kevin MacLeod) count in the history like any other.
`browse` albums or tracks with an `artist` and no `source` uses the first connected source that has
the artist, local first.

### What the user owns: the Model Analysis Index

Taste says what the user likes; the **Model Analysis Index** says what they have, across every
enabled library on every source. It is part of serving MCP: `MCPServer.start` brings it up to date
in the background, and nullPlayer ▸ Model Analysis Index shows its status and has Sync Now and a
checkbox per library. A friend's shared Plex library is listed there unticked.

- `browse {kind:"collection"}` gives the counts plus the genre and decade spread, with how much of
  each was never played.
- `browse {kind:"unplayed"}` lists owned albums never played (`genre`, `decade`, `artist`).
- `browse {kind:"missing", names:"A, B, …"}` answers "what artists am I missing that I'd like" in
  one call: the model names candidates from taste, and the index says which are not owned. Haiku
  answered that ask in 2 calls.

How it is built, synced, queried and debugged, with measurements:
[`reference/model-analysis-index.md`](reference/model-analysis-index.md).

`search`, `browse`, `play` and `radio` add no source logic of their own:

- `SourceQueries` (`CLI/SourceQueries.swift`) is the data half of the CLI's `--list-*`/`--search*`
  queries. `CLIQueryHandler` prints from it, so both surfaces read the same rows from the same calls.
- `CLISourceResolver` resolves a `play` or `radio` target from a `CLIOptions`. Through it the tools
  get library selection, connectivity waits and every per-source quirk documented in `cli`.
- A server's search hub caps and trims its track rows (Plex returned 17 of 21 "Limelight"s), so
  `search` with `artist` adds that artist's own track list, filtered by title and deduped on the
  server's item id. The hub stays in: it finds the tracks filed under another album artist.
- `queue {action:"save"}` goes through `PlaylistSaver` (`App/PlaylistSaver.swift`): a playlist is
  created on the server the tracks came from (Plex `POST /playlists`, Subsonic `createPlaylist`,
  Jellyfin/Emby `POST /Playlists`), or written as `~/Music/NullPlayer Playlists/<name>.m3u` and
  added to the library when they are files. Mixed sources and radio streams are refused, and so is a
  server save where no track carries that server's id (nothing is posted). The reply counts the
  tracks actually saved. Saving to a server is a real write: test refusals in `MCPServerTests`, never
  against a live server.
- A `SourceQueryError` is worded per surface: `CLIQueryHandler.report` names flags, and
  `MCPTools.describe` names tool parameters.

### Menu tools follow the skin families for free

`window`, `skin`, `visualization` and `option` build the app's own menu (`ContextMenuBuilder`),
flatten it into `Group › Item` paths and fire the chosen item with `NSApp.sendAction`. Whatever a
family hides, disables or routes elsewhere is already decided by the menu, so these tools need no
per-family code. A new menu item reaches models with no change here.

`MCPMenu.entries` leaves out these items:
- Disabled items.
- Custom-view items (the Sonos room checkboxes).
- Items ending in `...`/`…`, which open a dialog for a person, unless the item picks a skin file
  (an Audion face is called `drop...`).
- The MCP Server item itself.

Two hooks on `MCPMenu.Source` keep tool-specific behaviour out of the shared menu code:
- **`settle`**, what a pick waits for before it answers (300 ms when not given). `skin` uses
  `MCPSkinLoad.settle`: a skin file that loads after the click (`.wal`, `.wmz`, Audion, Sonique,
  AIMP, Plexamp) is waited for until no load holds `SkinLoadingOverlay` and `WindowManager.hostedSkinIdentity`
  is the file picked, up to 60 s, then `Done: … ✓ (loaded)`; a timeout is an error naming what is on
  screen. It reads shared state only, so no family's load path changes. A family switch does not wait.
  Next/Previous Skin and Next/Previous Favorite are fired as the row they step to
  (`MCPSkinLoad.stepped`), so they wait and answer alike: `Done: Next Skin: Bento (loaded)`. With
  nothing to step to they are an error.
- **`all`**, the rows `name:"all"` sets at once with the toggle (`setAll`, each row fired at most
  once on a fresh menu). `window` uses the Windows-menu rows tagged `ContextMenuBuilder.windowToggleTag`
  except Main Window, so `window {name:"all", show:false}` never touches Window Shadows or UI Size.

## Adding or changing a tool

1. Find the owner. A new menu item needs nothing here. A new verb is usually an `action` value on an
   existing tool. A new source belongs in `SourceQueries` or `CLISourceResolver`, never in `MCP/`.
2. Tool bodies are `@MainActor` closures. Throw `MCPToolError("what to do next")` for anything the
   model can fix.
3. End a state change with `statusLine()`. Use `settle { }` when the change lands asynchronously
   (track start, skip).
4. Run `swift test --filter MCPServerTests`, then the live checks below.

## Testing

```bash
swift test --filter MCPServerTests      # protocol, rules lint, args, matching, refs, Origin check
skills/app-control/scripts/launch.sh Aj.wsz   # a debug build serves MCP by default
skills/mcp-server/scripts/mcp-smoke.sh  # live, read-only: protocol, guards, a reply from every list tool
skills/mcp-server/scripts/mcp-call.sh play '{"query":"kid a"}'   # one tool by hand
```

Cheap-model check: write a `--mcp-config` file pointing at the debug binary with `--mcp-stdio`, then
run `claude -p "<ask>" --model haiku --mcp-config <file> --strict-mcp-config --allowedTools mcp__nullplayer --output-format stream-json --verbose`
and count the `mcp__nullplayer__*` `tool_use` events. Claude Code's own `ToolSearch` load is not a
server call. The target is one call per everyday ask.

## Debugging a live defect

Follow `live-ui-testing`. For this subsystem:

1. Is it listening? Run `lsof -nP -iTCP:8766 -sTCP:LISTEN`, then `grep MCPServer /tmp/np.log`. The
   log shows `listening on 127.0.0.1:8766`, or `stopped: <reason>` when the port is taken.
2. Replay the exact call with `mcp-call.sh` and read the raw reply with `mcp-call.sh --method …`.
3. For a stdio client, pipe the client's lines through `NullPlayer --mcp-stdio` by hand. Its
   stderr carries the app's `NSLog` noise and never reaches stdout.
4. For a state question the reply cannot answer, use `skills/app-control/scripts/playback-snapshot.sh`.

## Known limits

- A cold first search, right after launch while the servers preload, takes ~18 s for an artist
  search across five sources (Rush, 741 Plex tracks). The HTTP listener allows 120 s, matching the
  stdio bridge; FlyingFox's 15 s default dropped it with an empty reply.
- An open Equalizer window follows `effects` because the engine's whole-EQ setters (preamp, on/off, a
  classic curve) post `.eqChangedOutsideEqualizer`; single-band drags do not post. Any new whole-EQ
  setter must post it too.
- One global ref list. Two clients talking at once overwrite each other's `#N`.
- A menu action that fails may raise its own modal alert (casting from a menu does), which holds the
  reply until the user dismisses it. `route` calls `CastManager` directly to avoid that.
- Not exposed: library rescans, station editing, play history. Each is one more `action` value
  when needed.
- A YouTube link is refused: the app plays YouTube only after `yt-dlp` downloads it
  (`youtube-source`). A stream URL or a file path (audio, video, playlist, `.cue`) plays.
- `play {kind:"movie"}` resolves through `CLISourceResolver`, which selects a Plex *video* library.
  Plex keeps one current library (and saves it), so `CLISourceResolver.resolve` puts the user's back
  after a video lookup, for the CLI as well; without that every later music search failed ("multiple
  music libraries"), even after a relaunch.
- `play` with mode replace is refused when none of the tracks' files exist: `loadTracks` leaves missing files
  out, and would put an empty queue in place of the one playing. Some missing still plays the rest.
- A local video file with `to` is cast as it is; it is not routed afterwards (a route would find no
  playing track and fail after the cast had started).
