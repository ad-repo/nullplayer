# Sonos Artwork Debugging - Attempted Approaches

> **STALE - historical only.** Symbols like `registerRemoteArtwork` and
> `directArtworkURL` no longer exist. Current artwork lookup uses
> `PlexManager.artworkURL(...)` and equivalent server-manager artwork helpers.
> Do not apply any "should be reverted" instructions in this file; they no
> longer describe the finalized codebase.

This document describes all approaches tried to fix Sonos artwork display when casting from NullPlayer. None of these approaches worked.

## Measured 2026-12-15: the Sonos app never loads artwork sent over UPnP

A standalone script (no app) sent "gym 2" (a SYMFONISK stereo pair, Sonos firmware 97.1, coordinator
192.168.0.196) NullPlayer's own `SetAVTransportURI` DIDL-Lite for a track served from the Mac, read
back `GetPositionInfo` and `GetMediaInfo`, and logged every HTTP request to the Mac by client
address, while the maintainer watched the gym's now-playing screen in the Sonos app.

| Round | URI scheme | `albumArtURI` sent | What the speaker kept | Art in the app |
|---|---|---|---|---|
| 1 | `http` | `http://<mac>:8799/art.jpg` (LAN) | ours, unchanged | none |
| 2 | `http` | `/getaa?s=1&u=<track URL>` (the speaker's own; the file has a cover) | ours, unchanged | none |
| 3 | `http` | a public HTTPS image (Wikimedia) | ours, unchanged | none |
| 4 | `x-rincon-mp3radio:` | the LAN image | its own: title = file name, no art | none |
| 5 | `x-rincon-mp3radio:` | the public HTTPS image | its own: title = file name, no art | none |

- Over `http`, the speaker stores our DIDL-Lite verbatim and the app shows its title ("Funkorama"):
  the metadata arrives and is read.
- **No image was ever requested**, from the speaker, the phone or anywhere: the app does not try to
  load `albumArtURI` for a `SetAVTransportURI` source. Every approach below changed what was sent, so
  none could have worked. Neither reachability (a public HTTPS image) nor the speaker's own `/getaa`
  path changed that.
- The radio scheme replaces the track metadata with the speaker's own (the file name, no art).
- Plexamp is no comparison: it plays through Sonos's Plex music-service integration, where Sonos
  fetches the metadata itself, not through `SetAVTransportURI`.

### What a supported route needs

Sonos documents artwork for third-party playback through its **Control API** with a **cloud queue**:
the track object's `imageUrl` ("absolute Internet-based ... and not require authorization", JPG or
PNG, at most 1024 characters). Per docs.sonos.com (read 2026-12-15):

- **A control integration** created in the integration manager (developer.sonos.com): a client
  credential key (`client_id`) and secret. Its OAuth redirect URL must be **HTTPS and publicly
  routable**; localhost and custom schemes are not allowed, so a desktop app needs a hosted page.
- **The user's consent** by OAuth 2.0 (authorization code, scope `playback-control-all`, access
  tokens expire after 24 hours, refreshed with the refresh token). The code-for-token exchange uses
  the secret, so it belongs on a server, not in a shipped app.
- **Every command through the Sonos cloud** (`https://api.ws.sonos.com/control/api/v1/`); no local
  path is documented.
- **A cloud queue server** (`GET /context`, `/itemWindow`, `/version`) that the players call **over
  HTTPS with a certificate from a well-known CA**. The about page says the Cloud Queue API "is
  available for content integrations only" (Sonos's music-service partner programme), which may rule
  it out for a control integration: unconfirmed.
- `loadStreamUrl`, the simpler command, takes radio and live streams only, with station metadata.

Unanswered by the docs: whether an integration needs Sonos's review before others can use it,
whether a cloud queue may serve LAN media URLs, and the terms for an open-source desktop app.

### Hosting it on a free Cloudflare account (assessed 2026-12-15, not built)

The server half fits the free tier; the Sonos half is the open question.

| Sonos needs | Free Cloudflare |
|---|---|
| HTTPS, publicly routable OAuth redirect | a Worker or Pages Function on the maintainer's domain |
| Token exchange and refresh with the secret | a Worker holding the secret as a Worker secret; the app never sees it |
| Control API calls | none: the app calls `api.ws.sonos.com` itself with the user's token |
| Cloud queue server, HTTPS with a trusted CA | a Worker (Cloudflare's certificate); the app pushes the queue to D1 or a Durable Object (KV's free writes are too few) |
| `imageUrl`, Internet-reachable | R2 or the Worker serving covers the app uploads: the user's album art leaves the LAN |
| `mediaUrl` | stays on the Mac (LAN), if Sonos accepts a LAN URL (undocumented); not proxied through the free tier |

Free-tier limits quoted from memory, to be checked: about 100,000 Worker requests a day at about
10 ms CPU each. Not settled by hosting: whether a control integration may use `loadCloudQueue`
(content integrations only, per the docs), whether a new integration needs Sonos's review, and that
every user's Sonos sign-in and queue would pass through the maintainer's account and key.

