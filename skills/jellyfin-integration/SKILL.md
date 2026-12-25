---
name: jellyfin-integration
description: Jellyfin API, authentication flow, rating scale, streaming, scrobbling, and video playback. Use when working on Jellyfin integration, library browsing, playback reporting, or video casting.
---

# Jellyfin Integration

NullPlayer supports Jellyfin media servers for music streaming, video playback (movies and TV shows), browsing, and scrobbling.

## Architecture

| File | Purpose |
|------|---------|
| `Jellyfin/JellyfinModels.swift` | Domain models (Server, Artist, Album, Song, Playlist, Movie, Show, Season, Episode) and API DTOs |
| `Jellyfin/JellyfinServerClient.swift` | HTTP client for Jellyfin REST API (music + video) |
| `Jellyfin/JellyfinManager.swift` | Singleton managing connections, caching, and track conversion (music + video) |
| `Jellyfin/JellyfinPlaybackReporter.swift` | Song start, progress and stop reports; the server counts the play from them (no scrobble) |
| `Jellyfin/JellyfinVideoPlaybackReporter.swift` | Video scrobbling with periodic timeline updates |
| `Jellyfin/JellyfinLinkSheet.swift` | Server add/edit/manage UI dialogs |

## Authentication

All requests include header: `Authorization: MediaBrowser Client="NullPlayer", Device="Mac", DeviceId="{uuid}", Version="1.0"`. After auth, the access token is appended to that same header as `, Token="{accessToken}"`.

- **Use only the non-legacy token forms.** The server's `EnableLegacyAuthorization` setting gates
  the `X-Emby-Token`, `X-MediaBrowser-Token` and `X-Emby-Authorization` headers, the `api_key`
  query parameter and the `Emby` auth scheme name. It arrived in 10.11 defaulting on; 12.0 defaults
  it off and a migration turns it off on upgrade, so a legacy token gets a 401. The forms that
  always work (10.8 onward) are `Token="…"` in the `MediaBrowser` header and the `ApiKey` query
  parameter. The symptom is a browser connection error (log:
  `JellyfinManager: Background connection failed: Authentication failed - check username and
  password`) while the link sheet's **Test** passes — Test only calls `AuthenticateByName`, which
  carries no token.
- **Stream URLs do not need the token on 12.0.** `/Audio/{id}/stream` and `/Videos/{id}/stream`
  carry no `[Authorize]`, so a stream plays even when its token is ignored. A stream test is
  therefore not evidence that a token form is accepted; test an authenticated endpoint.

- **Auth**: `POST /Users/AuthenticateByName`
  - Body: `{"Username":"x","Pw":"y"}`
  - Returns JSON with `AccessToken` and `User.Id`
  - The access token is stored in keychain

- **Ping**: `GET /System/Ping` (returns 200 if server is reachable)

## Library Browsing

- **All libraries/views**: `GET /Users/{userId}/Views`
  - `fetchMusicLibraries()` returns all views (no `CollectionType` filtering).
  - `fetchVideoLibraries()` uses the same endpoint but filters out non-video library types (`music`, `musicvideos`, `books`, `photos`, `playlists`, `livetv`).
- **Artists**: `GET /Artists/AlbumArtists?parentId={libId}&userId={userId}&Recursive=true&SortBy=SortName&Fields=PrimaryImageAspectRatio,Genres`
  — the server sends no album count for an artist: its `ChildCount` is the **song** count
  (Slayer read 243 for 19 albums) and `Fields=ItemCounts` adds no `AlbumCount` to this list. The
  browser's Albums column therefore comes from the album list: `JellyfinManager` runs
  `countingAlbums(_:)` (`Utilities/ArtistAlbumCount.swift`, shared with the other server) over
  it, crediting every `AlbumArtists` entry, on preload and in both `fetchArtists` paths. Search
  artists are not counted; their rows hide a 0 count.
