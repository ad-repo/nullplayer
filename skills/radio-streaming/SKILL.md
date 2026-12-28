---
name: radio-streaming
description: Internet radio (Shoutcast/Icecast and HLS), metadata fallback, per-song artwork, auto-reconnect, ratings/folder organization, and casting. Also covers Library Browser radio mode for Subsonic, Jellyfin, Emby, Plex, and local library (smart playlist generation, history filtering, history pages). Use when working on radio station playback, streaming metadata, auto-reconnect logic, radio organization UI, radio casting, or library-source radio.
---

# Radio in NullPlayer

NullPlayer has two distinct radio systems:

1. **Internet Radio** — Shoutcast/Icecast and HLS stream playback (via `RadioManager`)
2. **Library Radio** — Smart playlist generation from Subsonic, Jellyfin, Emby, Plex, and local files, with play-history filtering

---

## 1. Internet Radio

### Architecture

```
Sources/NullPlayer/
├── Radio/
│   ├── RadioManager.swift             # Singleton managing internet radio state
│   ├── RadioStationRatingsStore.swift # SQLite-backed 0-5 ratings (URL-keyed)
│   ├── RadioFolderModels.swift        # Folder descriptor/kind model
│   └── RadioStationFoldersStore.swift # SQLite-backed folders + memberships + play history
├── Resources/Radio/
│   └── default_stations.json          # Bundled default station catalog
├── Data/Models/
│   └── RadioStation.swift             # Station data model
├── Windows/Radio/
│   └── AddRadioStationSheet.swift     # Add/edit station UI
└── Windows/LibraryBrowser/
    └── LibraryBrowserModel+Radio.swift # Internet radio folder tree + rating column, every browser view
```

### RadioManager

Singleton (`RadioManager.shared`) that manages:
- Station list (seeded from bundled JSON, persisted to UserDefaults)
- Current playing station
- Connection state (disconnected/connecting/connected/reconnecting/failed)
- Stream metadata (ICY + SomaFM fallback)
- Internet-radio-only station ratings and folder organization
- Auto-reconnect logic

**Key Properties:**
```swift
var stations: [RadioStation]           // All saved stations
var currentStation: RadioStation?      // Currently playing (nil if not radio)
var currentStreamTitle: String?        // ICY metadata "Artist - Song"
var currentSomaLastPlaying: String?    // SomaFM fallback metadata
var connectionState: ConnectionState   // Current connection state
var isActive: Bool                      // True if radio is playing
var statusText: String?                 // Marquee text (effective stream title)
```

**Notifications:**
- `stationsDidChangeNotification` — Station list modified
- `streamMetadataDidChangeNotification` — effective stream metadata changed (ICY first, Soma fallback second)
- `connectionStateDidChangeNotification` — Connection state changed

### RadioStation Model

```swift
struct RadioStation: Identifiable, Codable {
    let id: UUID
    var name: String
    var url: URL
    var genre: String?
    var iconURL: URL?

    func toTrack() -> Track  // Convert to playable Track
}
```

A station's row picture (its `iconURL` logo) can be replaced by one the user sets — **Set Station
Image...** / **Remove Station Image Override** in its menu, keyed `radio:<url>` like the ratings, so
editing the name keeps it. The override is a Library Browser row picture only. See `local-library` § *Local Artwork*, **Picture overrides**.

### Connection States

```swift
enum ConnectionState {
    case disconnected           // Not playing radio
    case connecting             // Initial connection attempt
    case connected              // Successfully streaming
    case reconnecting(attempt)  // Auto-reconnect in progress
    case failed(message)        // Connection failed
}
```

### Audio Engine Integration

RadioManager integrates with AudioEngine through delegate callbacks:

| Callback | Purpose |
|----------|---------|
| `streamDidConnect()` | Called on the stream's first audio buffer (not `.playing`, which AudioStreaming reports for a dead address too); resets the reconnect count |
| `streamDidDisconnect(error:)` | Called on stream end/error, triggers reconnect |
| `streamDidReceiveMetadata(_:)` | Receives ICY metadata for display |

**Critical: State Preservation**

When `loadTracks()` is called with radio content:
1. Detect radio content by comparing `track.url` with `currentStation.url`
2. Use `stopLocalOnly()` instead of `stop()` to preserve RadioManager state
3. Calling `stop()` would trigger `RadioManager.stop()`, clearing state

```swift
let isRadioContent: Bool
if RadioManager.shared.isActive {
    isRadioContent = validTracks.first.map { track in
        RadioManager.shared.currentStation?.url == track.url
    } ?? false
}
// Use stopLocalOnly() for radio, stop() for other content
if isRadioContent { stopLocalOnly() } else { stop() }
```

### Playlist URL Resolution

Radio stations often use `.pls`/`.m3u`/`.m3u8` playlist URLs. Always check `CastManager.shared.isCasting` **fresh inside the async callback** — resolution can take up to 10 seconds.

Resolution decides HLS by content: a playlist with any `#EXT-X-` tag resolves to itself (master
or media playlist alike); anything else, an `#EXTM3U` station list included, `.m3u8` or not,
resolves to its first stream. Playback then picks `HLSAudioSource` by the `.m3u8` extension
(`HLSAudioSource.handles`), the only rule it can apply without fetching. So an HLS playlist whose
URL lacks `.m3u8` resolves to itself and plays as plain HTTP, which fails: backlog row M146.
(Deciding resolution by extension instead would send a `.m3u8` station list to the HLS player.)

