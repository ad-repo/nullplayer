# Model Analysis Index

The Model Analysis Index lets an AI client answer questions about **what the user owns**, across
every library on every source. Examples:

- "What do I own but never play?"
- "What artists am I missing that I'd like?"
- "What's my collection like?"

It is part of having the MCP server on, not a mode of its own. The play history (`taste`, `top`,
`recent`, `forgotten`) says what the user likes. The index says what they have. Code:
`Sources/NullPlayer/AnalysisIndex/` and `MCP/MCPTools+Index.swift`.

## Why an index

A library is large: one music library on the reference NAS is about 1,000 artists, 6k albums and
79k tracks. Some users can reach many libraries, a friend's shared Plex included.

- **The live `search` cannot answer these questions.** It asks each server's search API, one
  query at a time. It cannot count, filter by genre and decade, or say what was never played.
- **The server managers' caches cannot answer them either.** They are in memory only, and they
  hold only the library currently selected (`cachedArtists`/`cachedAlbums` on each `*Manager`).

So the index stores every enabled library's tracks, movies and shows in one SQLite file. The model
never reads it whole. It gets a summary or a capped, filtered list of rows, so the size of the
model's input does not grow with the size of the collection.

It is **not RAG**. The data is already structured, and questions like "albums never played, jazz,
1970s" are SQL, not similarity search. Embeddings would only help "sounds like X" questions, which
tags and the servers' own radio already cover.

## Store: `analysis_index.db`

The file is `~/Library/Application Support/NullPlayer/analysis_index.db`, beside `library.db` but
never part of it. It holds nothing that cannot be fetched again, so deleting it is always safe: the
next sync rebuilds it. `library.db` is attached **read-only** as `hist`, so queries can join
`play_events`. `AnalysisIndexStore` (`AnalysisIndexStore.swift`) owns the file.

