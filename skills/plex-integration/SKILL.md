---
name: plex-integration
description: Plex API endpoints, authentication, filtering, music radio, and video content. Use when working on Plex integration, library browsing, track queries, radio features, or video playback.
---

# Plex API for Music Radio & Playlists

This guide describes the Plex API endpoints used for querying tracks and building radio/playlist features in NullPlayer.

## Authentication

All requests require authentication headers:

```
X-Plex-Token: {token}
X-Plex-Client-Identifier: {unique-client-id}
X-Plex-Product: NullPlayer
X-Plex-Version: 1.0
X-Plex-Platform: macOS
X-Plex-Device: Mac
Accept: application/json
```

## Core Endpoints

### Library Sections

```
GET /library/sections
```

Returns all libraries. Music libraries have `type: "artist"`.

### Servers other than the current one

`PlexManager` keeps one current server. `PlexManager.workingClient(for:)` returns a client for
any server on the account, a friend's shared one (`owned` false) included. It tries local, then
remote, then relay connections and changes no state, and `connect(to:)` is built on it.
`client(for:)` is the one to call: the connected client for the current server, else a
`workingClient(for:)`. The Model Analysis Index (`../mcp-server/reference/model-analysis-index.md`)
and a restored queue (`StreamingTrackResolver.resolveQueue`, and `resolve` for a track of another
server being played) reach every server through it.

At launch `PlexManager.serverListTask` finishes once `servers` is set, and `serverRefreshTask` only
after the selected server has connected or failed to, 5 seconds or more for each address that does
not answer. Await the first to reach a server by ID, the second to use `serverClient`.

`PlexManager` keeps one listing and one connection in flight. `refreshServers()`, `connect(to:)` and
`connect(toServerID:)` join the one that is running. A connection to another server replaces it at once, without waiting
for addresses that do not answer: the older one sets nothing, and its callers wait for the newer. Each runs in a task of
its own, so cancelling a caller (a tab click, a second F5) does not cancel it. `connect(to:)` sets the server, its client
and its libraries together, after `/library/sections` has answered: until then the server is not connected, and a retry
connects again. A failure stays `.error`; `.disconnected` means nothing was tried. Unlinking, or linking again, drops
what is in flight.

The library browser restored on Plex is created before the server list arrives, so
`LibraryBrowserSource.restored()` keeps a linked account's saved server as the source, and the list says it is
loading. When the connection fails, `plexStateDidChange` shows the error and must not reload: a reload connects
again, which fails again, without end. Refresh (F5) is the retry; it lists the servers first when there are none.
On another source F5 does not, so the source menu then offers **Refresh Plex Servers**.
Local shown because a server or its login is missing is not saved over the saved source, and gives way when it is
back (`LibraryBrowserModel.standsInForSavedSource`). `.wmz` skins read the same `restored()`. A saved server
missing from a list that has others gives way to the first listed, which is saved.
Tests: `LibraryBrowserPlexLaunchTests`, which answer for plex.tv.

### Many tracks by rating key

`GET /library/metadata/<id>,<id>,…` answers 200 without the IDs the server does not have, and 404
when it has none of them (measured). `fetchTrackDetails(trackIDs:)` returns what is there, `[]` for
that 404. `PlexServerClient.fetchTracksInBatches(ids:fetch:)` asks for a long list 100 at a time, and
for a failed batch's tracks singly; one that times out is skipped, and two in a row end the pass. A
restored queue's pass also ends when the account is unlinked.

### Music Library Rule For Radio

Plex radio must target a music library section. `currentLibrary` can point at movies or shows because Plex browsing is cross-media, so radio code must not blindly reuse it.

Actual app behavior:

- Use `currentLibrary` only when `currentLibrary.isMusicLibrary == true`
- Otherwise fall back to the first available music library from `availableLibraries`
- If no music library exists, fail early and log that no music library is available

If a track-style Plex radio query is sent to a non-music section, Plex can return `200 OK` with an empty metadata list, which looks like a radio failure even though the query shape is valid.

### Query Items by Type

```
GET /library/sections/{libraryID}/all?type={typeID}
```

Type values:
| Type ID | Content |
|---------|---------|
| 8 | Artists |
| 9 | Albums |
| 10 | Tracks |
| 1 | Movies |
| 2 | TV Shows |