### HLS Stations (`Audio/HLSAudioSource.swift`, `HLSSegmentReader.swift`, `HLSPlaylist.swift`, `HLSSegment.swift`, `HLSFragmentedMP4.swift`)

`HLSAudioSource` runs the playlist loop (cursor, reload, retry, failure); `HLSSegmentReader` owns
the per-stream AES key and fMP4 init section caches and turns one segment into audio. Its `fetch`
is injectable (`HLSAudioSource(playlistURL:queue:fetch:)`), which is how the tests run without a network.

AudioStreaming has no HLS of its own, so `StreamingAudioPlayer.play(url:)` and `queue(url:)` (one `send`) hand any remote `.m3u8`
URL (`HLSAudioSource.handles`) to `AudioPlayer.play(source:entryId:format:)` with an
`HLSAudioSource` — the same player, so EQ, visualizations, output routing, the connect watchdog and
reconnect all apply unchanged. The entry id is the URL string, as `runWhenStarted` expects.

- **Playlists:** a master playlist is followed to its highest `BANDWIDTH` variant (not
  `AVERAGE-BANDWIDTH`, which ends in the same text). The media playlist is reloaded every half
  target duration (the playlist's URL is its final one after redirects, so relative entries resolve
  against it); playback starts three segments from the live edge and rejoins there after falling
  out of the window (a long pause) or a renumbering; the reload interval is at least 1 s, so a
  `TARGETDURATION:0` playlist does not reload in a hot loop, and at most 30 s (a non-finite or huge
  target duration is capped at 60 s rather than trapping in `Duration`). A `MEDIA-SEQUENCE` whose
  numbering overflows `Int` is refused at parse, not trapped; a `MEDIA-SEQUENCE` after the first segment is refused (RFC 8216 puts it first), and a negative one is read as 0. A finished playlist (`#EXT-X-ENDLIST` or
  `PLAYLIST-TYPE:VOD`) plays from its first segment and ends the entry with EOF.
- **Byte ranges:** `#EXT-X-BYTERANGE` (and `BYTERANGE=` on `#EXT-X-MAP`) are fetched with a `Range`
  header; a range with no offset continues the last range of the same file. A server that answers
  200 with the whole file is cut locally. A range with a negative offset, a length that is not
  positive, or an end that overflows `Int` is refused at parse.
- **Segments:** packed audio (`.aac`, `.mp3`) loses its leading ID3 tags; MPEG-TS is demuxed to the
  payload of the first audio PES stream (stream ids `0xC0–0xDF`, ADTS AAC or MPEG audio), found by
  PES header so a segment without PAT/PMT still plays. A PES header that stuffing splits across
  TS packets is skipped in the packets after its start (its length byte may sit in the next one). The file type hint is sniffed from the first
  frame header before AudioStreaming opens its file stream.
- **fMP4 (CMAF):** AudioFileStream cannot read fragmented MP4, so `HLSFragmentedMP4` re-frames it:
  the `#EXT-X-MAP` init section gives the `soun` track's id and its AudioSpecificConfig (`esds`), and
  each sample of that track gets a 7-byte ADTS header. A sample cursor carries across the runs and
  trafs of a `moof`: a run with a data offset sets it, a run without one continues after the last. HE-AAC (object types 5 and 29)
  is written as its AAC-LC core at the core rate; Core Audio's decoder finds the SBR layer and
  decodes at the full rate (measured: an `aac_at` HE-AAC 48 kHz stream decodes to 48 kHz). Other
  codecs (`ec-3`, `Opus`, `fLaC`) and CENC-encrypted tracks (`enca`) fail as
  `HLSPlaylist.Unsupported`. A `tfhd` without a default sample size inherits the `trex` one, and a
  box whose payload is shorter than the fields read from it is refused, never read past its end.
  ID3 in `emsg` boxes is not read; `#EXTINF` titles still are.
- **AES-128:** each `#EXT-X-KEY` applies to the segments after it (`METHOD=NONE` clears it). The key
  is fetched once per key URL, the IV is the tag's or the segment's media sequence number, and the
  whole segment is decrypted (CBC, PKCS7) before unpacking. A malformed `IV=` is an error, not the
  sequence-number IV (that would decrypt to garbage silently); an IV longer than 16 bytes is refused too.
  A key response that is not 16 bytes is not cached, so the next try fetches it again. `SAMPLE-AES` (FairPlay DRM; only Apple's
  players get its keys) fails as `HLSPlaylist.Unsupported`. An encrypted init section is not handled.
- **Title attributes:** `title="…"` is matched as a whole attribute (at the start or after `,`/space),
  so a `subtitle="…"` does not stand for the title.
- **Metadata:** a segment's ID3 `TIT2`/`TPE1` (packed audio, or a TS PES opening with `ID3`), else
  its `#EXTINF` title (`title="…",artist="…"` attributes, else the text as `StreamTitle`), is sent
  through `metadataReceived` when it changes. It is sent as the segment enters the decode buffer, so
  it can lead the audio by up to the buffer's length.