- **Albums**: `GET /Users/{userId}/Items?parentId={libId}&IncludeItemTypes=MusicAlbum&Recursive=true&Fields=PrimaryImageAspectRatio,ProductionYear,Genres`
  (without `Genres` the browser's album Genre column was blank on every row)
- **Artist albums**: `GET /Users/{userId}/Items?AlbumArtistIds={artistId}&IncludeItemTypes=MusicAlbum` —
  `fetchAlbums(forArtistID:)`, one request (the artist item itself is not fetched)
- **Album tracks**: `GET /Users/{userId}/Items?parentId={albumId}&IncludeItemTypes=Audio`
- **Playlists**: `GET /Users/{userId}/Items?IncludeItemTypes=Playlist&Recursive=true`
- **Search**: `GET /Items?searchTerm={q}&IncludeItemTypes=Audio,MusicAlbum,MusicArtist,Movie,Series,Episode`
  — one `Limit=50` shared by every item type, and `searchTerm` matches item names only, so an
  artist's albums appear only when titled like the query. `JellyfinManager.searchWithArtistAlbums`
  (Search tab, `--search-albums`) merges each matched artist's `fetchAlbums(forArtist:)` list
  through `SearchArtistAlbumMerge` (first 10 artists, deduped by album id); plain `search` does not
  fan out, for callers that use only the songs.

## Video Browsing

- **Video libraries**: same `GET /Users/{userId}/Views` endpoint, filtered to exclude non-video `CollectionType` values
- **Movies**: `GET /Users/{userId}/Items?parentId={libId}&IncludeItemTypes=Movie&MediaTypes=Video`
  - `MediaTypes=Video` excludes non-video files
- **Series**: `GET /Users/{userId}/Items?parentId={libId}&IncludeItemTypes=Series`
- **Seasons**: `GET /Shows/{seriesId}/Seasons?userId={userId}`
- **Episodes**: `GET /Shows/{seriesId}/Episodes?userId={userId}&seasonId={seasonId}&MediaTypes=Video`

## Streaming

- **Audio Stream**: `GET /Audio/{itemId}/stream?static=true&ApiKey={token}`
- **Video Stream**: `GET /Videos/{itemId}/stream?static=true&ApiKey={token}`
  - Note: Uses `/Videos/` path, not `/Audio/`

## Images

- **Image**: `GET /Items/{itemId}/Images/Primary?maxHeight={size}&maxWidth={size}&tag={imageTag}`
  - `imageTag` is from `ImageTags.Primary` in the item response
- **A song's cover is usually its album's.** A song with no `ImageTags.Primary` of its own
  (146 of 400 sampled) answers 404/500 for its own image. A `Track`'s `artworkThumb` is therefore the *item id*
  whose image to fetch — `JellyfinSong.artworkItemId`: the song's own id when it has a picture, else
  its `AlbumId` — and every track-art consumer fetches that id with no tag (`Track.serverArtworkURL(size:)` resolves a track's cover for every server). Every other
  model — album, artist, playlist, film, show, season, episode — has an `artworkItemId` too: its own id
  when it has a picture, else nil (no request). Both Library Browsers fetch every item's art through
  that id, untagged, in `itemArtwork(for:)` — after a picture the user set for an artist, keyed
  `jellyfin:<serverId>:<artistId>` (`local-library` § *Local Artwork*, **Picture overrides**).

## User Actions

- **Favorite**: `POST /Users/{userId}/FavoriteItems/{itemId}` (add), `DELETE` (remove)
- **Rate**: `POST /Users/{userId}/Items/{itemId}/Rating?likes=true`
- **Scrobble**: `POST /Users/{userId}/PlayedItems/{itemId}`

## Playback Reporting

- **Start**: `POST /Sessions/Playing`
  - Body: `{"ItemId":"{id}","CanSeek":true,"PlayMethod":"DirectStream"}`

- **Progress**: `POST /Sessions/Playing/Progress`
  - Body: `{"ItemId":"{id}","PositionTicks":{ticks},"IsPaused":false}`

- **Stopped**: `POST /Sessions/Playing/Stopped`
  - Body: `{"ItemId":"{id}","PositionTicks":{ticks}}`

## Rating Scale

Jellyfin `UserData.Rating` is 0-100%. The app uses 0-10 internal scale.

Mapping:
- `jellyfin_rating = internal_rating * 10`
- `internal_rating = jellyfin_rating / 10`
- Each star = 20%

## Ticks

Jellyfin uses ticks for duration/position: 1 tick = 10,000 nanoseconds = 0.00001 seconds.

Convert: `ticks = seconds * 10_000_000`

## Track Identification

Jellyfin tracks in the playlist are identified by:
- `track.jellyfinId` — the Jellyfin item UUID
- `track.jellyfinServerId` — which Jellyfin server the track belongs to

## Scrobbling

`JellyfinPlaybackReporter` **never scrobbles a song**; the server counts it. Read from the server's
source on 2026-12-24. The first rule was also measured that day on a server that counts at the start: one play
per song, played to the end, crossfaded, cast to Sonos, or stopped after 10 s. The second was not measured:
- Up to 12.4, the start report adds the play. `PlayedItems` without a `datePlayed` only raises the count to 1.
- After 12.4 (`master`, 536ed7d02), the stop report adds it, past 90%. A `PlayedItems` at 50% took a
  first play from 0 to 1 and the stop then to 2.

So every start needs its stop, and a stray start counts a play. What it sends:
- Reports "now playing" immediately on track start (via `POST /Sessions/Playing`)
- Reports progress periodically (via `POST /Sessions/Playing/Progress`)
- Reports stopped on track end/stop, or when the next song starts (via `POST /Sessions/Playing/Stopped`).
  A crossfade stops the outgoing song whatever the incoming source; a cast stops the finished song
  once the next one is cast (`castFollowingTrack`), so a repeat-one recast starts a new play and a failed cast doesn't. Reports to one server go out in the order
  they were made, one after another; a slow server holds back no other. A song's stop is sent only when its start was

## Video Playback Reporter

`JellyfinVideoPlaybackReporter` follows the shared video reporting rules (`video-playback` § *Server progress reporting*). The API side:
- Timeline updates via `POST /Sessions/Playing/Progress` with `PositionTicks`
- Tracks pause/resume state with `IsPaused` flag
- Uses ticks (1 tick = 100ns, `seconds × 10_000_000`) for Jellyfin API

## Library Selection

Jellyfin can have multiple libraries of any type. `JellyfinManager` maintains separate current selections for music and video content.

### Music Library Selection
- `musicLibraries: [JellyfinMusicLibrary]` — all server views (unfiltered)
- `currentMusicLibrary: JellyfinMusicLibrary?` — nil means "all libraries"
- `selectMusicLibrary(_ library:)` — set specific library, clears cache, triggers preload
- `clearMusicLibrarySelection()` — resets to nil (all libraries), clears cache, triggers preload
- Posts `musicLibraryDidChangeNotification` from `currentMusicLibrary` `didSet`
- Persisted via `JellyfinCurrentMusicLibraryID` UserDefaults key
- Auto-selection on connect: saved ID → auto-select if only one library → nil (all)

### Video Library Selection
- `videoLibraries: [JellyfinMusicLibrary]` — all server views (unfiltered)
- `currentMovieLibrary: JellyfinMusicLibrary?` — nil means "all libraries"
- `currentShowLibrary: JellyfinMusicLibrary?` — nil means "all libraries"
- `selectMovieLibrary(_ library: JellyfinMusicLibrary?)` — accepts nil to clear
- `selectShowLibrary(_ library: JellyfinMusicLibrary?)` — accepts nil to clear
- Posts `videoLibraryDidChangeNotification` from both `didSet` observers
- Persisted via `JellyfinCurrentMovieLibraryID` / `JellyfinCurrentShowLibraryID`
- Auto-selection on connect: saved ID → hint by `collectionType` ("movies"/"tvshows") → single library fallback

### Library Browser UI
The status bar "Lib:" zone is **browse-mode-aware**:
- Music tabs (Artists/Albums/Tracks/Plists) → shows `currentMusicLibrary`, click opens music library menu
- Movies tab → shows `currentMovieLibrary`, click opens video library menu
- Shows tab → shows `currentShowLibrary`, click opens video library menu
- "All" is shown and selectable when no specific library is chosen
- Notifications: browser observes `musicLibraryDidChangeNotification` and `videoLibraryDidChangeNotification` and reloads relevant cached content

## Artist Expansion Performance

When expanding a Jellyfin artist in the library browser (`LibraryBrowserModel+Expand`, shared by every browser view), albums are resolved from the preloaded cache (`jellyfin.albums`) by filtering on `artistId`, making expansion instant. Network fallback only occurs if the cache has no matching albums.

**Important**: Expand tasks must use `Task.detached` (not `Task { }`) to avoid inheriting cancellation state from the calling context. Inherited cancellation can surface as Jellyfin request failures like `NSURLErrorDomain Code=-999 "cancelled"` during artist expansion.

## Large Library Performance Notes

Jellyfin can load noticeably slower than Emby/Plex/Subsonic on very large libraries due to server-side cost of deep recursive item queries (`Recursive=true`) over large datasets.

Current app-side mitigations:
- `JellyfinServerClient` uses smaller pagination (`1000`) for artists/albums/movies/shows and guards against repeated pages to avoid long/hanging scans.
- `JellyfinManager.preloadLibraryContent()` is music-focused (artists/albums/playlists) so initial browse readiness is not blocked by movie/show scans.
- Artist views in both modern/classic render artists first, then warm `cachedJellyfinAlbums` asynchronously in background.
- `performRequest` emits slow-request logs for endpoint-level diagnostics on real servers.

## Casting

Jellyfin tracks support casting to Sonos, Chromecast, and DLNA devices:
- Sonos requires proxy (like Subsonic) — `needsJellyfinProxy` flag
- Artwork is loaded via `JellyfinManager.shared.imageURL()`
- Stream URLs use the `ApiKey` query parameter, not header auth

### Content Type Detection for Sonos Casting

Jellyfin (and Subsonic) streaming URLs use paths like `/Audio/{id}/stream` with no file extension. This means `CastManager.detectAudioContentType(for:)` defaults to `audio/mpeg`, which is wrong for FLAC/WAV/etc.

**Fix**: `CastManager.prepareProxyURL(for:device:)` handles this with a multi-layer strategy:
1. Use `track.contentType` if available (set by `JellyfinManager.convertToTrack()` from the `Container` field)
2. If nil, send a HEAD request to the upstream URL and read the `Content-Type` response header
3. Pass the detected content type to both the proxy registration and the DIDL-Lite metadata
4. Fall back to `detectAudioContentType(for:)` only as a last resort

**State restoration**: `SavedTrack.contentType` persists the MIME type across app restarts.

### Video Casting

Jellyfin movies and episodes can be cast to video-capable devices (Chromecast, DLNA TVs):
- `CastManager.castJellyfinMovie(_:to:startPosition:)` — cast a movie
- `CastManager.castJellyfinEpisode(_:to:startPosition:)` — cast an episode
- Stream URL uses `/Videos/{id}/stream?static=true&ApiKey={token}`

## Credential Storage

Jellyfin credentials are stored using `KeychainHelper`:
- Key: `jellyfin_servers`
- Stores: `[JellyfinServerCredentials]` (includes access token and userId)
- Uses the macOS login keychain with a permissive `SecAccessCreate` ACL. Do NOT add `kSecUseDataProtectionKeychain` or `kSecAttrAccessible` — they require entitlements that ad-hoc signed DMG builds don't have and cause `-34018 errSecMissingEntitlement`.

## State Persistence

- Current server ID: `JellyfinCurrentServerID` (UserDefaults)
- Current music library ID: `JellyfinCurrentMusicLibraryID` (UserDefaults) — nil = all libraries
- Current movie library ID: `JellyfinCurrentMovieLibraryID` (UserDefaults) — nil = all libraries
- Current show library ID: `JellyfinCurrentShowLibraryID` (UserDefaults) — nil = all libraries
- Playlist tracks with `jellyfinId`/`jellyfinServerId` are saved/restored by `AppStateManager`

## Implementation Gotchas

### Large Library Slowness

Jellyfin can be slower than Emby/Plex/Subsonic on very large libraries when handling deep `Recursive=true` item queries with large page scans. App-side mitigations:
- Use smaller page sizes (`1000`) with duplicate-page guards to avoid long/hanging scans
- Keep preload music-focused (`artists/albums/playlists`) so initial browser load is not blocked by video library scans
- In both classic and modern artist views, render artists first and warm albums cache in background
- Log slow Jellyfin API requests in `JellyfinServerClient.performRequest` for endpoint-level diagnosis

### Library Selector Is Browse-Mode-Aware

The "Lib:" click zone in every browser view (`LibraryBrowserActions.libraryMenu()`) shows a music library picker in music tabs (Artists/Albums/Tracks/Plists) and a video library picker in Movies/Shows tabs. `JellyfinManager` has separate `currentMusicLibrary`, `currentMovieLibrary`, and `currentShowLibrary` — each posts its own notification (`musicLibraryDidChangeNotification`, `videoLibraryDidChangeNotification`). `fetchMusicLibraries()` and `fetchVideoLibraries()` both return ALL views without `CollectionType` filtering. `selectMovieLibrary(_:)` and `selectShowLibrary(_:)` accept `nil` to show all.

### Streaming URL Content Type (Sonos)

Jellyfin streaming URLs (`/Audio/{id}/stream`) have no file extension, so `detectAudioContentType(for:)` defaults to `audio/mpeg`. This breaks Sonos casting for non-MP3 formats and can let high-resolution lossless tracks bypass format filtering. Always prefer `Track.contentType` (set by the server client from API metadata) or upstream HEAD detection via `prepareProxyURL()`. Preserve `sampleRate` from Jellyfin metadata too: strict Sonos compatibility rejects extensionless FLAC/WAV above 48 kHz, and rejects unknown-rate FLAC/WAV conservatively when no sample rate is available. The `SavedTrack.contentType` field preserves MIME type across app restarts.


## Credential-safe logging

Use the shared URL and error-string helpers described in
[audio-system — Credential-safe logging](../audio-system/SKILL.md#credential-safe-logging).
Do not log raw authenticated URLs or credentials; pass response bodies
through the helper rather than omitting them.