## Library Browser Artist Grouping

Plex can expose multiple artist records with the same display name but different `ratingKey` values. In the Library Browser, normal Plex artist browsing shows one visible row per normalized artist name while keeping every underlying Plex artist record reachable.

Current behavior, built once in `LibraryBrowserModel+Plex` for every browser view:

- Normalize artist names with trimmed whitespace, case-insensitive + diacritic-insensitive folding, and lowercasing (so e.g. "Motörhead" groups with "Motorhead"), then use `plex-artist-{normalizedName}` as the grouped display key.
- Pick the visible representative from the same-name group by highest `albumCount`.
- When expanding, playing, or queueing a grouped row, fan out across every artist record in the group and then deduplicate albums/tracks by stable metadata keys.
- Search mode intentionally treats the selected Plex artist as a single record instead of expanding all same-name records.
- A picture the user sets for an artist row (**Set Artist Image...**) is keyed by the server and the
  row's `ratingKey` — the representative's. If album counts change which record represents the
  group, the override stops applying until it is set again. See `local-library` § *Local Artwork*, **Picture overrides**.

Performance requirement: build group indexes once when artist/album counts are rebuilt. `buildArtistAlbumCounts()` should populate `plex.artistGroupsByName`, `plex.albumsByArtistGroupKey`, and `plex.albumCountsByArtistGroupKey` from `plex.artists` and `plex.albums` (`PlexBrowserCache`). Expanding a grouped artist row should first use `plex.albumsByArtistGroupKey[groupKey]` and avoid rescanning the full album cache on the main actor, because large same-name groups can otherwise beachball the UI.

### Browser lists load the whole library