- **Destinations:** the variants, segments, keys and init sections of a public station's playlist
  must not name a private host (`RadioManager.isPrivateIPRedirect`, which compares the URL's host
  string). Its limits: the host name is not resolved, so a name that resolves to a private address
  passes; a redirect is checked only on the final URL, after the request has reached it. The refusal
  is `HLSPlaylist.Unsupported`, so it ends the stream at once rather than retrying. A LAN station's
  playlist is trusted as before. Enforcing the guarantee is tracked in M148. The station resolver
  (`resolvePlaylistURL`) checks an HLS master's best variant, which is what casting hands on.
- **Delivery:** audio reaches AudioStreaming in 4 KB pieces, each handed over only after the last
  was taken (`deliver` awaits it). AudioStreaming parses on its source queue and blocks that queue
  while its buffer is full, and `AudioPlayer.stop()` queues its clean-up there. With whole segments
  queued (all of them, for a VOD playlist) a station switch's `stop()` clean-up ran after the next
  station was queued and cancelled it: measured in a muted harness switching like the app (stop, then
  play 20 ms later), VOD → live failed 2 of 16 before and 0 of 16 after. The app-side race itself
  (a radio switch calls `stop()` before `play(url:)`) is M147.
- **Errors:** a failed reload or segment is retried; the third in a row reports the error, which
  reaches `RadioManager`'s reconnect. Pause suspends fetching (`suspend()`), it does not close;
  while paused the loop polls every 250 ms (cheap, no network), and a resume continues from the
  last segment handed on, or rejoins at the edge if that fell out of the window.

### Per-Song Artwork