| Table | Holds |
|---|---|
| `libraries` | One row per library. `ref` = `source:serverID:libraryID`, plus `source`, `server_name`, `library_name`, `kind` (music, movie, show, video), `owned`, `enabled`, `item_count`, `last_synced_at` |
| `items` | One row per track, movie or show, keyed by `(library_ref, item_id)`. Tags, `year`, `duration`, `added_at`, `rating` (0-10), `play_count` (the server's own count, which includes plays from other apps), and four match keys: `title_key`, `artist_key`, `album_artist_key`, `album_key` |

**Match keys** (`AnalysisIndexStore.key`) let the same album on two servers, or a history row and
an indexed track, compare equal. A key ignores:

- case, accents and punctuation;
- a leading "The";
- bracketed suffixes such as "(Remastered 2011)" or "[Deluxe]".

Queries reach the same function as the SQL function `npkey()`, registered on the connection.

**Albums are the unit of every answer.** An album is the group `(album_artist_key, album_key)`
over the enabled libraries. It comes back as **one row however many libraries hold it**, with a
`sources` list, so a NAS served by four servers reads as one collection.

**An album belongs to every artist on its tracks.** Its track artists are kept as an
`album_artists` relation (one row per album and track-artist key), so a "Various Artists" compilation
is owned by each of its artists, and `ownedArtists`, the `artist` filter and history matching all use
that whole set. **Tracks are counted by disc and track number** (a track without a number by its
title key), so two tracks whose titles share a normalised key are still two tracks, and copies on two
servers count once.

**An album counts as played** when either of these is true:

- `play_events` has a music row with its album key and one of its track-artist keys;
- any of its tracks has a server play count above zero.

## Sync (`AnalysisIndexSync.swift`)

**When it runs:**

- When the MCP server starts (`MCPServer.start`), if the index is stale. Stale means more than a
  day old, or an enabled library has never synced.
- On Model Analysis Index ▸ Sync Now.
- When a library is ticked in that menu. The sync then fetches only that library, through
  `start(force:only:)`.

One sync runs at a time (`AnalysisIndexSync.running`). A Sync Now or a tick that arrives during a
run is queued and starts when the run ends, so a ticked library is never silently skipped.

**What it does:**

- **Registers every library first**, so it appears in the menu. Only **enabled** libraries are
  then fetched.
- **Decides each library's starting state** the first time it is seen, from ownership:
  - Plex: the server's `owned` flag. A friend's shared server is **off until ticked**.
  - Subsonic, Jellyfin and Emby: the user's own login, so their libraries start **on**.
- **Keeps the user's choice** once a library is ticked or unticked.
- **Replaces each library in full** (`replaceItems`). The write checks the library is still enabled
  inside its transaction, so a library unticked during its fetch is not refilled.
- **Lists the servers afresh each sync** for Plex, Subsonic, Jellyfin and Emby, so a library added or
  removed since connecting is picked up. A server counts as reached once its listing succeeds, even
  when it lists no supported library, so libraries it dropped are pruned; a failed listing keeps them.
- **Never does bulk work on the main thread.** The sync is `@MainActor` only for the managers'
  state. Fetching, mapping, keying and writing run in one detached task, because the `fetch`
  closure is `@Sendable` and so not main-actor bound. Dropping a vanished library (`prune`) and
  dropping an unticked library's rows (`AnalysisIndexSync.drop`) are detached too. A probe proved
  it: every mapped row logged `Thread.isMainThread` false. Any new bulk read, map or write keeps to
  this rule. The small main-thread reads (`libraries()`, `lastSynced()`) use a second, read-only
  connection: SQLite.swift holds a connection's serial queue for a whole transaction, so reading on
  the writer would wait out a bulk write.
- **History attaches when `library.db` appears.** On a fresh install the index can open before the
  library does; `hist` is attached before the next query, not only at open.
- **Unticking a library** switches it off at once, so the queries stop seeing it. Its rows are
  then deleted off the main thread, and a sync started afterwards waits for that delete.
- **Drops a library its server no longer lists** (`prune`). A server that could not be reached
  keeps its libraries as last synced.

**Per source:**

| Source | Libraries | Fetch |
|---|---|---|
| Local | `This Mac · Music`, `This Mac · Video` | `MediaLibraryStore.allTracks/allMovies/allEpisodes`. Episodes are folded into one row per show |
| Plex | Every server on the account (`PlexManager.servers`), each with all its sections | `PlexManager.client(for:)`: the current server reuses `serverClient`; any other gets one from `workingClient(for:)`, which tries local, then remote, then relay connections and changes no state; `connect(to:)` uses the same helper. Tracks come from paged `fetchTracks` (type 10), movies and shows from `fetchAllMovies` and `fetchAllShows` |
| Subsonic | Each music folder, or one "Music" library when the server has no folders | `fetchSongsPage`: `search3` with an empty query, `songOffset` and `musicFolderId` |
| Jellyfin, Emby | `musicLibraries` filtered to `CollectionType` music (or untyped), plus `videoLibraries` | `fetchSongsPage`: `/Users/{id}/Items` with Audio type, `EnableUserData` on (for play counts), and `Fields=Genres,DateCreated` (no MediaSources or Path). Videos come from `fetchMovies` and `fetchShows` |

**Shared libraries are fetched gently**: there is half a second between pages.

**Pitfall: the Live TV view.** Jellyfin's and Emby's `musicLibraries` list every view the user
has, Live TV and Movies included. A non-music view **ignores `parentId`** and returns every song on
the server. The first live sync filed 78,901 Emby songs under "Live TV". That is why the sync keeps
only views whose collection type is music, or untyped.

**Logging is major events only**, each line prefixed `AnalysisIndex:`:

- `sync started` (or `sync started for 1 library`);
- one line for each library or server that failed, saying why. Only the error's first line is
  kept: a Plex connection failure goes on to list every address it tried, which `PlexManager`
  already logs;
- one line for each library dropped because its server stopped listing it;
- a summary: `sync done in 14m22s: 23 libraries, 806121 items; 1 switched off, 1 failed`.

A library that synced fine logs nothing.

## Queries (`AnalysisIndexQuery.swift`)

Every query reads `temp.albums`, which has one row per album with `played`. Building it takes about
**1.6 s** for 900k indexed tracks. It is rebuilt only when what it is made from has changed, so a
later call takes **under 0.2 s**. The test for a change is a signature made of two parts:

- the `libraries` table's row count, newest sync time and enabled set;
- the newest `play_events` id.

`queryLock` keeps two calls from rebuilding it at once.

- `summary()`: the counts of enabled libraries, artists, albums, unplayed albums, tracks, movies
  and shows, plus the top 12 genres and every decade, each with how many albums are unplayed.
  - Genres are grouped by key, so "Hip-Hop" and "Hip Hop" are one genre.
  - Decades keep years from 1000 to next year, which drops tag junk such as 7470 or 9990.
- `unplayedAlbums(filter)`: unplayed albums, newest additions first, up to 500. The filter takes
  `genre` (a substring), `decade` and `artist` (by key).
- `ownedArtists(names)`: for each name, the owned artist it matches. A name matches by key, or a
  key that starts with it plus a space, so "tony williams" finds "The Tony Williams Lifetime". The
  match with the most albums wins.

## MCP surface

This adds no tool: it uses the existing `browse`, so the server stays at 15 tools.

| Call | Reply |
|---|---|
| `browse {kind:"collection"}` | Four lines: totals, genres, decades (each "albums (never played)"), and the next call to make |
| `browse {kind:"unplayed", genre, decade, artist}` | `#N Artist – Album · year · genre · n tracks (sources)` rows. Each row is `.query(album, kind:"album", artist:)`, so `play {ref}` finds it on any connected source |
| `browse {kind:"missing", names:"A, B, C"}` | `Missing: …` and `Owned: X (n albums, m never played)`. The model supplies the names from its own knowledge of the taste. The index only says which are not owned |
| `browse {kind:"taste"}` | Now ends with `Your collection: N albums, M never played` |

`decade` accepts "1970", "1970s", "70s" and "'70s". The kind synonyms `owned`, `overview`,
`never-played`, `unheard`, `not-owned` and `lacking` map onto these kinds.

The instructions name the two-call route for "what artists am I missing that I'd like":
`browse {kind:"taste"}`, then one `browse {kind:"missing", names:"…20+ artists…"}`.

**Measured on Haiku, 2026-12-07.** Asked "What artists is my library missing that I would like?",
it made **2 NullPlayer calls**: taste, then `missing` with 41 names. It answered with 12 missing
artists that fit the taste (Soft Machine, Weather Report, Neu!…), and pointed out that 15,330 of
the 17,130 owned albums had never been played.

## Menu

**Model Analysis Index** sits under **MCP Server** in Options and in the nullPlayer app menu
(`ContextMenuBuilder.analysisIndexItem`). It holds three things:

1. A status line: `Syncing…`, `Not synced yet`, or `N items · synced <time> ago`.
2. **Sync Now**, greyed out while a sync runs.
3. One checkbox per library, labelled `source · server · library`, with ` (shared)` on a friend's
   library.

The `option` tool can fire Sync Now and the checkboxes, as with any Options item.

## Measured (reference NAS, 2026-12-07)

- **Collection:** 23 libraries on 4 servers plus local. Each server serves the same NAS.
- **Plex servers on the account:** three. The user's own server synced. A friend's server
  (leftplex, one Music library) registered as shared and switched off. A third was unreachable and
  logged one `failed` line.
- **Totals:** 900k indexed tracks, which collapse to 173k distinct tracks and 17,130 albums.
- **File size:** `analysis_index.db` is 327 MB.
- **Full sync time:** 14m22s for 806k items. The first run, before the Jellyfin and Emby fixes,
  took about 17 minutes.
  - Plex: 25–90 s per library (164k tracks took 86 s).
  - Subsonic: 60–120 s per 79k tracks.
  - Jellyfin: 291 s per 79k tracks, down from 351 s once MediaSources was dropped.
  - Emby: 238 s per 79k tracks.

## Limits

- **Every sync replaces each library in full.** Updated-since cursors would make a resync cheap:
  Plex `updatedAt>`, Jellyfin and Emby `MinDateLastSaved`, and for Subsonic a diff against
  `getAlbumList2 type=newest`.
- **Plex server play counts are not read**: `PlexTrack` has no `viewCount`. Plex plays outside
  NullPlayer therefore do not mark an album played. The play history and the other servers' counts
  still do.
- **Subsonic, Jellyfin and Emby cover only the connected server.** Plex covers every server on the
  account.
- **History is linked by name**, because `play_events` stores names, not server item ids.
  Recording the item id at the playback reporters would make the link exact.

## Debugging a live defect

Follow `live-ui-testing`. For this subsystem:

1. `grep AnalysisIndex /tmp/np.log` shows the last sync's start, its failures and its summary.
2. Replay the call with `skills/mcp-server/scripts/mcp-call.sh browse '{"kind":"collection"}'`.
3. Read the file directly with
   `sqlite3 ~/Library/Application\ Support/NullPlayer/analysis_index.db "SELECT ref, enabled, item_count, datetime(last_synced_at,'unixepoch') FROM libraries"`.
   The `npkey()` function and `temp.albums` exist only inside the app, so a manual query compares
   the raw columns.
4. A wrong "never played" verdict is usually a name mismatch. Compare
   `AnalysisIndexStore.key(...)` of the history row's artist and album with the item's
   `album_artist_key`, `artist_key` and `album_key`.
