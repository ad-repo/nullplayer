---
name: lyrics
description: The Lyrics window — the playing track's lyrics from the media server, a .lrc beside the file, the file's lyrics tag or (opt-in) LRCLIB, with timed LRC lines and Enhanced LRC words followed live. Use when working on the Lyrics window, LyricsProvider, LRC parsing, a server's lyrics fetch, the LRCLIB lookup and its cache, or Save Lyrics to File.
---

# Lyrics

**Windows ▸ Lyrics** shows the playing track's lyrics. Timed (LRC) lyrics follow playback: the
current line is bright and kept centred, the rest dim, and Enhanced LRC word stamps fill the line
word by word. Plain lyrics just scroll. Right-click for **Search Online (LRCLIB)** and **Save
Lyrics to File**.

## Key files

| Area | File |
|------|------|
| Model and LRC parser (`parse`, `lineIndex(at:)`, `clipped` for cue tracks, `lrcText`) | `Lyrics/Lyrics.swift` |
| Source order, the session cache, the online toggle, Save to File | `Lyrics/LyricsProvider.swift` |
| Each server's lyrics and their DTOs | `Lyrics/ServerLyrics.swift`, `fetchLyrics` in each `*ServerClient.swift` |
| LRCLIB and its disk cache | `Lyrics/LRCLib.swift` |
| The window (an `AuxiliarySurfaceView`, as Sonos Rooms and Stream Ripper) | `Windows/Lyrics/LyricsWindowController.swift` |
| Center-stack registration (`.lyrics`, `isLyricsVisible` / `lyricsWindowFrame`, hosted id `lyrics`) | `App/CenterStackWindows.swift`, `WinampModern/WinampModernHostedWindows.swift` |
| Tests | `Tests/NullPlayerAppTests/LyricsTests.swift` |

## Sources, first hit wins

1. **The track's server** — only the one NullPlayer is connected to (`currentServer.id` must match
   the track's server id); a track from another server falls through.
   - Jellyfin: `GET /Audio/{id}/Lyrics` (10.9+; `Start` in 100 ns ticks, 404 = none). The item's
     `HasLyrics` says whether to expect any.
   - Subsonic: OpenSubsonic `getLyricsBySongId` (`start` in ms); a server without the extension
     answers an error, and classic `getLyrics` (plain text by artist and title) is tried instead.
   - Emby: **no lyrics API** (`/Audio/{id}/Lyrics` answers 500, `/Items/{id}/Lyrics` 404). An item's
     embedded lyrics are a text `Subtitle` stream on the item (`Codec` `text`, `Title` `Lyrics`) with
     the text in `Extradata` (measured 2026-12-19). A `.lrc` beside the file on the server is not read.
   - Plex: the `/library/metadata/{ratingKey}` stream with `streamType` 4, then the file at its `key`
     (`/library/streams/{id}`), fetched with `Accept: text/plain`: the client's usual JSON `Accept`
     gets a `MediaContainer.Lyrics` object instead, which reads as one line of JSON. The lyrics are
     LyricFind's (Plex Pass, the library's **Find Lyrics**), gathered when the server refreshes an
     album's metadata, so an album not refreshed since has none; Plex does not read lyrics embedded
     in a file. A timed track has an `lrc` stream and a `txt` twin; the `lrc` one is taken. After
     about eight stream fetches in three minutes (2026-12-20), every stream answered Plex's own 404
     page for a while, never-fetched ones included, while the metadata still listed them: likely
     the server's on-demand LyricFind fetch being throttled, unconfirmed without the server's log.
     A 404 falls through to the next source and is not cached.