`NowPlayingManager` observes `streamMetadataDidChangeNotification` and reloads the art of the
playing radio track (`isRadioOrigin`) through `refreshRadioArtwork` → `startArtworkTask`, which
cancels the load in flight (`cancelArtworkLoad`) and keeps the old art up until the new one arrives.
A notification with no `streamTitle` (the title was cleared, so it has no user info) still reloads:
the station logo replaces the old song's cover.
For a radio track `radioArtwork` first tries `LibraryArtwork.song(streamTitle:)` — an iTunes Search
**song** search, for a title containing `" - "` (checked there, the caller parses the title; an album
search misses most singles); a title without one is a station ident and is not looked up — then the
station logo. `--ui-testing` makes no artwork request (`AppDelegate.networkAllowed()`). The song search
sends the stream title to Apple's iTunes Search with no setting of its own, as a local track without
art already does; the owner decided that on 2026-12-21 (PR #1131), so a privacy toggle is not a gap. Every surface
that follows `NowPlayingManager` (the Art window, `.wal` `<AlbumArt>`, macOS Now Playing) shows it;
the Original skins' main-window marquee follows it too (`ModernMainWindowView`, radio tracks only);
the Library Browser's playing-track background still shows the station logo.

### Auto-Reconnect

1. `streamDidDisconnect(error:)` fires
2. If `manualStopRequested == false` and `autoReconnectEnabled == true`: exponential backoff (2s, 4s, 8s, 16s, 32s), max 5 attempts
3. After max attempts → `.failed`

A station that never answers at all reaches step 1 through the stream connect deadline: no audio
15 s after `play(url:)` counts as a disconnect, so each attempt waits that long before its backoff,
and after the fifth the station is `.failed` (about 2.5 minutes). That depends on
`streamDidConnect()` firing only on real audio: called on `.playing`, it reset the attempt count on
every try and the station never failed. See `audio-system` § *A Local Track That Will Not Open* (M87).

Manual stop (user pressing Stop, loading non-radio content, switching stations) sets `manualStopRequested = true` and does **not** trigger reconnect. A new station start cancels a pending reconnect, and a reconnect that a non-radio play has superseded stops the station rather than restarting it.

### Stream Metadata (ICY + Soma Fallback)

Primary path:
`StreamingAudioPlayer` → `AudioEngine` → `RadioManager.currentStreamTitle` → `streamMetadataDidChangeNotification`.

Fallback path:
When ICY metadata is missing for SomaFM streams, `RadioManager` polls `https://somafm.com/channels.json` and maps channel `lastPlaying` into `currentSomaLastPlaying`.

Published value is `effectiveStreamTitle`:
1. `currentStreamTitle` (ICY)
2. `currentSomaLastPlaying` (Soma fallback)

UI should consume only `streamMetadataDidChangeNotification` and not assume ICY is always present.

**Showing the song.** Over a station the engine's `currentTrack` stays the station's track, whose title is the
station's name. `AudioEngine.playingTrack` (`Radio/AudioEngine+RadioSong.swift`) is that track with the station's song
as its artist and title, split at the first `" - "` as AIMP 5.40 splits it (a second dash stays in the title; a text
without one is all title), and no album (a station's is its genre). It is what each skin family's host, the compact
player bar and Control Center read, and anything new that shows the playing track's title reads it too.
`AudioEngine.radioSong` is the song's text as sent. Playlist rows keep the station's name, except an
AIMP skin's playing row, which AIMP writes the song into. The Classic and Original main windows show
`RadioManager.statusText` instead, which also says connecting and reconnecting, and the phone remote puts the
station in the artist's line.

A next song is no track change: `AppDelegate.radioSongDidChange` tells the main window
(`MainWindowProviding.radioSongDidChange`, by default `updateTrackInfo`) and the compact bar, and
`NowPlayingManager` updates Control Center itself.

### Casting Radio to Sonos

- The Mac stops reading the stream, so `castDidConnect` drops its last title: a SomaFM station then shows the
  titles of the SomaFM lookup, any other its own name
- Sonos receives the stream URL directly (no proxy)
- Time resets to 0:00 (live stream)
- For MP3 streams use `x-rincon-mp3radio://` URI scheme (Sonos internal buffering)
- An HLS (`.m3u8`) station is never rewritten to `x-rincon-mp3radio://` and casts with the
  `application/x-mpegURL` type (`CastManager.detectAudioContentType(for:)`, radio only); a
  receiver gets the playlist, not audio/mpeg.

### Station Persistence

Internet radio persistence is split by concern:

- **Bundled default catalog**: `Sources/NullPlayer/Resources/Radio/default_stations.json` (full curated default station list shipped with the app)
- **Saved station list**: JSON in UserDefaults key `"RadioStations"` (user runtime list; initialized from bundled defaults on first launch or reset)
- **Ratings**: SQLite `~/Library/Application Support/NullPlayer/radio_station_ratings.db`, table `radio_station_ratings` (`station_url` PK, `rating` 0...5, `updated_at`)
- **Folders/memberships/play history**: SQLite `~/Library/Application Support/NullPlayer/radio_station_folders.db`
  - `radio_folders`
  - `radio_station_folder_memberships` (folder ↔ station URL)
  - `radio_station_play_history` (used for "Recently Played" smart folder)

Ratings/folders are URL-keyed. If a station URL is edited, `RadioManager.updateStation` migrates rating and folder references to the new URL. Removing a station purges rating + folder membership + play history rows for that URL.

### Internet Radio Organization (Folders + Ratings)

Internet Radio uses folder-tree organization, built once in `LibraryBrowserModel+Radio` for every browser view.

Smart folders:
- All Stations
- Favorites (rating >= 4)
- Top Rated
- Unrated
- Recently Played
- By Genre (group + dynamic children)
- By Region (group + dynamic children)

Manual folders:
- User-created folders under "My Folders"
- Station membership is managed from station context menu (`Folders` submenu)

Key behavior:
- Rating is 0...5 stars (0 = unrated); clicking the same star again clears rating.
- Rating column is shown for **Internet Radio station rows only**.
- Genre column is centered for all radio sources.
- Internet Radio context menu includes folder actions (create, rename, delete, set active, add/remove station membership).

---

## 3. Internet Radio Play History

Internet radio listen sessions are recorded in the shared `play_events` table (see local-library skill for schema). This is distinct from the per-source radio history databases used for playlist deduplication.

### Session Tracking (AudioEngine)

`AudioEngine` maintains an `activeRadioSession: RadioSession?` private struct:

```swift
private struct RadioSession {
    let track: Track
    let stationURL: URL
    var startedAt: Date
    var pausedAccumulator: TimeInterval    // total paused seconds
    var lastPauseStartedAt: Date?          // non-nil while paused
}
```

State transitions are driven by `handleRadioSessionPlaybackStateChange(from:to:)` called from the `state` property observer:

| Transition | Action |
|-----------|--------|
| → `.playing` | `startOrResumeActiveRadioSessionIfNeeded()` |
| `.playing` → `.paused` | `pauseActiveRadioSessionIfNeeded()` — records pause start |
| → `.stopped` | `flushActiveRadioSession()` — writes event and nils session |

**Station switches**: if the playing track's URL differs from `activeRadioSession.stationURL`, the old session is flushed and a new one starts.

**Non-radio tracks**: if the track's `playHistorySource != .radio`, any active session is flushed immediately.

### Audibility Guard (`isRadioPlaybackAudibleNow`)

Sessions are only started/resumed when audio is actually being delivered. The guard checks:
- For audio casts: `CastManager.shared.activeSession.playbackStartDate != nil`
- For local streaming: `!isStreamingPlayback || streamingPlaybackConfirmed`

`streamingPlaybackConfirmed` is set to `true` when `StreamingAudioPlayerDelegate` fires `.playing` state, and reset to `false` when streaming starts loading a new track or enters stopped/error state. This prevents recording time during buffering.

### Long-Session Checkpoints

A 30-minute checkpoint fires from the timer tick path (`checkpointActiveRadioSessionIfNeeded`). When `listened >= 30 * 60` and not paused:
1. Writes a play event for the elapsed 30 minutes
2. Resets `startedAt` to now with zero `pausedAccumulator`

This prevents a single very long session from being lost if the app crashes before the station is stopped.

### App-Quit Flush

`AppDelegate.applicationWillTerminate` calls `audioEngine.flushActiveRadioSessionIfAny()` before any other teardown. This ensures in-progress sessions are recorded even when the user quits while radio is playing.

### Play Event Schema

Radio sessions write to `play_events` with:

| Column | Value |
|--------|-------|
| `track_id` | `nil` |
| `track_url` | Station stream URL (absolute string) |
| `event_title` | Station name (`track.title`) |
| `event_artist` | `nil` |
| `event_genre` | Station genre if set |
| `source` | `PlayHistorySource.radio.rawValue` (`"radio"`) |
| `content_type` | `"radio"` |
| `duration_listened` | Actual listen seconds (elapsed minus paused) |
| `skipped` | `false` for normal stop/switch; `true` if skipped |
| `output_device` | Active output or cast device name |

Minimum threshold: sessions shorter than **1 second** are discarded.

### Data Tab — Internet Radio Section

`PlayHistoryStore` exposes two radio-specific queries:
- `fetchTopRadioStations(filter:)` — groups by station URL (uses URL as id, title as display name), returns top 50 by play count
- `fetchRadioListenSeconds(filter:)` — total `SUM(duration_listened)` for radio events

Both use `whereClause(forRadio:)` which respects only time range, output device, and skip filters (artist/album/genre/source/content type don't apply to radio).

`PlayHistoryAgent` publishes `topRadioStations: [TopDimensionRow]` and `radioListenSeconds: Double`.

`InternetRadioSection` in `StatsContentView.swift` renders the section only when `!rows.isEmpty || totalSeconds > 0`. It shows total formatted listen time, a "Top N stations" label, and a `TopDimensionChartView` with `showsTotalMinutes: true` (displays `"plays / duration"` per row).

Radio events are **excluded** from music/video charts: `fetchTopArtists`, `fetchGenreBreakdown`, and source/album/genre dimensions in `fetchTopDimension` all add `COALESCE(pe.content_type, 'music') <> 'radio'` conditions.

The source filter UI silently drops any selection of the radio source (`selectSource(_:)` in `PlayHistoryAgent` maps `PlayHistorySource.radio.rawValue` → `nil`), since radio is presented separately.

---

## 2. Library Radio

Library Radio generates smart playlists from server/local sources with play-history deduplication.

### Architecture

```
Sources/NullPlayer/
├── Subsonic/
│   ├── SubsonicManager.swift        # createXxxRadio functions
│   └── SubsonicRadioHistory.swift   # SQLite play history
├── Jellyfin/
│   ├── JellyfinManager.swift        # createXxxRadio functions
│   └── JellyfinRadioHistory.swift   # SQLite play history
├── Emby/
│   ├── EmbyManager.swift            # createXxxRadio functions
│   └── EmbyRadioHistory.swift       # SQLite play history
├── Data/Models/
│   ├── MediaLibrary+LocalRadio.swift # createLocalXxxRadio functions
│   └── LocalRadioHistory.swift      # SQLite play history for local files
└── Windows/LibraryBrowser/
    ├── LibraryRadioTypes.swift      # The Plex/Subsonic/Jellyfin/Emby/Local RadioType enums
    └── LibraryBrowserActions.swift  # Playing a generated station (playRadio)
```

### Radio Types (per source)

**Subsonic** (`SubsonicRadioType`):
| Case | Function | Description |
|------|----------|-------------|
| `.libraryRadio` | `createLibraryRadio()` | Random songs from whole library |
| `.librarySimilar` | `createLibraryRadioSimilar()` | Subsonic `getSimilarSongs2` from current track |
| `.starredRadio` | `createRatingRadio()` | Starred songs, shuffled |
| `.starredSimilar` | `createRatingRadioSimilar()` | Similar songs seeded from starred |
| `.genreRadio(g)` | `createGenreRadio(genre:)` | Songs in genre |
| `.genreSimilar(g)` | `createGenreRadioSimilar(genre:)` | Similar to a random track in genre |
| `.decadeRadio(s,e,name)` | `createDecadeRadio(start:end:)` | Songs from year range |
| `.decadeSimilar(s,e,name)` | `createDecadeRadioSimilar(start:end:)` | Similar to a random decade track |

**Jellyfin and Emby** (`InstantMixRadioType`, played through `tracks(from:)` on the row's server — `InstantMixRadioServer`):
| Case | Function |
|------|----------|
| `.libraryRadio` | `createLibraryRadio()` — random songs |
| `.libraryInstantMix` | `createLibraryRadioInstantMix()` — InstantMix seeded from current track |
| `.genreRadio(g)` | `createGenreRadio(genre:)` |
| `.genreInstantMix(g)` | `createGenreRadioInstantMix(genre:)` |
| `.decadeRadio(s,e,name)` | `createDecadeRadio(start:end:)` |
| `.decadeInstantMix(s,e,name)` | `createDecadeRadioInstantMix(start:end:)` |
| `.favoritesRadio` | `createFavoritesRadio()` — favorite songs |
| `.favoritesInstantMix` | `createFavoritesRadioInstantMix()` |

**Local** (`LocalRadioType`):
| Case | Function |
|------|----------|
| `.libraryRadio` | `createLocalLibraryRadio()` |
| `.genreRadio(g)` | `createLocalGenreRadio(genre:)` |
| `.decadeRadio(s,e,name)` | `createLocalDecadeRadio(start:end:)` |

`MediaLibrary` also has `createLocalArtistRadio(artist:limit:)` for artist-seeded radio (prefers `albumArtist` over `artist`).
`LocalRadioType.tracks()` reads `tracksSnapshot`, which waits on a running scan, so a station row's activation
builds its queue on a detached task through `playRadio`, as the server stations do.

**Local Track Radio:** `createLocalTrackRadio(from:limit:)` builds a `LocalTrackSimilarity(seed:)` (`Radio/LocalTrackSimilarity.swift`; the seed is normalized once) and calls `ranked(_:)` on the library: tracks whose tag similarity (artist via `LibraryTrack.artistNames`, genre-token Jaccard, year, BPM incl. half/double time, key, grouping) is below `minimumScore = 2.0` are dropped, rating/playCount nudges only reorder the rest, and `jitter` shuffles near-ties. `MediaLibrary` then filters local radio history, caps per artist and puts the seed first. A CLI seed is resolved by `CLISourceResolver.resolveLocalSeed` (`TitleMatch`: exact title wins, ambiguous titles fail listing candidates, `--artist`/`--album` narrow, curly apostrophes folded). Entry points: the `.localTrack` context menu item "Start Track Radio" (`LibraryBrowserActions+Menus.swift`, built on a detached task) and `CLISourceResolver.resolveLocalRadio`. Tags only. **Under `swift test`, `LocalRadioHistory.shared` and `MediaLibrary.shared` open a per-process test folder** (`local-library` § *Testing*); the other radio stores (station folders, ratings, server histories) do not, so tests must not touch `RadioManager.shared` or those stores; test `LocalTrackSimilarity` directly.

### RadioConfig

`RadioConfig` (file: `Plex/PlexServerClient.swift`) provides shared constants:

```swift
enum RadioConfig {
    static let defaultLimit = 100          // Tracks per radio session
    static let decades: [DecadeRange]      // Pre-defined decade ranges (1960s–2020s)
    static let ratingStations: [...]       // Plex rating-based presets
}
```

### Playback Options Menu

Playback options now expose a dedicated `Radio` submenu.

Items under `Playback Options -> Radio`:

- `Max Tracks Per Artist`
- `Playlist Length`
- `History`

`Playlist Length` is backed by `RadioPlaybackOptions.playlistLength` and supports:

- `100`
- `250`
- `500`
- `1000`
- `10000`

`Max Tracks Per Artist` and radio history controls were moved under this submenu from the top-level playback options menu.

### Playlist Generation Pipeline

Each `createXxxRadio` function follows this pattern:

```text
1. Fetch candidate tracks from server
2. filterOutHistoryTracks(_:)  — remove recently played
3. filterForArtistVariety(_:limit:maxPerArtist:)  — cap per-artist slots
4. Return up to `limit` tracks
```

Candidate fetch sizing:

- Standard behavior: over-fetch by `3x` for headroom before artist dedupe
- If `Max Tracks Per Artist` is `Unlimited` (`0`), use the requested playlist length directly and do not over-fetch

**Instant Mix / Similar** functions additionally:
1. Try to reuse the currently playing track as seed (if it belongs to the active server)
2. Fall back to fetching a random seed from the server
3. Call server's InstantMix/getSimilarSongs2 API with the seed

### Play History System

Each source has its own SQLite database in `~/Library/Application Support/NullPlayer/`:

| Source | Database | Class |
|--------|----------|-------|
| Subsonic | `subsonic_radio_history.db` | `SubsonicRadioHistory` |
| Jellyfin | `jellyfin_radio_history.db` | `JellyfinRadioHistory` |
| Emby | `emby_radio_history.db` | `EmbyRadioHistory` |
| Local | `local_radio_history.db` | `LocalRadioHistory` |

**Schema (Subsonic/Jellyfin/Emby):** `id`, `track_id`, `title`, `artist`, `album`, `server_id`, `played_at` (epoch Double), `normalized_key`

**Schema (Local):** `id`, `track_url`, `title`, `artist`, `album`, `played_at`, `normalized_key`

**Key methods:**
```swift
func recordTrackPlayed(_ track: Track)           // Insert/replace on track finish
func filterOutHistoryTracks(_ tracks: [Track]) -> [Track]  // Remove recently played
func fetchHistory() -> [XxxRadioHistoryEntry]    // For history page
func clearHistory()                              // Wipe database
var isEnabled: Bool                              // retentionInterval != .off
var historyPageURL: URL?                         // http://127.0.0.1:{httpPort}/xxx-radio-history
```

**Retention intervals:** Off / 2 Weeks / 1 Month (default) / 3 Months / 6 Months. Stored in UserDefaults (e.g. `"subsonicRadioHistoryInterval"`).

**Dedup logic:** Tracks are excluded if their `track_id` OR `normalized_key` (`"artist|title"`, lowercased) appears in history within the retention window **for the active server** (`server_id == currentServer.id`).

**Thread safety:** `recordTrackPlayed` is always called via `Task.detached(priority: .utility)` in `AudioEngine` (4 call sites: cast completion, local completion, crossfade, streaming crossfade) to keep SQLite I/O off the audio callback thread.

### History Web Pages

`LocalMediaServer` (port: `LocalMediaServer.httpPort` = 8765) serves per-source history pages:

| URL | Source |
|-----|--------|
| `/subsonic-radio-history` | Subsonic |
| `/jellyfin-radio-history` | Jellyfin |
| `/emby-radio-history` | Emby |
| `/local-radio-history` | Local files |

Pages are generated as self-contained HTML with a sortable table. The Played column uses `data-sort="{epoch}"` for correct numeric sort (not locale string sort).

Accessed via context menu: right-click → Options → `Radio History` → source-specific entry.

The context menu entry is shown whenever a server has **ever been configured** (not only while actively connected).

If `LocalMediaServer.start()` fails, an `NSAlert` is shown describing the error (not silently swallowed).

### Artist Variety Filtering

After history filtering, `filterForArtistVariety` caps tracks per artist:

```swift
func filterForArtistVariety(_ tracks: [Track], limit: Int, maxPerArtist: Int = 2) -> [Track]
```

Standard radio: `maxPerArtist = 2`. Instant Mix / Similar: `maxPerArtist = 1` (more variety).

### Race Condition Guards (Library Browser)

- **`LibraryBrowserModel.radioLoadTask`**: cancelled when source/mode changes before a new genre fetch begins. Result is discarded if source or browseMode changed while awaiting.
- **`LibraryBrowserActions.radioPlayTask`**: cancelled if user double-clicks another station before the previous radio generation completes. A generation also takes a `TrackVerb` play epoch (`supersedePendingPlays()`); its result loads only while `isCurrentPlay(_:)` still holds, so a track verb or a station started meanwhile wins. Every station start bumps it too: `RadioManager.play(station:)` is the one seam the browser, its menu, the CLI and MCP all call, and it calls `TrackVerb.supersedePendingPlays()`. A playlist station (`.pls`/`.m3u`) still resolving when a later play starts is dropped too. `RadioManager` owns the epoch of the current station start (`stationPlayEpoch`, set in `play(station:)` and `reactivateIfNeeded`), and reconnects keep it. A deferred start (playlist resolve or reconnect) acts only through `RadioManager.deferredStartAction`: an older start of the same station is ignored, and a non-radio play that superseded the owning start stops the station. Local radio does not change `currentStation`, so this epoch is the only way such a start is seen. MCP track plays claim their epoch before resolving their tracks, as `TrackVerb.run` does, so a late MCP resolve cannot supersede a newer browser radio. Each supersede posts `TrackVerb.playsSupersededNotification`,
on which `LibraryBrowserActions` cancels a superseded generation and ends its loading screen at once (unless a later load has started since, per `LibraryBrowserModel.loadCount`), rather than
when its `tracks()` returns (which can wait on a library scan).

---

## UI Integration

### Library Browser Radio Tab

The browser Radio tab has two behaviors:

- **Internet Radio source (`currentSource == .radio`)**:
  - Folder tree + active-folder station list
  - Columns: `Title | Genre | Rating` for station rows
  - Genre centered; rating centered
  - Folder context actions + station folder-membership submenu
- **Library radio sources (Plex/Subsonic/Jellyfin/Emby/Local)**:
  - Source-specific generated radio stations (Library/Genre/Decade/etc.)
  - Genre/category column centered in radio lists
  - Double-click to generate and play queue

Implemented once in `Windows/LibraryBrowser/` (`LibraryBrowserModel+Radio`, Plex's and Local's `build…RadioStationItems`, and `loadServerRadioStations` for Subsonic, Jellyfin and Emby, which lists `BrowsableRadioStation.stations(genres:)`, with `LibraryBrowserActions+Radio` for the station and folder actions); each browser view only draws the rows.

### Main Window Marquee

Priority order:
1. Error message
2. Video title (video playing)
3. Radio status/stream title (internet radio active)
4. Track title

---

## Testing Checklist

**Internet radio:**
- [ ] Add station with direct stream URL and with .pls/.m3u URL
- [ ] Add a cleartext `http://` station (e.g. Icecast on a custom port) → it actually plays, not just buffers forever (ATS regression guard, #255 / #310 — no CFNetwork `-1022`; clock advances past `0:00`)
- [ ] Metadata displays in marquee (ICY when present, Soma fallback when ICY absent)
- [ ] The song shows, and changes with the station's next one, in a skin of every family, the compact player bar and Control Center; stopping brings the station's name back, except in a Media Player skin that reads the title only from `openstatechange` (`Classic`, `pharaoh`), which keeps the last song; the station stays stopped in every skin
- [ ] HLS: a TS station (FIP, `https://stream.radiofrance.fr/fip/fip.m3u8?id=radiofrance`) and an ID3 packed-AAC one (`https://ais-sa1.streamon.fm/7000_48k.aac/playlist.m3u8`) play, the second showing its song titles; pause 40 s and resume keeps playing
- [ ] HLS fMP4 and AES-128: Apple's fMP4 sample (`https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/a1/prog_index.m3u8`, byte ranges, VOD) plays from its start; for encrypted live streams, serve local ones — `ffmpeg -re -f lavfi -i sine=… -c:a aac -f hls -hls_enc 1 -hls_enc_key <hex> -hls_enc_key_url key.bin live.m3u8` gives TS + AES-128 (ffmpeg cannot encrypt fMP4: encrypt its `.m4s` with `openssl enc -aes-128-cbc` and add an `#EXT-X-KEY` after the `#EXT-X-MAP`), and `-c:a aac_at -profile:a 4 -hls_segment_type fmp4` gives HE-AAC fMP4
- [ ] Per-song art: a station naming "Artist - Title" shows the song's cover in the Art window, and it changes with the song
- [ ] Stop → no auto-reconnect; disconnect network → auto-reconnect attempts
- [ ] Cast to Sonos, time resets to 0:00
- [ ] Folder tree renders in both Modern and Plex browsers
- [ ] Create/rename/delete manual folder; station membership toggles correctly
- [ ] Rating stars persist across relaunch; clicking selected star clears rating
- [ ] Editing station URL migrates rating/folder membership

**Library radio:**
- [ ] Subsonic/Jellyfin/Emby radio tab loads genres and decade stations
- [ ] Double-click station → playlist fills with correct tracks
- [ ] After playing through tracks, history filters them out on next session
- [ ] Rapid tab switches → no stale results applied
- [ ] Double-click another station quickly → no duplicate playlist clears
- [ ] Playback Options has a single `Radio History` submenu with source-specific entries
- [ ] History menu visible after disconnecting server (not only while connected)
- [ ] History page sorts Played column correctly (newest last when ↑)
- [ ] Starred radio respects current music folder selection

## Implementation Gotchas

### App Transport Security — cleartext HTTP streams need `NSAllowsArbitraryLoads` **alone**

Internet radio plays through the **AudioStreaming** library, which fetches the stream over **`URLSession`** (not AVFoundation). ATS therefore applies to it. The ATS exception key `NSAllowsArbitraryLoadsForMedia` only covers **AVFoundation** media loads — it does **not** cover `URLSession`. With only that key set, every cleartext `http://` station was silently blocked: the stream stayed in `bufferring` at `progress 0.0` and never reached `playing`, while `https://` stations worked.

`Sources/NullPlayer/Resources/Info.plist` sets `NSAllowsArbitraryLoads` so http-only Icecast/SHOUTcast stations connect (issue #255). Radio stations are arbitrary user-supplied hosts, so `NSExceptionDomains` can't be enumerated — arbitrary loads is the correct key.

**`NSAllowsArbitraryLoads` MUST be the ONLY key in the `NSAppTransportSecurity` dict (issue #310).** On macOS 10.12+, if you pair it with *any* granular key — `NSAllowsLocalNetworking`, `NSAllowsArbitraryLoadsForMedia`, or `NSAllowsArbitraryLoadsInWebContent` — the system **ignores `NSAllowsArbitraryLoads`** and honors only the granular keys. In #310, a co-present `NSAllowsLocalNetworking` (it had been added for casting) silently re-enabled ATS for public hosts: cleartext radio failed with CFNetwork **`-1022`** ("requires a secure connection") even though the global key was `true`, while local-network casting kept working (so it looked fine). The library fires `didStartPlaying` optimistically before the data task dies, so the UI shows "connected" but the clock never advances past `0:00`. Fix was to **delete `NSAllowsLocalNetworking`** — `NSAllowsArbitraryLoads` alone is a superset that already permits local-network casting (Sonos/Chromecast/DLNA), so nothing regressed. Do not re-add any granular ATS key.

**MAS note:** `NSAllowsArbitraryLoads` requires a justification in App Store review notes (media player playing user-provided HTTP-only radio streams). Both `build_dmg.sh` and `build_mas.sh` copy this same Info.plist to the bundle's top-level `Contents/Info.plist` (`scripts/lib/assemble_app.sh`), which is the plist CFNetwork reads for ATS. Do **not** rely on the symptom "`.mp3` works / others fail" — that is a scheme coincidence (http vs https), not a format issue. **Debug caveat:** `kill_build_run.sh` runs the bare `swift build` executable, not an `.app` bundle, so its ATS behavior does not match a shipped build — verify ATS against `dist/NullPlayer.app` (built by `build_dmg.sh`).

### State Management — Use `stopLocalOnly()` not `stop()`

`loadTracks()` must use `stopLocalOnly()` instead of `stop()` when loading radio content. Calling `stop()` triggers `RadioManager.stop()` which clears state and breaks auto-reconnect/metadata. The `isRadioContent` check detects radio by matching track URL with `currentStation.url`.

### Metadata Fallback — `effectiveStreamTitle`

`RadioManager` publishes `effectiveStreamTitle` (ICY `currentStreamTitle` first, SomaFM `currentSomaLastPlaying` fallback). UI should listen to `streamMetadataDidChangeNotification`, not raw ICY-only fields.

### Ratings and Folders Are URL-Keyed

Ratings and folder membership are keyed by station URL (not station UUID). `RadioManager.updateStation` must migrate URL references via `moveRating(fromURL:toURL:)` and `foldersStore.moveStationURLReferences(from:to:)`; `removeStation` must purge both stores.

### Playlist URL Resolution — Check `isCasting` Inside Async Callback

When resolving `.pls`/`.m3u` URLs, check `CastManager.shared.isCasting` fresh inside the async callback, not captured before the network request (up to 10s timeout). User may start casting during resolution.


## Credential-safe logging

Use the shared URL and error-string helpers described in
[audio-system — Credential-safe logging](../audio-system/SKILL.md#credential-safe-logging).
Do not log raw authenticated URLs or credentials; pass response bodies
through the helper rather than omitting them.