The Albums tab sorts `cachedAlbums` client-side (`sortPlexAlbums`, by the tab's own sort), so every fill of a browser list cache must be the whole library, never one capped page. The Artists-tab load, the Albums, Movies and TV tab loads, and the `PlexManager` preload all use `fetchAllAlbums` / `fetchAllMovies` / `fetchAllShows`. Those page through `PlexServerClient.fetchAllPages` (1000 per request) until a short page. Shows page on the raw page size, because bonus-content filtering can shrink a full page. The Albums tab used to fetch 500: Plex returns albums in title order, so launching straight into Albums on "Recently Added" sorted only the first 500 alphabetically. Visiting Artists, which refilled the cache with everything, appeared to fix it. Movies and TV were cut off at 500.

## Library Search (`/hubs/search`)

`PlexServerClient.search(query:in:)` calls `GET /hubs/search?query={q}&sectionId={id}&limit=50`,
parsed by the pure `PlexHubSearch.parse(_:musicSectionID:)`. Measured on a server with several
music libraries:

- **`sectionId` is ignored.** Every hub returns hits from every section, so a 50-row album hub held
  31 hits from the current library and 19 copies from the others. Copies carry different
  `ratingKey`s (keys are section-scoped), so they cannot be deduped by key. `librarySectionID`,
  `sectionID` and `searchTypes=music` do not scope it either. `/library/sections/{id}/search?type=9` does, but
  for albums it matches titles only, never the artist.
- **Each hub is capped at `limit`**, ranked by relevance. `limit=1000` returns everything for a
  narrow query, but a broad one ("the") times out at ~30 s — at `limit=50` too.

So when the current library is a music library, artist/album/track hits are kept to that section
by their `librarySectionID` (decoded from the same object as the shared DTO, Int or String, absent
kept); movie/show/episode hits still come from every section, because Library Browser search is
cross-media. Music hits dedupe on `PlexIdentity` (NullPlayerCore) — artists by normalized name,
albums by `PlexAlbum.identityKey` (artist|title|year), tracks by `PlexTrack.identityKey` — the same
keys the Artists tab groups and dedupes with, so editions that share a title stay separate.

`PlexManager.search` stops there. `PlexManager.searchWithArtistAlbums`, which only the Search tabs
and `--search-albums` call, also merges in the albums of every matched artist record (same-name
duplicates included, first 10 records) through `SearchArtistAlbumMerge` and
`PlexManager.fetchAlbums(forArtist:)`, the Artists tab's own fetch with its section-filter fallback.
The search then lists the same albums as the artist's grouped row. Before this, an artist with 53
albums showed 31–34. Callers that use only the tracks (the WMP catalog, CLI playback, context-menu
fallbacks) call plain `search` and pay no fan-out.

To measure from the terminal: `--cli --source plex --list-albums --artist "<name>"` gives the
artist's album list (first exact-name record only); `--search-albums "<q>"` prints the search's
album hits (`cli` § *Search album hits*); plain `--search` prints the track hits only.

## Popular Tracks (Last.fm Integration)

Plex identifies "hit" tracks using the `ratingCount` field, which contains **global popularity data from Last.fm** - the number of unique listeners who have scrobbled the track worldwide.

**Example**: "Purple Haze" by Jimi Hendrix would have a high `ratingCount` (millions of scrobbles), while a deep cut might have significantly lower count or none.

## Radio API

### Sonically Similar Tracks (Primary Radio API)

```
GET /library/sections/{libraryID}/all?type=10&track.sonicallySimilar={trackID}&sort=random&limit=100
```

Returns tracks that are sonically similar to the seed track. Use `sort=random` for diverse results.

### Sonically Similar Artists

```
GET /library/sections/{libraryID}/all?type=8&artist.sonicallySimilar={artistID}&limit=15
```

### Sonically Similar Albums

```
GET /library/sections/{libraryID}/all?type=9&album.sonicallySimilar={albumID}&limit=10
```

### Only the Hits Radio

Plays only popular/hit tracks based on Last.fm scrobble data.

**Threshold**: 1,000,000+ scrobbles

**Sonic Version**:
```
GET /library/sections/{libID}/all?type=10&track.sonicallySimilar={trackID}&ratingCount>=1000000&sort=random&limit=100
```

**Non-Sonic Version**:
```
GET /library/sections/{libID}/all?type=10&ratingCount>=1000000&sort=random&limit=100
```

### Deep Cuts Radio

Plays lesser-known tracks.

**Threshold**: Under 1,000 scrobbles

**Sonic Version**:
```
GET /library/sections/{libID}/all?type=10&track.sonicallySimilar={trackID}&ratingCount<=999&sort=random&limit=100
```

**Non-Sonic Version**:
```
GET /library/sections/{libID}/all?type=10&ratingCount<=999&sort=random&limit=100
```

### Rating Radio (My Ratings)

Plays tracks based on user's personal star ratings:

| Station | Min Rating | Description |
|---------|------------|-------------|
| 5 Stars Radio | 10 (5★) | Only tracks rated exactly 5 stars |
| 4+ Stars Radio | 8 (4★+) | Highly rated tracks (4-5 stars) |
| 3+ Stars Radio | 6 (3★+) | Good tracks (3-5 stars) |
| 2+ Stars Radio | 4 (2★+) | Any track rated 2+ stars |
| All Rated Radio | 0.1 | Any track with a rating |

**Note**: Plex stores ratings on a 0-10 scale internally (10 = 5 stars).

**Sonic Version**:
```
GET /library/sections/{libID}/all?type=10&track.sonicallySimilar={trackID}&userRating>=8&sort=random&limit=100
```

**Non-Sonic Version**:
```
GET /library/sections/{libID}/all?type=10&userRating>=8&sort=random&limit=100
```

### URL Encoding Warning

**IMPORTANT**: Plex filter operators (`>=`, `<=`, `=`, `!=`) must NOT be URL-encoded.

- **WRONG**: `userRating%3E%3D=8` (URLQueryItem encodes `>=` as `%3E%3D`)
- **CORRECT**: `userRating>=8` (literal `>=` in the URL)

**Note**: Plex only supports `>=`, `<=`, `=`, `!=`. The `<` and `>` operators (without equals) are NOT supported and return HTTP 400. Use `<=` with value-1 instead of `<` (e.g., `ratingCount<=999` instead of `ratingCount<1000`).

When using Swift's `URLQueryItem`, build URLs manually for filter parameters:
```swift
// WRONG - URLQueryItem encodes >=
URLQueryItem(name: "userRating>=", value: "8")  // produces userRating%3E%3D=8

// CORRECT - manual URL construction
let urlString = "\(baseURL)/library/sections/\(id)/all?type=10&userRating>=8&..."
```

## Filter Parameters

### By Artist
```
?artist.id={artistID}
```

### By Genre
```
?genre={genreID}
```

### By Year/Decade
```
?year={year}
?year>=1980&year<=1989
```

### Sorting Options
```
?sort=random            # Random order (great for radio)
?sort=titleSort         # Alphabetical
?sort=lastViewedAt:desc # Recently played
?sort=addedAt:desc      # Recently added
?sort=year:desc         # By year
```

## Video Content (Movies & TV Shows)

### Fetching Movies

```
GET /library/sections/{libraryID}/all?type=1
```

### Fetching TV Shows

```
GET /library/sections/{libraryID}/all?type=2
```

### Multi-Version Movies

Movies may contain multiple media versions:

**Important**: The top-level `duration` field may point to bonus content, not the main movie. NullPlayer uses the **longest duration** from the `Media` array to identify primary content.

### External IDs (IMDB, TMDB, TVDB)

Movies, TV shows, and episodes include external service IDs in the `Guid` array:

```json
{
  "title": "The Matrix",
  "Guid": [
    {"id": "imdb://tt0133093"},
    {"id": "tmdb://603"},
    {"id": "tvdb://12345"}
  ]
}
```

| Service | URL Pattern |
|---------|-------------|
| IMDB | `https://www.imdb.com/title/{id}/` |
| TMDB | `https://www.themoviedb.org/movie/{id}` (movies) |
| TMDB | `https://www.themoviedb.org/tv/{id}` (TV shows) |
| TVDB | `https://www.thetvdb.com/series/{id}` |

NullPlayer uses these IDs to provide "View Online" context menu links.

## Setting User Ratings

```
PUT /:/rate?key={ratingKey}&identifier=com.plexapp.plugins.library&rating={rating}
```

| Parameter | Description |
|-----------|-------------|
| key | The item's ratingKey |
| identifier | Always `com.plexapp.plugins.library` |
| rating | 0-10 scale (2 per star), or -1 to clear |

**Rating Scale**:
- 2 = 1 star, 4 = 2 stars, 6 = 3 stars, 8 = 4 stars, 10 = 5 stars, -1 = Clear

## Building Streaming URLs

```
{baseURL}{Media.Part.key}?X-Plex-Token={token}
```

Example:
```
http://192.168.0.102:32400/library/parts/653835/1723508508/file.flac?X-Plex-Token=TOKEN
```

## Sonos Casting Metadata

Plex stream URLs can be extensionless or otherwise not reliable for format detection. When converting `PlexTrack` to `Track`, preserve Plex audio format metadata in `Track.contentType` using codec/container fields (`audioCodec`, `Media.container`, then `Part.container`). This keeps the existing Sonos compatibility path working for extensionless streams.

Important cases:
- `flac` -> `audio/flac`; extensionless 24/96 or 24/192 FLAC must be identified as FLAC so `CastManager.isSonosCompatible` applies the 48 kHz Sonos limit.
- `alac` -> `audio/mp4`, matching the shared cast content-type mapping used for Apple Lossless in MP4 containers.
- `PlexManager.track(from:client:)` is the one conversion: `convertToTrack` and `StreamingTrackResolver` both call it.

For lossless Plex tracks with nil `sampleRate`, `castCurrentTrack` and `castNewTrack` fetch the sample rate from Plex by rating key before making the final strict Sonos compatibility decision. That fetch must be triggered from URL extension or `Track.contentType`, because Plex stream URLs may not have `.flac` or `.wav` extensions.

## Playing on Another Plex Player

`PlexPlayerManager` plays music on another Plex player (Plexamp, Caldera) over Plex Companion, the
HTTP remote control those players serve on the LAN. `CastManager+PlexPlayer.swift` ties it to the cast
session and the engine, `PlexPlayerDiscovery` finds the players.

- **Discovery** is GDM: `M-SEARCH * HTTP/1.0` over UDP to port 32412, multicast and broadcast. A
  usable player answers with `playqueues-creation` among its `Protocol-Capabilities`. One that quits
  says nothing, so each search drops the players that did not answer it.
- **Playback** is `GET /player/playback/createPlayQueue` with the rating keys of the current song and
  up to 199 after it in one `server://` URI. The player fetches them with its own account: neither a
  stream URL nor the user's token leaves NullPlayer. Every request carries a rising `commandID`.
  Plexamp 5.0.2 ignores the `offset` to start at (Caldera honors it), so the first status that shows
  the song well before it is answered with one `seekTo`; sent any earlier, that is dropped too.
- **The player leads, the engine follows.** Unlike other cast devices it goes to the next song by
  itself. `poll()` reads `/player/timeline/poll` once a second and `PlexPlayerStatus.reading` decides
  what the answer means; on a move the engine advances, and casting the song the player is already on
  sends nothing. `castTrackEndIsPredicted` keeps the engine's own end-of-track timer out of it, unless
  an edit, shuffle or repeat has changed what comes next.
- **A song that is not on Plex** is passed over as `sonos-casting` § *A row the device cannot play is
  passed over* describes. `plexPlayerMetadata` takes the songs after it from the row, as `currentTrack`
  is still the song before until the player has the new one.
- **A song that could not be sent** shows a message (`CastError.songNotTaken`). Unlike on the other cast
  devices, it is not played on the Mac instead: the player is still on the queue it had, and both would be
  heard. The queue here goes back to the song the player is on. A player with nothing from here (after a
  stop, say) leaves the picked song selected, and Play sends it again.
- **A skip on the player to a song removed here** goes on to the next song of the player's queue that the
  playlist still has. When there is none, the player is stopped.
- **A stopped player reports no position**, so "finished" rests on NullPlayer's clock. After a sleep
  that clock is stale and a stop counts as someone else's, which pauses instead of starting a song.
- **A player taken over by another controller is left alone**: pause, stop and seek send nothing until
  Play or another track gives it a queue again. A song from outside the queue shows it, or another
  `playQueueID`. In a queue's first 10 s the player can still report the queue before: its id is passed
  over, and when it isn't known (a first cast, or Play after a stop) another id is no takeover yet.
- **A song the player never gets to** is given up after 10 s: NullPlayer shows the cast as paused, with
  a message, and sends the player nothing. One the player reports as buffering counts as started, however
  long that takes.
- **Plays** are reported to the server by the player. `PlexPlaybackReporter` stays silent, or each
  would count twice.
- **Quitting** leaves the player playing. Its `playQueueID` is saved, and `rejoinPlexPlayer()` takes
  the cast up again only while the player is still on that queue. That runs once the playlist is
  restored, so not with *Save State on Quit* off (`AppStateManager.isEnabled`). A player that does not answer is asked
  again at the next launch.
- **Live check**: `skills/cast-testing/scripts/cast-test.sh --plex <player>`.

## Requirements

- **Plex Pass** subscription (for sonic analysis)
- **Plex Media Server v1.24.0+** (64-bit)
- **Sonic analysis enabled** on the music library
- Tracks must be analyzed (check for `musicAnalysisVersion` attribute)

## Plex Radio History

Tracks played during Plex Radio sessions are recorded in a local SQLite database so they can be filtered out of future radio queues (preventing repeats) and viewed by the user.

### Storage

- **Database**: `~/Library/Application Support/NullPlayer/plex_radio_history.db`
- **Table**: `plex_radio_history`
- **Unique constraint**: `(plex_rating_key, plex_server_id)` — one record per track per server, upserted on each play (updates `played_at`)
- **Indexes**: `played_at` (for retention cutoff queries), `normalized_key` (for fallback matching)

### Deduplication / Normalized Key

Radio library rescans can change a track's `ratingKey`. To still suppress known tracks, a `normalized_key` (`"artist|title"` lowercased, trimmed) is stored alongside the rating key. `filterOutHistoryTracks` does a two-pass filter:
1. Match by `plexRatingKey` (exact)
2. Match by `normalized_key` (fuzzy fallback)

### Retention

Configurable via `PlexRadioHistoryInterval` enum:

| Value | Duration |
|-------|----------|
| `off` | Disabled (no filtering) |
| `twoWeeks` | 2 weeks |
| `oneMonth` | 1 month (default) |
| `threeMonths` | 3 months |
| `sixMonths` | 6 months |

Stored in `UserDefaults` key `plexRadioHistoryInterval`. When `off`, `filterOutHistoryTracks` returns the input unchanged.

### Recording

`PlexRadioHistory.shared.recordTrackPlayed(_:)` is called from `AudioEngine` when a Plex track finishes — at natural track completion and during gapless crossfade. Uses `track.plexServerId` (set by `PlexManager.convertToTrack`), falling back to `PlexManager.shared.currentServer?.id`.

### Filtering

`PlexRadioHistory.shared.filterOutHistoryTracks(_:)` is called inside `PlexManager` when building radio queues — after fetching tracks from the Plex API, before returning them to the engine.

### Context Menu (User UI)

Under Playback Options → **Radio History**:
- **Plex History Retention** submenu — sets `retentionInterval` (Off / 2 Weeks / 1 Month / 3 Months / 6 Months)
- **View Plex Radio History** — opens `http://127.0.0.1:8765/radio-history` in the default browser
- **Clear Plex Radio History** — confirmation dialog, then `clearHistory()`

### Web History Page

Served by `LocalMediaServer` on port 8765. Routes:
- `GET /radio-history` — returns HTML from `generateHistoryHTML()`
- `POST /radio-history/delete/:id` — removes a single entry by `rowid`

The page is a dark-themed sortable table (Track / Artist / Album / Track ID / Played). Each row has a **Remove** button that calls the delete endpoint via `fetch()`. No page reload needed.

## Key Source Files

| File | Purpose |
|------|---------|
| `Plex/PlexManager.swift` | Singleton managing connections, caching, track conversion |
| `Plex/PlexServerClient.swift` | HTTP client for Plex REST API |
| `Plex/PlexModels.swift` | Domain models (Server, Artist, Album, Track, etc.) |
| `Plex/PlexPlaybackReporter.swift` | "Now playing" timeline updates; the server counts a song's play from them (no scrobble) |
| `Plex/PlexVideoPlaybackReporter.swift` | Video scrobbling with periodic timeline updates |
| `Plex/PlexRadioHistory.swift` | SQLite-backed play history for Plex Radio — recording, filtering, web UI |

## Implementation Gotchas

### API Filter Operators — Build URLs Manually

`URLQueryItem` will URL-encode operators like `>=`, `<=` which breaks Plex filtering. Build URLs manually for filter params. Note: Plex only supports `>=`, `<=`, `=`, `!=` operators — **NOT `<` or `>`** (use `<=` with value-1 instead):

```swift
// WRONG - URLQueryItem encodes >= as %3E%3D, Plex ignores the filter:
URLQueryItem(name: "userRating>=", value: "8")

// WRONG - Plex doesn't support < operator (returns 400 Bad Request):
let url = "...&ratingCount<1000&..."

// CORRECT - manual URL with literal operators:
let url = "\(baseURL)/library/sections/\(id)/all?type=10&userRating>=8&..."

// CORRECT - use <= with threshold-1 instead of <:
let url = "...&ratingCount<=999&..."  // equivalent to <1000
```

### Smart playlists whose library was deleted

A smart playlist's `content` is `library://x/directory/<encoded /library/sections/N/all?…>`. It
stores the section **number**, so deleting and re-adding a library orphans every smart playlist
built over the old one: `/playlists/<id>/items` answers 500 and `/library/sections/N/all` 404.
`fetchPlaylistTracks` falls back to running the decoded filter when items 500s, and that fallback
maps the 404 to `PlexServerError.smartPlaylistLibraryMissing` ("recreate the playlist in Plex").
Nothing on the client can recover the old section, and the leftover `leafCount` is stale. Measured
2026-10-07 on NAS3-PLEX: five smart playlists pointing at removed section 3 all failed this way,
and their twins on section 9 load. The decoded `album.addedAt>>=-1mon` goes out as
`album.addedAt%3E%3E=-1mon` (Foundation escapes `>`) and still filters: 1,165 of 78,478 tracks,
the same as the literal form. Only an escaped `=` (`%3D`, the `URLQueryItem` case above) breaks it.

## References

- [Python PlexAPI](https://github.com/pkkid/python-plexapi)
- [Plex API Documentation](https://plexapi.dev/)
- [Plex Support - Sonic Analysis](https://support.plex.tv/articles/sonic-analysis-music/)


## Credential-safe logging

Use the shared URL and error-string helpers described in
[audio-system — Credential-safe logging](../audio-system/SKILL.md#credential-safe-logging).
Do not log raw authenticated URLs or credentials; pass response bodies
through the helper rather than omitting them.

Startup logs only "Connected to server" and "Library content preload complete", plus failures.
Don't log per request, per page or per step: the preload pages the whole library, so a per-page
line repeats dozens of times on every launch.
