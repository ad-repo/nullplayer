# Local Library Skill

Reference for local media library: scanning, persistence, NAS responsiveness, and display-layer queries.

## Key Files

| Area | File |
|------|------|
| DB layer | `Data/Models/MediaLibraryStore.swift` |
| Library model (state, accessors, ratings, queries) | `Data/Models/MediaLibrary.swift` |
| Library value types (`LibraryTrack`, `LocalVideo`, `LocalPlaylist`, …) | `Data/Models/MediaLibraryModels.swift` |
| Scan (`importMedia`, the video probe) | `Data/Models/MediaLibrary+Scanning.swift` |
| Watch folders (add, remove, summaries, removal/orphan plans, scan commit and cleanup rules, the monitor's rescan) | `Data/Models/MediaLibrary+WatchFolders.swift` |
| Relocation and Find Missing Files | `Data/Models/MediaLibrary+MissingFiles.swift` |
| Backup and restore | `Data/Models/MediaLibrary+Backup.swift` |
| Local radio queues | `Data/Models/MediaLibrary+LocalRadio.swift` |
| Track model | `Data/Models/Track.swift` |
| File discovery | `Utilities/LocalFileDiscovery.swift` |
| Audio engine (NAS paths) | `Audio/AudioEngine+TrackLoading.swift`, `Audio/AudioEngine+TrackEnd.swift` |
| Waveform (cue-sheet) | `Waveform/BaseWaveformView.swift` |
| Play history (Data tab) | `Windows/ModernStats/PlayHistoryStore.swift`, `Windows/ModernStats/PlayHistoryAgent.swift`, `Windows/ModernStats/StatsContentView.swift` |

The `MediaLibrary+*.swift` files are extensions of one class, so its state is internal rather than
private. The media collections and path indexes (`tracks`, `movies`, `episodes`, `playlists`, their
`…ByPath` maps, scan signatures) are read and written only on `dataQueue`. `albumRatings` and
`artistRatings` are guarded by `ratingsQueue`, so a main-thread draw never waits on a scan. The scan
progress fields (`isScanning`, `scanProgress`) are main-thread only. `scanGeneration` is written on main by
the clear methods and read in the scan's background closures, so it sits behind its own
`OSAllocatedUnfairLock`. Only the files
that own the state touch it.

The History tab is intentionally a recent, display-filtered view: its query has a `LIMIT 200`, while
the default filter is the last 30 days and excludes skipped events. The **Download Play History**
button exports every row in `play_events` (including skipped entries) without those display limits.
Keep export queries separate from display queries so an export never silently inherits a UI cap or
active filter.

## Database Schema

**Library**: `MediaLibraryStore` (SQLite via the `SQLite.swift` package). Replaced legacy `library.json`.

**PRAGMA settings**
- `journal_mode=WAL` — readers and writers proceed concurrently; prevents main-thread SELECT from blocking background INSERT during import.
- `synchronous=NORMAL` — safe with WAL, reduces fsync overhead during bulk import.
- `busyTimeout = 5s` — prevents hard failure on background/main thread contention.

**Schema version** (`PRAGMA user_version`)
- v0 → v6: fresh install creates all tables, runs `migrateToV5` then `migrateToV6`.
- v1 → v2: migration adds `idx_tracks_artist_expr` expression index (see Indexes below).
- v2 → v3: migration adds `track_artists` table with `ON DELETE CASCADE` FK (see Tables below).
- v3 → v4: migration adds extended metadata columns (`composer`, `comment`, `grouping`, `bpm`, `musical_key`, `isrc`, `copyright`, `musicbrainz_recording_id`, `musicbrainz_release_id`, `discogs_*`, `artwork_url`) via `ALTER TABLE … ADD COLUMN`.
- v4 → v5: migration adds `play_events` table and indexes (see Tables below).
- v5 → v6: migration adds `content_type` column to `play_events` (TEXT, nullable); backfills `'radio'` for source=radio rows, `'music'` for everything else.
- v6 → v7: migration adds `output_device` column to `play_events` (TEXT, nullable). Records the active CoreAudio output device name, or the cast target name (Chromecast/Sonos/DLNA device) when a cast session is active. NULL for legacy rows. Supplied via `CastManager.currentPlaybackDeviceName` at call sites in `AudioEngine` and `VideoPlayerWindowController`.
- v7 → v8: migration adds `library_playlists` table (see Tables below) for on-disk `.m3u`/`.pls`/`.m3u8` files surfaced in the **Plists** tab. **Both paths required:** `migrateToV8` issues `CREATE TABLE IF NOT EXISTS` for existing DBs, and `createTablesIfNeeded` creates it on fresh installs — `createTablesIfNeeded` only runs at `user_version == 0`, so a fresh-path-only addition would leave every existing library without the table. The fresh path falls through the sequential `if currentVersion == N` blocks; each block now sets `currentVersion = N` so V8 is reached from both fresh (v0→…→8) and upgrade (v6/v7→8) paths.

### Tables

#### `library_tracks`
| Column | Type | Notes |
|--------|------|-------|
| `id` | TEXT PK | UUID string |
| `url` | TEXT UNIQUE | Absolute file path |
| `title` | TEXT | |
| `artist` | TEXT? | |
| `album` | TEXT? | |
| `album_artist` | TEXT? | |
| `genre` | TEXT? | |
| `year` | INT? | From AVFoundation's common creation date, else an MP3's ID3 `TDRC` (v2.4) or `TYER` (v2.3), which have no common key (`MediaLibrary.parseMetadata`, `MediaLibraryYearTests`) |
| `track_number` | INT? | |
| `disc_number` | INT? | |
| `duration` | REAL | Seconds |
| `bitrate` | INT? | kbps |
| `sample_rate` | INT? | Hz |
| `channels` | INT? | |
| `file_size` | INT | Bytes |
| `date_added` | REAL | Unix timestamp |
| `last_played` | REAL? | Unix timestamp |
| `play_count` | INT | Not nullable; defaults to 0 |
| `rating` | INT? | 0–10 scale |
| `scan_file_size` | INT? | Snapshot at last scan |
| `scan_mod_date` | REAL? | Snapshot at last scan |

**Indexes on `library_tracks`**
- `idx_tracks_artist (album_artist, artist)` — sort/filter by artist.
- `idx_tracks_artist_expr (coalesce(album_artist, artist, 'Unknown Artist'))` — expression index required for `artistNames` GROUP BY and `albumsForArtist`/`albumsForArtistsBatch` WHERE clauses. Without this, those queries do full table scans (caused minutes-long UI freezes on 60k-track libraries). **Must not be removed.**
- `idx_tracks_album (album)`, `idx_tracks_genre (genre)`, `idx_tracks_year (year)`.

#### `library_movies`
`id`, `url` (UNIQUE), `title`, `year`, `duration`, `file_size`, `date_added`, `scan_file_size`, `scan_mod_date`.

#### `library_episodes`
`id`, `url` (UNIQUE), `title`, `show_title`, `season_number`, `episode_number`, `duration`, `file_size`, `date_added`, `scan_file_size`, `scan_mod_date`.
Index: `idx_episodes_show (show_title, season_number)`.

A file is one kind of video. `upsertMovie`/`upsertEpisode` store the row and delete the file's row of the other kind in one transaction, so a movie-to-episode (or reverse) reclassification never leaves both durable. The scanner only drops the in-memory row.

#### `library_watch_folders`
`url` (PK), `added_at`.

#### `library_playlists` (added v8)
`id` (TEXT PK, UUID string), `url` (TEXT UNIQUE, the `.m3u`/`.pls`/`.m3u8` file path — the stable natural key), `title` (filename without extension), `file_size` (INT), `date_added` (REAL), `scan_file_size` (INT?), `scan_mod_date` (REAL?).
Index: `idx_playlists_title (title)`.
Stores only the playlist **file location** — track contents are NOT persisted; they are parsed lazily on expand in the browser. CRUD: `upsertPlaylists`, `allPlaylists`, `deletePlaylistsByPath`, `deleteAllPlaylists` (mirrors the track methods). `upsertPlaylistInternal` reuses an existing row's `id` when the `url` already exists (looks it up via `connection.pluck` — **not** `scalar`, which force-unwraps nil and crashes on no-match), so the PK and in-memory/expand state stay stable across rescans. All in-memory and UI state keys on the file **path**, never on `id`.

#### `library_album_ratings` / `library_artist_ratings`
`album_id`/`artist_id` (PK), `rating`.

#### `track_artists` (added v3)
| Column | Type | Notes |
|--------|------|-------|
| `track_url` | TEXT | FK → `library_tracks(url)` ON DELETE CASCADE |
| `artist_name` | TEXT | |
| `role` | TEXT | `'primary'`, `'featured'`, or `'album_artist'` |
PK: `(track_url, artist_name, role)`. Indexes: `idx_track_artists_name`, `idx_track_artists_url`.

#### `play_events` (added v5, extended v6)
| Column | Type | Notes |
|--------|------|-------|
| `id` | INTEGER PK | AUTOINCREMENT |
| `track_id` | TEXT? | Library UUID if local track |
| `track_url` | TEXT? | File path if local track |
| `event_title` | TEXT? | |
| `event_artist` | TEXT? | |
| `event_album` | TEXT? | |
| `event_genre` | TEXT? | |
| `played_at` | REAL | Unix timestamp, NOT NULL |
| `duration_listened` | REAL | Seconds, NOT NULL, default 0 |
| `source` | TEXT | `'local'`, `'plex'`, `'subsonic'`, `'jellyfin'`, `'emby'`, or `'radio'` |
| `skipped` | INTEGER | 0/1, NOT NULL, default 0 |
| `content_type` | TEXT? | Added v6. Values: `'music'`, `'movie'`, `'tv'`, `'radio'`, `'video'`. NULL treated as `'music'` in queries. Derived from `Track.playHistoryContentType`; video playback records from `VideoPlayerWindowController` set this explicitly via `beginPlaybackAnalyticsSession(contentType:)`. |
| `output_device` | TEXT? | Added v7. Name of active audio output device (CoreAudio) or cast target device. NULL for legacy rows. |
Indexes: `idx_play_events_played_at`, `idx_play_events_track_id`, `idx_play_events_source_time`.
Queried by `PlayHistoryStore` (in `Windows/ModernStats/`) to power the Library Browser's Data tab (`LibraryBrowserModel.history`).
The Model Analysis Index attaches `library.db` read-only and matches `play_events` to indexed
albums by name (`../mcp-server/reference/model-analysis-index.md`). Its own file,
`analysis_index.db`, is separate and never migrated with this one.

**`insertPlayEvent` signature** (in `MediaLibraryStore`): takes `contentType: String = "music"` and `outputDevice: String? = nil` as trailing parameters — both default so all existing callers work unchanged. Pass `track.playHistoryContentType` and `CastManager.currentPlaybackDeviceName` at call sites. Internet radio sessions pass `outputDevice` from `CastManager.currentPlaybackDeviceName` at the time the event is recorded.

### Key API Methods (MediaLibraryStore)

- **Paginated queries**: `artistNames(limit:offset:sort:)`, `albumSummaries(...)`, `tracksForAlbum(...)`, `searchTracks(...)`, `searchArtistNames(...)`, `searchAlbumSummaries(...)`
- **`searchAlbumSummaries` matches the artist it groups by** — `coalesce(nullif(album_artist, ''), artist)`, the same expression as its `album_id`. Matching `album_artist` alone dropped every album whose tracks carry only an `artist` tag.
- **Batch query**: `albumsForArtistsBatch(_:)` — fetches album summaries for a full page of artists in **one** SQL query (IN clause). Use this instead of per-artist `albumsForArtist(_:)` to avoid N×full-table-scan on the main thread.
- **Bulk insert**: `upsertTracks(_:)`, `upsertMovies(_:)`, `upsertEpisodes(_:)` — wrap rows in a transaction; call in 500-row batches during enrichment.
- **Alphabet index**: `artistLetterOffsets(sort:)`, `albumLetterOffsets(sort:)` — used by scroll jump-bar.
- **Signatures**: `allSignatures()` → `[String: FileScanSignature]` — loaded once at startup and diffed during incremental scan.

## Scan Pipeline

### Flow: `importMedia(...)` in `MediaLibrary+Scanning.swift`

1. **Discover** — `LocalFileDiscovery.discoverMedia` (recursive + shallow, one-pass resource-key reads).
2. **Diff**
   - Remove items inside scanned watch folders that are now missing.
   - Skip unchanged files: compare `(fileSize, contentModificationDate)` signature.
   - Queue changed/new files.
3. **Process**
   - Fast-track insertion: `makeFastTrack` / `Track.init(lightweightURL:)` — avoids eager AVFoundation reads during bulk enqueue.
   - Async metadata enrichment pool: bounded workers (`2` on non-local volumes, CPU-based on local).
   - `autoreleasepool` wraps `parseMetadata` per file to release AVAsset objects promptly.
   - Incremental 500-track SQLite flushes via `flushPendingMetadata()` rolling buffer — prevents unbounded memory accumulation on 60k+ libraries.
   - Video classification refresh after audio enrichment completes.
4. **Playlists** — when `includePlaylists: true`, `discovery.playlistFiles` are mapped to `LocalPlaylist` (incremental: unchanged `scan_file_size`/`scan_mod_date` skip rebuild), `upsertPlaylists`-ed, and mirrored into in-memory `playlists`/`playlistsByPath`. Their paths must also join `discoveredPaths`, and playlist deletion is gated on the **same `skipCleanup` flag** as tracks/movies/episodes — otherwise a transiently offline NAS (discovery returns nothing while rows remain) would wipe the Plists list. `existingCountInFolders` counts tracks/movies/episodes only; that still computes `skipCleanup` correctly, the playlist delete loop just has to honor it.

### Entry Points
`scanFolder`, `rescanWatchFolder`, `rescanWatchFolders`, `addTracks(urls:)` all route through `importMedia(...)`.

### Scan Signatures
`FileScanSignature` (`fileSize: Int64`, `contentModificationDate: Date`) — stored per path in SQLite (`scan_file_size`, `scan_mod_date`). Fast-track insertions do **not** persist a signature; signature is written only after enrichment completes.

### Progress Throttling
Emitted when delta >= 0.02 or >= 0.20s elapsed, plus forced boundary emits.

### UI Reload Debouncing
`LibraryBrowserModel+Notifications` debounces `MediaLibraryDidChange` reloads (0.30s work-item debounce) for every browser instance, and `LibraryBrowserModel+Local.loadLocalData()` is mode-aware, loading only the datasets the current tab needs.

## Missing Files: Relocation and Cleanup

A recorded path can stop resolving for two completely different reasons, and the library must never
confuse them. **`fileExists` cannot tell an unmounted NAS, a signed-out iCloud Drive or a renamed
parent from a deleted file**, so every path here refuses to guess.

**Relocation (non-destructive, never automatic).** For each watch root that is not a directory on
disk, `findRelocatedWatchFolders()` looks for a verified new home and **proposes** the move;
`applyRelocations(_:)` rewrites only the moves the user accepted. Both run behind the serial
`relocationQueue`. The only caller is **Library → Find Missing Files…**
(`MenuActions.findMissingFiles`), which shows each old → new path and defaults to **Leave As Is**.

**Never trigger relocation at launch or on volume mount.** An earlier version did, and it is the
bug that rule exists for: an unmounted NAS and a moved folder look identical from here, and a copy
of the NAS's music — a backup drive, a synced `~/Music` — passes the same 60% verification a genuine
move does. Launch usually runs before a network share has mounted, so an automatic probe re-pointed
the watch root at the copy and the NAS dropped out of the library for good. Only the user knows
which one is the library.

**Everything in Find Missing Files runs off the main thread.** The search stats `/Volumes`, every
shallow home directory and up to 40 recorded files per candidate, and the cleanup stats every row;
a `fileExists` against an unreachable network mount blocks for seconds apiece. The action hops to a
background queue for each step and back to main only for the dialogs, and ignores a second click
while a run is in progress.

- `MediaLibraryStore.relocatePathPrefix(from:to:)` is the rewrite: one transaction over
  `library_tracks`, `library_movies`, `library_episodes`, `library_playlists` **and
  `library_watch_folders`**. Missing the watch-folder row is the classic error — the next scan then
  runs against a directory that is no longer there and finds nothing. Rows keep their `id`, so play
  counts, ratings and `play_events` history survive; that is why this rewrites rather than deleting
  and rescanning. Uses `substr(url, 1, n)` anchoring, not `replace`/`LIKE`: `replace` would also
  rewrite a second occurrence of the prefix further along a path, and `%`/`_` are legal in filenames.
  Both the `file://…` and legacy plain-path spellings are rewritten.
- **`track_artists.track_url` has to move with the track.** It `REFERENCES library_tracks(url)` with
  no `ON UPDATE` action and foreign keys are enforced, so rewriting a track's url alone fails the
  constraint and rolls back the whole transaction — on every real library, since every scanned
  track has artist rows. The rewrite runs `PRAGMA defer_foreign_keys = ON` inside the transaction
  and rewrites `track_artists.track_url` alongside; that table takes no collision DELETE, because
  the destination track's DELETE already cascaded its artist rows away. A test on bare tracks with
  no artist rows cannot catch this — `MissingFilesTests.testRelocationCarriesArtistRowsAlong` sets
  an artist for that reason. `play_events` is keyed by `track_id` and needs no rewrite.
- **`substr` counts characters, so the anchor length must be `old.unicodeScalars.count`** — never
  `utf8.count`, and not `count` either. A byte length over a non-ASCII prefix overshoots, matches
  zero rows, and the caller's `guard rows > 0 else { continue }` swallows it: relocation appears to
  run and silently fixes nothing. `String.count` is wrong in the other direction — macOS hands back
  **NFD** paths, where SQLite counts a decomposed accent as two characters and Swift counts one
  grapheme. Only the plain-path spelling is exposed to this; the `file://…` one is percent-encoded
  ASCII. Verify a change here against a non-ASCII NFD prefix, not an ASCII one.
- **Every `url` column is UNIQUE** (PRIMARY KEY on `library_watch_folders`), so a row already at the
  destination would abort the whole five-table transaction — and the `catch` returns `[:]`, losing
  the tables that would have succeeded. That collision is not exotic: it is what the obvious user
  recovery produces — the library breaks, the user adds the new location as a watch folder, it
  scans, and now both spellings exist. Each spelling therefore runs a
  `DELETE … WHERE url IN (SELECT <destination> …)` before its `UPDATE`. **The stale row is the
  survivor, deliberately** — it carries the play counts, ratings and history a fresh scan has none
  of. A nested rewrite (either prefix a prefix of the other) is refused outright, because a row
  would be both a source and a collision target.
- `relocationCandidate(for:)` **verifies, never guesses.** Candidates come from `relocationSearchRoots`
  — a surviving ancestor, each `/Volumes` entry, `~/<name>` and one level under home — and each is
  checked by re-basing up to 40 recorded descendant paths onto it and requiring 60% to exist on disk.
  A name match alone is rejected: in the case this was written from, `~/music` exists and scores 0/2
  while `~/iCloud Drive (Archive)/music` scores 2/2.
- A root that is missing and cannot be placed is **left completely alone**.

**Cleanup (destructive, user-confirmed only).** Never call
`removeMissingItemsInWatchedFolders` directly — it is `private` for that reason. Two gated public
entry points, both reached through `forgetMissingFiles(dryRun:)`:

| Function | Covers | Gate |
|---|---|---|
| `forgetDeletedItemsInPresentWatchFolders` | rows inside a watch root | the root is present **and non-empty** (an empty mount point is what an unmounted share looks like); a moved root is not present at its recorded path, so its rows wait for the relocation the menu offers first |
| `forgetDeletedItemsOutsideWatchFolders` | `Add Files…` rows outside every root, which the other cannot see by construction | the file's **first surviving ancestor** is an ordinary mounted directory — reaching `/`, `/Volumes` or a `/Volumes/<name>` mount point means the volume is simply not mounted (an unclean eject leaves the mount point behind as an empty directory) |

`forgetMissingFiles(dryRun: true)` counts through the *same* gates that do the deleting, so a
confirmation count cannot drift from what is removed. Surfaced as **Library → Find Missing Files…**
(`MenuActions.findMissingFiles` in `App/ContextMenuBuilder.swift`): relocation is offered first and
defaults to **Leave As Is**, deletion is always confirmed and defaults to **Keep**. Like every other
destructive library action it backs up first (`pre_forget_missing_auto_backup`) and removes nothing
if the backup fails — the rows carry play counts and ratings a rescan cannot recover.

**Both cleanups stat outside `dataQueue`.** `forgetRows(dryRun:where:)` snapshots the rows' URLs
under the lock, runs the predicate without it, and takes the lock again only to drop the rows it
chose. Running `fileExists` under `dataQueue.sync` — as the original loop did — holds every reader
of the library, the main thread included, for the whole pass on a slow network volume.

**Parsing a stored URL.** `MediaLibraryStore.urlFromStoredString` tests `hasPrefix("/")` *before*
`URL(string:)`, and requires a non-nil `scheme` from the latter. On current Foundation
`URL(string:)` accepts a bare path and returns a **schemeless, non-file** URL instead of nil, which
silently disabled the legacy plain-path repair branch. The same defect hit every playlist loader —
see `Playlist.resolveEntry`. A playlist entry's backslashes are read as path separators there, since Windows players write
relative entries as `sub\track.m4a`, unless the literal path (with its `\`) exists; a "Not found" notice names the entry's resolved path.

## LocalFileDiscovery Utility

`Utilities/LocalFileDiscovery.swift` — shared for all local file/folder discovery, drag-and-drop, and library scanning.

- `isSupportedAudioFile(_:)`, `isSupportedVideoFile(_:)`, `isSupportedPlaylistFile(_:)`, `hasSupportedDropContent(...)`
- `discoverMediaURLsAsync(...)` — background discovery, sorted callback on main thread.
- `discoverMedia(...)` / `discoverMediaStreaming(...)` — synchronous, used inside scan workers.

`Utilities/PlaylistDrop.swift` — what a drop on a playing window stands for, shared by the classic
and Modern main and playlist windows through one call on the main thread, `gather(_:deliver:) -> Bool`:
false for a drop with nothing playable; true when it was taken, which does not promise tracks (an empty
folder delivers none, an empty cue sheet nothing at all). It delivers the tracks it names (cue sheets
and sibling cues expanded, each sheet once, read on the main thread), then the media found in its
folders, searched off it. What a window does with the tracks (append and play, replace the queue)
stays its own.
- Deduplication by normalized path; one-pass `isRegularFile`, `fileSize`, `contentModificationDate` resource-key reads.
- **A symbolic link to a file is not imported, by decision.** Its own resource values say it is not a regular file, so
  every scan and the watcher skip it. A linked *folder* as the watch root is followed (`WatchFolderMonitor.realPath`).
- `includePlaylists: Bool = false` (on both `discoverMedia` and `discoverMediaStreaming`) — when true, `.m3u`/`.pls`/`.m3u8` files are collected into `LocalFileDiscoveryResult.playlistFiles`. Only the library scan (`importMedia`) passes `true`. Playlists are a **third** classification: the early `guard isAudio || isVideo || isPlaylist` includes them, but they do **not** flow through the audio batch flush (`onAudioBatch`) and are **not** in the `allURLs` computed property (callers treat `allURLs` as importable audio/video — a `.m3u` must never be imported as a track).

## Local Artwork

`Utilities/LocalArtwork.swift` is the one resolver for a local file's cover, the local
counterpart of `Track.serverArtworkURL`. Every view that draws local art calls it — the library
browser rows and background, playlist row thumbnails, the Original playlist and main window, Now
Playing (and so the Art window and `.wal` `<AlbumArt>`), WMP and the CLI. Never read
`commonKeyArtwork` anywhere else: the nine copies it replaced disagreed on which metadata formats
they read.

- `image(for: url)` — the file's embedded art (common, ID3 and iTunes metadata), else its album's,
  else a `cover` / `folder` / `front` / `album` `.jpg`/`.jpeg`/`.png` in its folder.
- Every request `LibraryArtwork` makes (iTunes, TMDb, Deezer, server art) goes through its `fetch`, which makes none in a
  `--ui-testing` launch (`AppDelegate.networkAllowed`). The TMDb poster query is built from `URLQueryItem`s
  (`tmdbMovieSearchURL`), so "&" stays inside a title.
- `image(forAlbum: albumId)` — the first of `tracksForAlbum` with embedded art, else a folder image
  beside any of them, skipping tracks with no album tag: those share one key per album artist, so
  one file's art would show on every untagged file and the "Unknown Album" tile (#1033).
- `image(forFolder: url)` — a folder in the Folders tab (#1259): its own cover (its first scanned file's embedded art,
  else a cover image in it, often the artist's photo), else that of the first folder below it that has one, in the tab's
  order (`LocalFolderTree.inFinderOrder`, a folder before the folders in it). The folders are those on the way to a
  scanned file, so an album whose tracks are all in disc folders still lends its cover to its artist. Only when none
  has a picture are the albums of their first files asked (`image(forAlbum:)`), which may have one in a folder
  elsewhere. **The folder's image comes before the album's**: a compilation filed by artist is one album key over many
  folders, and `image(forAlbum:)` returns any one of their covers. At most 40 folders are tried, and so at most 40
  albums asked; an album's own lookup has no limit, here as anywhere. Folders whose names differ in case or diacritics
  only ("Bjork", "Björk") are tried in the order of their spelling, as the tab lists them: `inFinderOrder` breaks the
  tie for both, since the lookup's names come out of a set, in a new order each launch. The files come from
  `MediaLibraryStore.trackURLs(underFolderPaths:)`, a range over the `url` index, never a walk of the disk; it takes
  the folder's `watchFolderForms`, which the caller resolves once.
- **A stored `url` spells ";" two ways.** A URL from a directory listing (a scan's `FileManager.enumerator`) has it as
  `%3B`; one built with `URL(fileURLWithPath:)` leaves it bare. It is the only printable ASCII character they differ
  on. A prefix match on `url` must try both (`MediaLibraryStore.storedPrefixes(ofDirectory:)`), or "Brahms; Schumann"
  has no tracks.
- `imageOrWeb(for: track)` — `image(for:)`, else a video's film poster, else `LibraryArtwork.web`
  (iTunes Search). Only the library background and Now Playing (so the Art window, Control Center
  and `.wal` `<AlbumArt>`) and a Plexamp skin's playing track use it; every other view stays offline.
  `image(forArtist:)` walks `albumsForArtist` — never a text search, which matched "Yes" to "Yesterday".
- **Picture overrides** cover artists (local and every server's), YouTube channels and radio
  stations. The row menu's **Set … Image...** / **Find … Image Online** (not for a station: the
  search is for artists) / **Remove … Image Override** — "…" is Artist, Channel or Station —
  live in `LibraryBrowserActions+PictureOverrides.swift` and go through
  `Utilities/PictureOverrides.swift`: one file per row in
  `Application Support/NullPlayer/PictureOverrides/`, named by the SHA-256 of its id
  (`ItemType.pictureOverrideSubject`) — `"local:<artist name>"`;
  `"<plex|subsonic|jellyfin|emby>:<serverId>:<artistId>"`, so each server's artist has its own;
  `"youtube:<channelId>"`; or `"radio:<stationURL>"`, the key radio ratings use. Nothing is written
  to a source. `LibraryBrowserArt.pictureOverride` is checked first by all three of its resolvers
  (`rowThumbnailSource`, `itemArtwork`, `selectionArtwork`), since radio and YouTube rows skip
  `itemArtwork`. Its cache key (`PictureOverrides.cacheKey`) carries the set time, so the memory and
  on-disk row-thumbnail caches — neither has an invalidation call — miss on a change. A set or
  removal emits `Change.pictureOverride`: the list rebuilds Flow / Tiles and `LibraryBrowserArt`
  reloads the selected artwork (`selectionArtworkChanged`, which clears the background when the
  row has no art of its own; a plain selection keeps it).
  Reading, decoding and writing a picture run off the main thread (`PictureOverrides.set` is
  async; the loader reads in `Task.detached`). Writes to one id are queued in `PictureOverrides`
  and publish their version in call order, so a superseded save cannot land after a Remove. A
  removal of an absent file succeeds; any other delete error keeps the version and warns. The
  lookup or save is one `pictureOverrideTask` on `LibraryBrowserActions`, replaced by a newer one
  and cancelled by `cancelAll` when the browser is torn down (a UI reload) — not when its window is
  merely hidden, which keeps the browser alive, so a hidden browser's lookup still ends in its
  dialog. Every set, online save or removal that fails shows a warning.
- **The online lookup** is `LibraryArtwork.webArtistImages` — Deezer's keyless artist search,
  returning (the first six, in Deezer's search order) every result whose name matches with case, accents
  and punctuation folded (`artistMatchKey`: "Easy Star All Stars" is Deezer's "Easy Star
  All-Stars"). Names repeat (Deezer has six "Rush", five "Om"), so `ArtistImagePicker` shows each
  match as a tile with its album and fan counts, and nothing is saved until **Use Image**. Deezer's
  image server sends a grey silhouette for an artist with no photo — under the empty hash
  (`/artist//`) **and under real-looking hashes** ("As The Sun Sets" is `8cf7dde6…`), so a URL check
  cannot catch it; each download is compared byte for byte with the same-size silhouette (the
  picture URL with its hash emptied) and dropped. Saving it replaced the album cover with a blank
  figure. The silhouette itself must come back as an HTTP 200 image; if it does not, the lookup
  returns nothing rather than offering unfiltered pictures.
- `embeddedImage(in:)` / `embeddedImages(in:)` — the file's own pictures only, for the tag editor
  (which must not show a sibling's art as the file's), the Art window's double-click cycling and
  YouTube downloads.
- A file's album comes from `MediaLibraryStore.albumId(containing:)`, which owns the
  `"albumArtist|album"` key; a file the library has not scanned skips straight to its folder.
- Results, misses included, are cached per file and per album and dropped on every
  `MediaLibrary.libraryDidChangeNotification`, so art added through Edit Tags or found by a scan
  shows without a relaunch. A `cover.jpg` dropped in from Finder shows after the next scan. A lookup that was
  running when the notification came is not cached: it may have read the library as it was before.
- The browser keeps its own copy in `LibraryArtwork.cache` (`LibraryArtwork.cached`) under
  `local:` / `local-album:` / `local-artist:` / `local-folder:` keys, which Flow / Tiles read synchronously.
- `LibraryRowThumbnails` asks once per session for a row that had no art, but again after every library change for a
  source with `retriesOnLibraryChange`, which `LibraryBrowserArt.rowThumbnailSource` sets for folder rows only: the
  Folders tab lists a new watch folder before its scan has added a file. A load the change overtook is asked again too.

## Video import

Dropping a video on the main window or playlist plays it (`video-playback` § *Entry points*), as
does `Track`'s media-type detection (`video-playback` § *Key files*). Importing one into the library
goes through the Library Browser:

- `LibraryBrowserActions.addDroppedItems` handles a drop on either browser view, and `addFiles()`
  (`+ADD ▸ Add Files…`) hands its picks to it too. It routes audio to `MediaLibrary.addTracks(...)`,
  video to `MediaLibrary.addVideoFiles(...)`, and playlist files to `importPlaylistFiles`
  (`LibraryBrowserActions+Radio.swift`, also behind the Radio tab's Import Playlist File…). That
  reads each file once off the main actor through `PlaylistFileClassifier`
  (`LibraryBrowserPlaylistFiles.swift`), then on main adds the streams as stations and hands the
  files with entries but no stream to `MediaLibrary.addPlaylistFiles(...)` (an `importMedia` of the
  files, so the Plists row is the scan's) and `model.showLocalPlaylists()`; an empty file is
  skipped with a log line. A playlist added outside a watch folder survives rescans, which only
  clean inside the folders they scan. A file that is not UTF-8 is read as Windows-1252 (`Playlist.text(of:)`, which every playlist reader uses, the radio URL import and station resolution included); a file that cannot be read at all is named in a warning, and a play or Plists expand of one says so in the marquee. Each view still overrides `draggingEntered`, and both
  must allow video (`includeVideo: true`).
- After `MediaLibrary.addVideoFiles`, from a drop or from `addVideoFiles()` (the `+ADD` menu),
  call `model.showLocalMovies()` to switch to local → Movies and reload, or the import succeeds
  but stays hidden on whatever tab is showing. The `NSOpenPanel` allowed types are
  built from `AudioFileValidator.supportedVideoExtensions` so `.mkv`/`.avi`/`.webm`/`.ts` aren't
  greyed out.

## NAS Responsiveness

All local `AVAudioFile(forReading:)` calls are async on `deferredIOQueue` (background serial queue in `AudioEngine`).

### Deferred Paths (all covered)
| Trigger | Function |
|---------|----------|
| Direct click (`playTrack`) | `loadLocalTrackForImmediatePlayback(_:at:)` |
| Auto-advance (`trackDidFinish`) | `advanceToLocalTrackAsync` → `loadLocalTrackForImmediatePlayback` |
| Sweet Fades (`startLocalCrossfade`) | inline `deferredIOQueue.async` with `crossfadeFileLoadToken` |
| Gapless pre-schedule | `scheduleNextTrackForGapless` — `deferredIOQueue.async` |

### Token-guard Pattern
Each async open carries a load token (`deferredLocalTrackLoadToken` or `crossfadeFileLoadToken`). Stale completions are dropped unless token + index + track ID still match at callback time.

### Helpers
- `prepareForLocalTrackLoad` / `commitLoadedLocalTrack` / `handleLocalTrackLoadFailure` — shared setup/commit/failure.
- Cue-sheet parsing is async/cancellable (`cueLoadTask`) in `BaseWaveformView`.

### NAS Playback Temp Copies

For non-local file volumes, direct local playback (`loadLocalTrackForImmediatePlayback`) and gapless pre-scheduling (`scheduleNextTrackForGapless`) stage the audio file into the system temp directory before scheduling it. This avoids `AVAudioPlayerNode` render/pre-fetch reads going back to SMB/NFS during playback or seek. The copy policy is disk-space based, not file-size capped: copy when the temp volume can hold the file while keeping a 1 GiB reserve; otherwise fall back to opening the original NAS path. Temp copies use the `nullplayer-playbackcopy-` filename prefix (kept distinct from other subsystems' `nullplayer-*` temp files so the launch sweep only removes playback copies), are removed on track replacement/teardown, and are cleaned on `AudioEngine` launch to recover files left behind by crashes or force-quits.

> ⚠️ **Tradeoff — large files delay playback start.** There is no upper size cap: as long as the temp volume has room (file size + 1 GiB reserve), the *entire* file is copied on `deferredIOQueue` before its `AVAudioFile` opens, so the track does not begin until the copy finishes. On a large file over slow SMB/NFS this can be a multi-second-to-minute delay before first sound (and before a seek target is playable). The payoff is glitch-free playback and seeking afterward. When the temp volume lacks room, playback instead falls back to reading directly from the NAS path — fast start, but subject to render-thread NAS-latency dropouts.

## Critical Gotchas

### Never call `normalizedPath(for:)` in a loop over library items
`resolvingSymlinksInPath()` is a filesystem call — a network round-trip on NFS/SMB. Pre-compute folder paths once outside any loop, then compare against `url.path` directly (already resolved at scan time via `normalizedWatchFolderURL`). Violating this caused the Manage Folders window to hang permanently on 60k-track libraries (300k filesystem calls), and a ~20s delay before the remove-folder confirmation appeared (one `normalizedPath(for:)` per track in `removalPlanForWatchFolder`/`removeWatchFolder`).

Reference pattern: `watchFolderSummaries()`, `removalPlanForWatchFolder()`, `removeWatchFolder()`, `orphanedEntryCounts()`, `removeOrphanedEntries()` in `MediaLibrary+WatchFolders.swift` — all compare `url.path` against pre-normalized folder paths, never `normalizedPath(for: entry.url)`.

Those folder paths are each folder's **two spellings**, `watchFolderForms(_:)`: `normalizedPath` (which strips `/private`,
so `/private/tmp/x` reads `/tmp/x`) and its real path, which discovery stores in rows. With the normalized form alone a
watch folder under `/private/tmp` or `/private/var` showed "0 items", and its rows read as orphans. Orphan cleanup and
watch-folder removal both build a `WatchFolderRemovalPlan` (`orphans(…)` / `make(…)`) and drop it through
`removeEntriesLocked`, so the four kinds are written once.

The forms are resolved **outside** `dataQueue` (`realpath` blocks on an offline share): `withWatchFolderForms` takes the
folder list, resolves each folder once, and runs the locked body only if the list is unchanged, retrying otherwise.
Plan builders take the resolved folders as an argument; they never call `watchFolderForms` under the lock.

### Never call `dataQueue.sync` library methods from the main thread
`MediaLibrary` serializes all mutable state on a private `dataQueue`, and an import scan holds that queue for *many seconds* (it does `dataQueue.sync` per 500-file batch). Any main-thread call into a `dataQueue.sync` method therefore blocks the UI with a beachball whenever a scan is running — and scans run exactly when the user has just added/rescanned a folder. The expensive offenders: `watchFolderSummaries()` (four full-array snapshots), `removalPlanForWatchFolder()`, `removeWatchFolder()`, and the bare `tracksSnapshot`/`moviesSnapshot`/`episodesSnapshot` copies. Dispatch these to `DispatchQueue.global(qos: .userInitiated)` (or compute them inside an existing `Task.detached`) and hop back to main only for UI updates. Reference: `WatchFolderManagerWindow.removeSelected()` / `.reload()` and `LibraryBrowserModel.buildLocalFolderItems()`. **Still on the main thread (lower-frequency paths, not yet hardened — tracked in #271):** `LibraryBrowserModel.loadLocalData()` and `confirmAndRestoreLibrary()` in `ContextMenuBuilder`.

### Confirmation dialogs in the Watch Folder manager must be sheets, not free-floating `NSAlert.runModal()`
`WatchFolderManagerWindow` sits at `.modalPanel` level (above always-on-top windows, issue #254). A plain `NSAlert.runModal()` opens at the *normal* window level — **below** the manager window and below floating windows — so it's invisible and can never be confirmed (the removal silently no-ops). Present confirmations with `alert.beginSheetModal(for: window)`: the sheet inherits the parent's level (visible) and is window-modal (blocks the table beneath, so you can't select another row mid-confirm). The completion-handler style also composes cleanly with the off-main count → confirm → off-main delete flow. Reference: `confirmRemoval(...)` in `WatchFolderManagerDialog.swift`.

### Removing a watch folder must delete from the store, not just memory
The browser reads from the SQLite store (`MediaLibraryStore`), not `MediaLibrary`'s in-memory arrays. `removeWatchFolder(removeEntries:)` must call `store.deleteTracks/Movies/Episodes(byURLs:)` and `store.deletePlaylistsByPath` for the removed entries (and `store.deleteWatchFolder`), and `removalPlanForWatchFolder` lists the same four kinds; `removeWatchFolder(expecting:)` deletes only when the plan recomputed under the lock still equals the one confirmed, otherwise the sheet asks again, so the confirmation matches what is deleted — updating only memory leaves removed tracks visible and "removed" folders reappearing on next launch. `deleteWatchFolder` matches the stored URL via `URL(fileURLWithPath:isDirectory:true/false)` **and** the raw path: stored watch-folder URLs are directory URLs with a trailing slash, and on an offline volume `URL(fileURLWithPath:)` can't stat the path to infer the slash, so a single-form match silently deletes nothing. Orphans not under any current folder (from older buggy removals) are cleaned via `removeOrphanedEntries()` (Library → Clear… → Remove Orphaned Entries…).

### An album key may hold more than one "|"
An album is keyed `"albumArtist|album"`, and either half may itself hold a "|". `tracksForAlbum` matches the key at every
"|" it has (one `OR` term per split, each on the indexed `album_artist`), so `Some|Artist` / `X` lists its tracks;
albums whose keys collide already share one row in every album list.

### Use `albumsForArtistsBatch` not per-artist queries in the display layer
`albumsForArtist(_:)` does one SQL query per artist. In `buildLocalArtistItems()` on a 200-artist page this means 200 queries, each a full table scan without the expression index (before v2 schema). Always use `albumsForArtistsBatch(_:)`.

### Reveal in Artists must resolve against the final destination list
`LibraryBrowserModel+Reveal` owns every jump to an Artists-tab row: a Search result's artist (`navigateToArtistFromSearch`, on a double-click through `LibraryBrowserActions.activate`; a single click only selects it) and a row's **Go to Artist** / **Go to Album** (`revealTarget(of:)` builds the target per item type, `reveal(_:unfiltered:)` starts it). A playing track's (a Plexamp skin's album and artist keys, `WindowManager.showInMediaLibrary`) goes through `reveal(_:album:)`, which switches to the track's source first. On the Artists tab a reveal starts no load of its own when the artist is already listed or a server's list is loading: a rebuild per press held up a skin's drawing. One `pendingReveal` waits for the Artists rows: `.artist` until the load lands, then `.album` while the expand it starts fetches the albums. Every load and rebuild calls `resolvePendingReveal()`, and a tab or source change drops the reveal, so a stale one can never switch the tab back. An artist missing from a server's filtered list retries once unfiltered (`pendingArtistLoadUnfiltered` is derived from the reveal); the local Artists tab is never filtered, so a local miss just ends. `onChange(.reveal)` scrolls the list and moves Flow / Tiles to the row's level (`LibraryArtLens.reveal`), centred on it rather than inside it.

Do not preserve the clicked row's index, and do not rely solely on a server id: Plex search artist IDs can differ from the normal Artists-tab rows, and Plex rows match by title alone (`RevealTarget.Row.id` is nil). Store the display name, switch to Artists, rebuild/load the destination list, apply any active column sort, then select the final visible row by title (falling back to id only after title match). A local reveal also needs to set `localArtistPageOffset` from `MediaLibraryStore.artistOffset(named:sort:)` before loading Artists so paged local artist results land on the page containing the target. Sort is per tab (`currentSort` is read from `LibraryBrowserTabSortStore` by `browseMode`), so assign `browseMode = .artists` **before** computing that offset — otherwise it is computed under the previous tab's sort.

### A row's menu acts on the selection it was opened on
`LibraryBrowserActions.selection(of:as:id:)` is the one rule: a row's menu acts on every selected
row of the kind it reads when it was opened on one of them, and on that row alone otherwise. The
play verbs and Assign EQ Profile read every selected row that plays (`selectedPlayables(clicked:)`;
EQ keeps those at the clicked row's level), Remove / Delete read their own kind (tracks, albums,
artists, movies, episodes, seasons, shows). `resolver(for:)` over several rows queues their tracks in
list order, a track an earlier row gave (an open album and its own track) once. Enter with several
rows selected plays them through `runOnSelection` when any of them plays; with none playable (radio stations) Enter activates the top selected row, as with one row. Shift+Enter and Option+Enter go through `runOnSelection`. A new row action that can
take several rows uses `selection`, never `selectedIndices.first` — a `Set`'s first is arbitrary.

### Library browser sort is per tab
`Windows/LibraryBrowser/LibraryBrowserTabSort.swift` owns the Sort-menu enum (`LibraryBrowserSortOption`, also used by `MediaLibraryStore`'s paged queries) and `LibraryBrowserTabSortStore.shared`, the one in-memory copy of every tab's menu sort and column-header sort that all browser instances (classic, modern, embedded `.wal`) read. It saves on every change under `BrowserTabSort` (JSON `[modeRaw: LibraryBrowserTabSort]`); the model keys it by `LibraryBrowseMode`. A tab with no entry uses the `default` entry, seeded from the pre-per-tab global keys (`BrowserSortOption`, `BrowserColumnSortId`, `BrowserColumnSortAscending`) while `BrowserTabSort` is unset; those keys are never written. In `LibraryBrowserModel`, `currentSort` and `columnSortId` are read-only, computed from the store by `browseMode`, so a tab switch needs no restore step. Change the sort only through the store: `setMenuSort(_:for:)` from the Sort menu (the handler then resets local paging offsets and rebuilds), `clickColumn(_:for:)` from a header click (then `applyColumnSort(collapseExpanded: true)`), `dropColumn(_:)` when a column is hidden. Hiding the sorted column does not re-sort the visible rows; the next rebuild uses the menu sort. Paging offsets need no reset on a tab switch because each tab's offsets are only built on that tab, under its own sort.

### Expression index is load-bearing
`idx_tracks_artist_expr` uses `coalesce(album_artist, artist, 'Unknown Artist')` — the same expression used in `artistNames` GROUP BY and WHERE clauses. If the expression in a query doesn't exactly match the index expression, SQLite won't use the index. Keep query expressions consistent with the index definition.

### Fast-track scan signatures
`makeFastTrack` does **not** persist a scan signature. The signature (`scan_file_size`, `scan_mod_date`) is written only after metadata enrichment completes. This is intentional: if enrichment is interrupted, the file will be re-enriched on next scan.

### Plists tab (local playlists) — browser wiring pitfalls
Built once in `LibraryBrowserModel+Local` (`buildLocalPlaylistItems`), mirroring the server-playlist pattern (`serverPlaylistRows`). Watch for:
- **Two build sites** must both build the list: `loadLocalData()` **and** `rebuildLocalItems()` (reached from `rebuildCurrentModeItems()`). Updating only one makes playlists appear on first load then vanish after any expand/collapse (which re-runs `rebuildCurrentModeItems`).
- **Key the expansion and track cache by `p.url.path`** (the stable identity), never `id.uuidString`; the `.localPlaylist` expansion key and `localPlaylistTracks` must use the same key.
- Lazy parse on expand (`LibraryBrowserModel+Expand`) uses `Task.detached` (NOT plain `Task {}` — cancellation inheritance gotcha) and hops back with `MainActor.run`. `LibraryPlayable.tracks(inPlaylistFile:)` does the sync file I/O off-main and resolves each entry against the library (matched ⇒ the library track, unmatched ⇒ `Track(lightweightURL:)`).
- `LibraryBrowserItem.ItemType` has `localPlaylist(LocalPlaylist)` / `localPlaylistTrack(Track)`; every `switch` over `ItemType` (icons, context menu, double-click, expansion) must handle both. Double-clicking a playlist row plays all its tracks; the disclosure triangle still expands.
- Folders and Plists are separate tabs (`LibraryBrowseMode.tabs(local:)`, read through `model.tabs`):
  Folders is Local-only, so every tab-strip consumer (both views' drawing, the coordinator's hit
  test, Tab-key cycling, the row trace) indexes `model.tabs`, never the static `LibraryBrowseMode.widestTabs`,
  which is the widest strip and is only for sizing.
- `buildLocalSearchItems` matches playlist titles from `MediaLibrary.shared.playlistsSnapshot`, not
  `cachedLocalPlaylists`, which only the Plists tab fills. Result rows are flat (no expansion);
  double-click plays.

### Folders tab — one walk
`Windows/LibraryBrowser/LocalFolderTree.rows(expanded:)` is the Folders tab's tree, built by
`LibraryBrowserModel.buildLocalFolderItems()`. Its `Row` decides each row's id, title and indent, and
the model only copies it into a `LibraryBrowserItem` (`init(_ row: LocalFolderTree.Row)`, beside the
`YouTubeRow` one), with its own generation guard and cancel. Change the tree or a row's title there,
never in a view: the two copies it replaced drifted (#542, one titled tracks "Artist - Title"). It
runs off the main actor and reads the watch folders itself (`availableRoots()`, which blocks behind a
running scan). Names sort in Finder's order through `LibraryTextSorter` with article stripping off
(#543), those that differ in case or diacritics only by their spelling (`inFinderOrder`), and a
symlinked folder is skipped by asking the item itself (`isSymbolicLinkKey`) — comparing resolved
paths dropped every folder under a symlinked root such as `/tmp`.

A file the library has not scanned yet (the watcher's few seconds, or a share changed from another
computer) is still listed, as a placeholder `LibraryTrack(url:)` with no tags and an id the library
does not know. A row action that needs the library's row (Edit Tags, See Tags, Rate, Start Track
Radio) goes through `LibraryBrowserActions.imported(_:)`, which is `MediaLibrary.addTrack(url:)`: it
returns the scanned row, or imports the file with its tags. Acting on the placeholder itself is
#361: Edit Tags refused to save, Rate did nothing.

### Watch-folder monitor
`Data/Models/WatchFolderMonitor.swift`: one FSEvents stream over every watch folder (3 s latency, so
a Finder copy of an album is one burst). `MediaLibrary` re-arms it wherever the folder list changes:
`loadLibrary` (launch, restore, relocation), `addWatchFolder`, `removeWatchFolder`; `watch` runs the stream's
start synchronously, so events after it returns are seen. The rescan callback is
`MediaLibrary.rescanChangedFolders` (`MediaLibrary+WatchFolders.swift`). Each burst
rescans the deepest existing directory of each change, recursively, through `importMedia` with that
directory as its cleanup path: a deleted folder is cleaned by rescanning its parent. A root that is not present is
skipped (the volume-mount rescan owns that). A scan already running defers the burst 5 s. A batch is checked against the roots at each attempt (on
the monitor queue, never main, and again on the retry): a folder under a watch root removed since it was queued is dropped, and the
rest of the batch still rescans. FSEvents does not see changes made to a share from another computer; Rescan still covers those.

**Cleanup authority** (`importMedia`): only folders that exist at cleanup time are cleaned. Cleanup is
judged per **watch root** (`MediaLibrary.foldersToClean`): a root with no discovered media or playlist file
inside it keeps its rows, whatever another root in the same scan found, because an unmounted volume is an
empty mount point (a `cover.jpg` alone does not count). Watch roots may nest (`/Music` and `/Music/Share`), so a
protected root's subtree is also kept from a cleaned ancestor (`MediaLibrary.isCleanableRow`): an empty `/Music/Share`
keeps its rows while `/Music` is cleaned. Only an empty nested root is protected (`protectedWatchRoots`): a nested root
that still has files is cleaned through a rescan of its parent like any subfolder. An ordinary emptied subfolder that is not a watch root is still cleaned. Cleanup is skipped entirely when discovery could not
read part of the tree (`LocalFileDiscoveryResult.unreadable`: an unlistable folder or an unreadable subfolder
is no evidence that its files are gone). An emptied subfolder under a present root is genuinely empty, so its
rows are cleaned. The consequence: a watch root with no media or playlist file left is not cleaned by a rescan;
use Rescan after restoring a file, or remove the folder.

**Commits during a scan** (`MediaLibrary.mayCommit`): a library scan of a watch folder that is removed while
it runs commits nothing for that folder (discovery, the split pass, the metadata commits, and each queued video
before its scan starts, all check it). A video already being probed when its folder is removed
is checked again under `dataQueue` at its commit (`scanVideoFile` → `commitIfMayCommit`, which holds the same
watch-folder list the removal changes), and the cue pre-pass checks each cue before
splitting it. A changed video keeps its row (and its old signature) until its probe commits the replacement, in
one `dataQueue` step (`scanVideoFile`'s commit, which drops the file's other-kind row and replaces its own), so a folder removed mid-probe with its entries kept still
has the row. The commit stores only while the library still holds the rows the scan selected at decision time
(`VideoRowsSelected`: both nil for an add, as `addVideoFiles` does); a row another probe committed or a tag save
edited since then stays, and the store is written before memory changes, so a failed write leaves the old row. An Add Folder scan is gated too, because
it adds the folder as a watch folder first. The ungated case is AIMP's **Add files or folders**, which scans a folder
the library never watched: its playlist files outside every watch root are not imported (a library scan keeps only
playlists inside a watch root).
Roots and changes are compared as real paths (`WatchFolderMonitor.realPath`, `realpath(3)`): a stored watch
folder is in its `resolvingSymlinksInPath` form, which turns `/private/tmp` into `/tmp`, while FSEvents
and discovery report `/private/tmp`. For the same reason `importMedia`'s cleanup matches rows against
each folder's real path as well as its stored form; without it Rescan never cleaned a deleted file
under a symlinked root.

### Tags in files
`Data/Models/FileTags.swift` is the app's one tag reader/writer for files: TagLib's C API
(`import taglib_c`, from `sbooth/CXXTagLib`, LGPL-2.1, compiled in). Keys are TagLib property names.
A write edits a hidden copy beside the file and swaps it in with `replaceItemAt`, so a failure never
leaves a half-written file. On APFS the copy is a clone (measured: a 2 GB file in 0.000 s, no space
used); on a volume that cannot clone (an SMB share, HFS+, exFAT) it is a full copy, so a movie's tag
save there takes as long as copying the movie. The cue splitter's per-track write is `inPlace`: the track was just cut
by ffmpeg into the split's staging folder and is deleted on failure, so it skips the copy. A transaction
on one file (read, changes, copy, save, replace) runs under that file's lock, keyed by its resolved path, so two
saves of one file cannot interleave. The lock comes from one entry point, `FileTags.withFileLock`: the library
save `WriteTagsToFile.run` and `RipFileTags.write` (rip, recording and AIMP tag saves) both call it, and the
writers `FileTags.write(_:to:)` and `FileTags.update` never take it, since `NSLock` is not recursive. A batch edit whose file
cannot be read (`read` returns nil) is a failure, not an empty tag set; a readable untagged file still reads as `[:]`. A symbolic link is resolved first: the target is written and the link stays a link.
A replace is refused if the file changed on disk since the copy was made. A movie's write still copies the whole
file (a `ponytail:` note in `FileTags.swift` records the ceiling). Every route goes through it: the library's Edit Tags, Edit Album Tags
and movie/episode panels when **Write tags to file** is ticked (`WriteTagsToFile`), the
rip/recording tag dialog (`RipFileTags`; AIMP's recordings and its Edit Tags on a file the library
lacks open it too), and the cue splitter's per-track tags. The library panels write
`FileTags.changes`, computed against the file's own tags at write time: every filled-in field the
file does not already hold (so a field earlier saved to the library only catches up), and a removal
only for a field this edit cleared, because the reader does not fill every field (an MP3 comment,
Discogs and MusicBrainz IDs) and an empty form field must not clear the file's own value. A file's
`2026-03-04` already holds the year 2026 and its `3/9` the track 3, so neither is cut short, and a
track or disc number written alone keeps the file's total. A read-only file is refused, not replaced. `LibraryMetadataReader` reads M4A's year (`©day`) and binary `trkn`/`disk`, which it missed
for every M4A before #361. Tests: `FileTagsTests` (MP3, M4A and FLAC round trips through the
library's own reader), `CueAlbumSplitterTests.testSplitTracksAreTaggedFromTheCueAndTheSourceTags`.

A library panel's save (`WriteTagsToFile.Edit`, box ticked or not) runs whole under the file's lock, off
the main thread, on one serial queue (`WriteTagsToFile.saveQueue`), so saves commit in the order they were
submitted, whichever panel or file they came from: it takes the library's row as it is then, applies only the
fields the form changed from what the panel loaded (`TagEditable.withTagFields`, for tracks, movies and episodes),
writes the file, and commits the row. A field the edit cleared is removed from the file even when another save
already cleared it in the library. So two saves of one file reach the file and the library in the same order, each rebased
onto the one before: a save clicked with a stale panel never writes an older value back. The commit is
`MediaLibrary.updateTrack`/`updateMovie`/`updateEpisode(atURL:merge:)`, which reads the current row, merges the
edit and stores it in one `dataQueue` step, so a rating set meanwhile survives; the in-memory row changes only
once the database stored it. Because commits now run off main, every removal deletes its database rows inside
the same `dataQueue` block that drops them from memory (the scan's cleanup and CUE backing removal, the removals
of movies and episodes, and the watch-folder and orphan paths, all batched through `store.delete*(byURLs:)`): otherwise
a save in between finds the row still in the store (the cache-miss fallback) and puts it back. Likewise every scan
stores the rows it publishes in the same block (videos, the quick-add and CUE-split track batches, the metadata
flush), so a delayed upsert cannot overwrite a saved edit.
The file goes first so the commit records its new signature and the watcher's rescan skips it. The alert says what the library took: the `update*` methods return false for
a row removed while its editor was open and for a row the database failed to store (the store's `upsert*`
return false), so it never reports "Saved in the library" for an edit lost on restart.
Tests: `FileTagsTests` (`testALaterSaveKeepsAnEarlierSavesFieldInTheFileAndTheLibrary`,
`testTwoVideoSavesFromTheSameLoadKeepBothEdits`, `testASaveDoesNotWriteBackARowReadBeforeAnotherChange`), `WriteTagsToFileTests.testAFailedDatabaseWriteIsReportedAsNotSaved`.

Column rows lay out their cells through `LibraryColumnVisibility.cellFrames`, in the list painter both
browsers share (`LibraryBrowserListPainter.drawCells`): a title indents from the leading pad as a plain row does, and only by what the cells
before it leave short of its depth; an artist or album row under track columns spans the empty `#` cell.

## Data Tab (Play History Analytics)

The Library Browser's Data tab is the `.history` case (displayed as "Data"), backed by `PlayHistoryAgent` + `StatsContentView`. The agent is `LibraryBrowserModel.history`, one per browser instance. Each view hosts it in an `NSHostingView<StatsContentView>` created in its own `makeHistoryHostingView()` and reused across tab switches, coloured from its own skin; skin text colour is forwarded on tab selection and on skin reload.

**Charts in the Data tab overview:**
- Listening heatmap (`ContributionHeatmapView`, GitHub-style, trailing year) — coloured from the skin
  in every mode through `ContributionHeatmapTheme`: `ClassicLibraryBrowserView` builds it from
  `currentPlaylistColors()` (the classic skin's playlist colours, or the `.wal`/`.wmz` surface style,
  hot end = `currentText`), the Modern library and stats window from `init(modernSkin:)` (hot end =
  the spectrum top, so metal finishes stay bright). An accent under 1.8:1 against the background
  falls back to the text colour. A `.wal`/`.wmz` colour-theme switch recolours the tab through
  `applyStyle` / `hostedSurfaceStyleDidChange`; with no theme the view falls back to
  GitHub light/dark.
- Play Time summary (day/week/month/year/all-time)
- Top Artists (music only — excludes radio)
- Top Movies / Top TV Shows (content-type specific)
- Genre breakdown (excludes radio)
- Sources breakdown (excludes radio; shows note directing to Internet Radio section)
- Output Devices breakdown (filterable; NULL/empty device rows excluded)
- Content Types donut
- Internet Radio section (total listen time + Top Stations by play count/duration)
- Plays Over Time time series

**Output Devices chart** (`OutputDeviceChartView`): groups `play_events` by `COALESCE(NULLIF(trim(output_device), ''), 'Unknown')`, filtering out NULL/empty rows. Color assignment uses a deterministic hash of the device name mapped into a 12-color palette. Cast sessions record the Chromecast/Sonos/DLNA device name via `CastManager.currentPlaybackDeviceName`.

**`PlayHistoryStore` query isolation:**
- `fetchTopArtists` — music only (`content_type = 'music'`)
- `fetchTopMovies` — movie only
- `fetchTopTVShows` — tv only; extracts show name from `event_artist` first, falls back to parsing `"Show Name - S01E02"` title pattern
- `fetchTopRadioStations` / `fetchRadioListenSeconds` — radio only; use `whereClause(forRadio:)` which only applies time range, output device, and skip filters
- `fetchTopDimension(.artist/.source/.album/.genre)` — all exclude radio via `content_type <> 'radio'`
- `fetchGenreBreakdown` — excludes radio

## Testing

Under `swift test`, `MediaLibraryStore.libraryDirectory` is a folder of the test process's own
(`$TMPDIR/NullPlayerTestLibrary-<pid>`, removed by a later run once that process is gone), so a test that plays a
track or touches `MediaLibrary.shared` never reads or writes the user's `library.db`, play history or backups. `LocalRadioHistory` opens its
`local_radio_history.db` in the same folder, so a test that plays a local track to completion does not write the
user's radio history either. The other stores in Application Support (the radio station folders and ratings, the
server radio histories, EQ profiles) are not redirected: a test must not touch `RadioManager.shared` or those stores.

When touching local-library scanning/import or NAS performance, run these checks in addition to normal suites:

```bash
swift test --filter LocalFileDiscoveryTests
swift test --filter MediaLibraryWatchFolderPathTests
swift test --filter NullPlayerTests
```

Manual validation passes:

1. First scan of a large folder imports all supported media.
2. Second scan with unchanged files skips metadata re-parse and duplicate inserts.
3. Changed file (mtime/size) is re-enriched; removed file is pruned.
4. Drag/drop folder, add-folder, and playlist/main-window import paths produce consistent file sets.
5. NAS scenario: switching from large WAV to MP3 should keep UI responsive (no sustained beachball).

### Driving the browser live

`LIBRARY_ROW_TRACE=1` (debug builds) prints a `LIBRARY ROWS` line each time a browser changes:
its window, source and tab, the selected row indices, its tabs' and Add / Source buttons' centres,
and every row wholly on screen as `index:title@x,y` — top-left screen points, what `winhelper click`
and `rclick` take (`app-control` § Route C). Every browser prints its own lines (Classic, Original, a
`.wal` skin's embedded one). `LibraryBrowserRowTrace`, owned by `LibraryBrowserCoordinator`, maps
through the coordinator's `rowTraceToView`, which the Classic view sets. A ⌘-click (`winhelper click <x> <y> command`) adds a row to the
selection; a click on an album also opens or shuts it, which moves the rows under it, so read the
next line before the next click. The test data is `library-dir`, added through the browser's
Add ▸ Add Files… (not Add Folder…, which leaves a watch folder behind) and taken out again with
Remove Album from Library. The debug build shares the user's library and EQ store: an EQ setting
assigned to the test albums stays in `eq_profiles.db` until it is set back to Inherit.