2. **`.lrc` beside a local file** (`Song.flac` → `Song.lrc`), UTF-8 or Latin-1.
3. **The file's tag** through `FileTags.read`: `LYRICS` (TagLib's name for ID3 USLT, MP4 ©lyr and
   Vorbis LYRICS), `UNSYNCEDLYRICS`, or any key starting `LYRICS` (a described USLT reads as
   `LYRICS:<description>`; ffmpeg's `-metadata lyrics-eng=` writes a TXXX that reads `LYRICS-ENG`).
4. **LRCLIB**, only with **Search Online** on (`lyrics.onlineLookup`, off by default).

A cue track's sidecar and tag belong to the whole source file: its lines are clipped to the track's
span and timed from its start (`Lyrics.clipped`), since `AudioEngine.currentTime` is track-relative.
Radio and video tracks get none.

## LRCLIB and privacy

`https://lrclib.net/api/get` with artist, title, album and duration (rounded seconds), or
`/api/search` by artist and title when the album or duration is missing. The User-Agent is
`NullPlayer/<version>`; nothing about the user is sent. Every answer is written to
`~/Library/Application Support/NullPlayer/Lyrics/<sha256>.lrc`, a miss (404, or an instrumental) as
an empty file, so a track is asked once. A failed request writes nothing. The cache is never pruned
(`ponytail:` in `LRCLib.swift`). Turning the toggle either way clears the in-memory cache.

## Save Lyrics to File

Writes the shown lyrics as LRC beside a local, non-cue track, only when its folder is writable and no
`.lrc` is there, with `.withoutOverwriting`, so a user's own `.lrc` is never replaced. The audio file
is untouched.

## In skins

- **`.wal`: a skin's lyrics search opens the Lyrics window.** Big Bento Modern's lyrics finder
  (`lyricfinder`, `fileinfo_lyrics_finder.maki`) and its `INET|LYRICS` tools button build
  `<artist> <title> lyrics` and send it by `System.navigateUrl("www.google.com/search?q=…")` or, with
  the skin's *Use Default Browser* off, `sendAction("browser_search", …)`. The script runtime catches
  either (`WinampModernWebNavigationPolicy.isLyricsSearch`: last word "lyrics"; for an address, a
  Google, Bing or DuckDuckGo search's `q`) before the skin's own reader can answer, and calls `hooks.lyricsRequested`, which shows the
  window hosted in the skin's frame. Unset (the headless harness), the search goes to the web as
  before. Any other search (YouTube, album cover) still does.
- **AIMP: the skin's lyrics form is NullPlayer's window.** A form whose name holds `Lyrics`
  (`LyricsFrame` in 114 skins) is a `WindowStand` (`AIMPFormRole`): a key on its `Visible` toggles the
  Lyrics window (`AIMPAction.lyricsShow`, traced as `LyricsFrame.Visible`) and lights while it is open
  (`AIMPSkinPlayerSnapshot.lyricsVisible`). One docked in the deck (Telos's `LyricsForm`) stays the
  deck's to show.
- **Plexamp: a skin draws the lyrics itself**, from the same provider (`PlexampSkinLyrics`), timed ones only. The Lyrics window is not involved.
- **AIMP: the skin's lyrics displays show the lyrics.** `prvPlayingFileInfo.LiveLyrics` is the whole
  text, a line to a line; `LiveLyricsCurrentLine` the timed line sung now (empty for untimed lyrics);
  each reads 1 as a number while it has text (`AIMPSkinSource.lyrics`). A display's `%v` is that text.
  The controller looks them up (`loadLyrics`) only for a skin that reads them
  (`AIMPSkinIndex.showsLiveLyrics`), with the cover art and waveform, and puts them in each snapshot.
  Seen live on SocueLyricSkin (its cover opens the lyrics page). What AIMP 5.40 shows there with a
  lyrics track is not yet captured under Wine.

## Window behaviour

- Loads on `.audioTrackDidChange` while shown, and on `resume()`.
- A 10 Hz timer reads `AudioEngine.currentTime`; seeking just moves the highlight. The timer stops in
  `suspend()`, which the base controller calls when the window is hidden, minimised **or occluded**:
  a Lyrics window behind another app freezes until it is visible again. Capture it after
  `winhelper raise`, or the screenshot shows a stale line.
- The context menu hangs off the scroll view's document view (`menu(for:)`); one on the surface is
  never reached, because AppKit does not walk a right-click up from the document view.

## Debugging a live defect

Read `live-ui-testing` first, and `winamp-modern-skin-guide/reference/harness.md` § *Debugging a
live defect*, the reference workflow. Here: `launch.sh <skin>` with `NULLPLAYER_PLAY` set to a file
with a `.lrc` beside it, `mcp-call.sh window '{"name":"lyrics","show":true}'`, seek with
`set_playback {position:…}`, raise, then capture the `Lyrics` window. The log says what each source
did: `Lyrics: LRCLIB get|search answered <status>`, `Lyrics: server lookup failed: …` (a server
that answers with no lyrics logs nothing). Server tracks with lyrics on the LAN servers: Radiohead
– Karma Police (*Interactive*) on Jellyfin, Subsonic and Emby; on Plex, AC/DC – Hells Bells (*Back in
Black*, timed) or most of AC/DC and Accept, never Radiohead.

Plex's Drumless library also has six songs made for this, by "NullPlayer Test Band": *Timed by the Line*, *Timed by the
Word*, *Plain Text Lyrics*, *Both Lyric Files*, *No Lyrics at All* and *Awkward Lines* (a very long line, a long silence,
repeats, Japanese, symbols). `make.py` beside them in `~/Music/NullPlayer Lyrics Test` makes them, a word to every 0.6 s from
9.6 s. Plex reads a `.lrc` or `.txt` named as the song beside it, and keeps its word stamps (2027-01-01).