**The first step, if this is picked up:** a free Sonos control integration, a bare cloud queue Worker
serving one hard-coded track (LAN audio, a public cover), and one `loadCloudQueue` on a test room.
If Sonos accepts it and the cover shows, the rest is engineering. Deferred by the maintainer
(2026-12-15).

## Problem Statement

When casting audio to Sonos from NullPlayer, the artwork does not appear in the Sonos app, even though:
- The artwork URL is valid and accessible in a browser
- The DIDL-Lite metadata contains the `<upnp:albumArtURI>` element
- Plexamp (official Plex app) successfully displays artwork on the same Sonos speakers

## Background

The casting flow:
1. `CastManager.castTrack()` calls `getArtworkURL(for: track)` to get artwork URL
2. Creates `CastMetadata` with the artwork URL
3. `CastMetadata.toDIDLLite()` generates DIDL-Lite XML including `<upnp:albumArtURI>`
4. `UPnPManager.cast()` sends SOAP `SetAVTransportURI` with the DIDL-Lite as `CurrentURIMetaData`
5. Sonos receives the metadata but never requests the artwork URL

## Approaches Tried

### Approach 1: Fix the `findPlexTrack()` stub (Initial implementation)

**Problem**: `CastManager.findPlexTrack()` always returned `nil`, so artwork URL was never populated.

**Solution**: Added `artworkThumb` property to `Track` model and populated it from Plex/Subsonic track conversion.

**Files modified**:
- `Sources/NullPlayerCore/Models/Track.swift` - Added `artworkThumb: String?` property
- `Sources/NullPlayer/Data/Models/Track.swift` - Added `artworkThumb: String?` property  
- `Sources/NullPlayer/Plex/PlexManager.swift` - Pass `plexTrack.thumb` to `artworkThumb` in `convertToTrack()`
- `Sources/NullPlayer/Subsonic/SubsonicManager.swift` - Pass `song.coverArt` to `artworkThumb` in `convertToTrack()`
- `Sources/NullPlayer/Casting/CastManager.swift` - Created `getArtworkURL(for:)` helper, removed dead `findPlexTrack()`
- `Sources/NullPlayer/Audio/AudioEngine.swift` - Preserve `artworkThumb` when recreating Track

**Result**: Artwork URL now generated correctly, but still not displayed in Sonos app.

---

### Approach 2: Fix DIDL-Lite XML whitespace/formatting

**Problem**: The multiline Swift strings in `toDIDLLite()` included indentation whitespace that could confuse XML parsers.

**Solution**: Changed from multiline string literals to single-line concatenation:

```swift
// Before (with whitespace from indentation):
var didl = """
<DIDL-Lite xmlns="...">
<item id="1" parentID="0" restricted="1">
...
"""

// After (no extra whitespace):
var didl = "<DIDL-Lite xmlns=\"...\">"
didl += "<item id=\"1\" parentID=\"0\" restricted=\"1\">"
...
```

**Files modified**:
- `Sources/NullPlayer/Casting/CastDevice.swift` - Rewrote `toDIDLLite()` to use string concatenation

**Result**: Fixed the spinning play button issue in Sonos app, but artwork still not displayed.

---

### Approach 3: Use simpler Plex artwork URL (direct thumb path)

**Problem**: The Plex transcode URL had multiple query parameters that get XML-escaped:
```
http://192.168.0.102:32400/photo/:/transcode?url=...&width=300&height=300&minSize=1&X-Plex-Token=...
```

When XML-escaped, all `&` become `&amp;`, potentially confusing Sonos.

**Solution**: Use direct thumb path with only the auth token:
```
http://192.168.0.102:32400/library/metadata/123/thumb/456?X-Plex-Token=...
```

**Files modified**:
- `Sources/NullPlayer/Plex/PlexServerClient.swift` - Added `directArtworkURL(thumb:)` method
- `Sources/NullPlayer/Plex/PlexManager.swift` - Added `directArtworkURL(thumb:)` wrapper
- `Sources/NullPlayer/Casting/CastManager.swift` - Changed to use `directArtworkURL()`

**Result**: Simpler URL generated, but artwork still not displayed.

**Verification**: User confirmed the direct URL works when pasted in browser.

---

### Approach 4: Add DLNA namespace and profileID attribute

**Problem**: Some UPnP implementations require DLNA-specific attributes on albumArtURI.

**Solution**: Added DLNA namespace and profile attribute:
```xml
<DIDL-Lite xmlns="..." xmlns:dlna="urn:schemas-dlna-org:metadata-1-0/">
...
<upnp:albumArtURI dlna:profileID="JPEG_TN">http://...</upnp:albumArtURI>
```

**Files modified**:
- `Sources/NullPlayer/Casting/CastDevice.swift` - Added DLNA namespace, added `dlna:profileID="JPEG_TN"` attribute

**Result**: No change, artwork still not displayed.

---

### Approach 5: Use Plex transcode endpoint with manually constructed URL

**Problem**: Maybe the direct thumb URL returns wrong image format/size.

**Solution**: Go back to transcode endpoint but build URL string manually to avoid URLComponents encoding:
```swift
let urlString = "\(baseURL)/photo/:/transcode?url=\(encodedThumb)&width=300&height=300&minSize=1&X-Plex-Token=\(authToken)"
```

**Files modified**:
- `Sources/NullPlayer/Plex/PlexServerClient.swift` - Modified `directArtworkURL()` to use transcode endpoint with manual URL construction

**Result**: No change, artwork still not displayed.

---

### Approach 6: Proxy artwork through LocalMediaServer

**Problem**: Maybe Sonos has issues with complex Plex URLs or authentication.

**Solution**: Fetch artwork from Plex server, store locally, serve via LocalMediaServer with simple URL:
```
http://192.168.0.218:8765/artwork/abc123.jpg
```

No query parameters, no authentication needed for Sonos.

**Files modified**:
- `Sources/NullPlayer/Casting/LocalMediaServer.swift` - Added `registerRemoteArtwork(from:)` method that:
  1. Fetches image from remote URL (Plex/Subsonic)
  2. Stores in memory with unique token
  3. Returns simple local HTTP URL
- `Sources/NullPlayer/Casting/CastManager.swift` - Changed `getArtworkURL()` to proxy through LocalMediaServer

**Result**: Simple URL generated (e.g., `http://192.168.0.218:8765/artwork/6FF0DC334C3D4439.jpg`), confirmed in DIDL-Lite, but Sonos never requests it. No "Received artwork request" in logs.

---

### Approach 7: Remove DLNA profileID attribute

**Problem**: The `dlna:profileID` attribute might be causing Sonos to ignore the element.

**Solution**: Remove the attribute, use simple `<upnp:albumArtURI>url</upnp:albumArtURI>`

**Files modified**:
- `Sources/NullPlayer/Casting/CastDevice.swift` - Removed `dlna:profileID` attribute

**Result**: No change, Sonos still doesn't request the artwork.

---

### Approach 8: Change element order and remove DLNA namespace

**Problem**: Maybe Sonos expects specific element ordering in DIDL-Lite.

**Solution**: 
1. Move `<upnp:albumArtURI>` BEFORE `<res>` element
2. Remove DLNA namespace entirely
3. Don't XML-escape the artwork URL (it's a simple URL)

**Files modified**:
- `Sources/NullPlayer/Casting/CastDevice.swift` - Reordered elements, removed DLNA namespace

**Result**: No change, artwork still not displayed.

---

## Key Observations

1. **Artwork URL is valid**: User confirmed URLs work in browser
2. **DIDL-Lite contains albumArtURI**: Verified in logs, element is present with correct URL
3. **Sonos never requests artwork**: No HTTP request to LocalMediaServer for artwork
4. **Audio plays correctly**: Only artwork is missing
5. **Plexamp works**: Same Sonos speakers display artwork from Plexamp

## Remaining Investigation Ideas

1. **Capture Plexamp's SOAP request**: Use Wireshark/mitmproxy to see exactly what DIDL-Lite Plexamp sends
2. **Check Sonos firmware version**: Maybe artwork requires newer firmware
3. **Try different Sonos models**: User has multiple rooms, maybe some work
4. **Check if Sonos caches metadata**: Maybe old cached data without artwork
5. **Sonos-specific metadata format**: Research if Sonos uses proprietary extensions
6. **Check the SOAP request escaping**: The DIDL-Lite gets XML-escaped when embedded in SOAP - maybe double-escaping issue
7. **Try different UPnP class**: Maybe `object.item.audioItem` instead of `object.item.audioItem.musicTrack`
8. **Check res element attributes**: Maybe Sonos needs specific protocolInfo format

## Current State of Files

The following files have modifications that should be reverted:
- `Sources/NullPlayer/Casting/CastDevice.swift` - DIDL-Lite generation changes
- `Sources/NullPlayer/Casting/CastManager.swift` - getArtworkURL with LocalMediaServer proxy
- `Sources/NullPlayer/Casting/LocalMediaServer.swift` - registerRemoteArtwork method
- `Sources/NullPlayer/Plex/PlexServerClient.swift` - directArtworkURL method
- `Sources/NullPlayer/Plex/PlexManager.swift` - directArtworkURL wrapper
- `Sources/NullPlayer/Casting/UPnPManager.swift` - Debug logging (artworkURL, DIDL-Lite)

The following files have working changes that should be KEPT:
- `Sources/NullPlayerCore/Models/Track.swift` - artworkThumb property
- `Sources/NullPlayer/Data/Models/Track.swift` - artworkThumb property
- `Sources/NullPlayer/Plex/PlexManager.swift` - artworkThumb in convertToTrack (KEEP this part)
- `Sources/NullPlayer/Subsonic/SubsonicManager.swift` - artworkThumb in convertToTrack
- `Sources/NullPlayer/Audio/AudioEngine.swift` - artworkThumb preservation
- `skills/sonos-casting/SKILL.md` - Documentation for artwork (can keep or remove)
