# Test-data targets

Canonical inputs for driving and measuring the running app. `scripts/testdata.sh` synthesizes
the local rows into `tmp/testdata/` (gitignored), so nothing large is committed and every agent
gets byte-identical media.

```bash
scripts/testdata.sh ensure            # generate anything missing (idempotent)
scripts/testdata.sh path music        # absolute path, or exit 1
scripts/testdata.sh list              # the manifest with present/missing state
scripts/testdata.sh servers           # what the configured media servers hold
scripts/testdata.sh plex-album        # artist<TAB>album: the first in the Plex music library with 3 songs
```

**Rule zero applies here too.** `testdata.sh servers` and `plex-album` shell out to
`.build/<arch>-apple-macosx/debug/NullPlayer` by path. They never call the `nullplayer` shim,
which `exec`s the installed `/Applications` build. With no debug binary it exits non-zero and
tells you to run `./scripts/kill_build_run.sh --debug`; there is no fallback.

Generation needs `ffmpeg` (`brew install ffmpeg`), and the `music` row needs the network once:
it is downloaded from incompetech.com and pinned by sha256, so a changed upstream file fails
`ensure` rather than silently changing every agent's input. The plain audio rows fall back to
`afconvert` over a python-generated waveform; MP3, tags, cover art and video need ffmpeg and
say so. Failed encodes exit non-zero and discard their temporary output; `ensure` repairs
missing or empty files individually, including members of the gapless and library groups.

## Local rows

| Name | What | Routes it is valid for | Not valid for |
|---|---|---|---|
| `audio-short` | 5 s 440 Hz tone, AAC | B, C — start/stop, end-of-track, next-track | **Any seek, drag or timed capture.** It ends mid-diagnosis and the `stop()` reads as the bug |
| `music` | a folder of 6 real tracks, ~20 min, MP3 — Kevin MacLeod, CC BY 4.0: beats, rock, funk, jazz, chiptune, and a 2 min one | B, C, D, E — **the default for anything timed or visual**: spectrum, VU, peak caps, seek, slider drag, elapsed readout, next/previous, end-of-track, a QA session. `launch.sh` queues all six as a playlist | — |
| `audio-lossless` | 30 s sweep, FLAC | B, E — lossless decode path, bit-depth readouts | Seek (too short) |
| `audio-gapless` / `-2` | two 10 s FLACs meeting at a phase boundary | B, E — gapless transition; a gap is an audible click | Anything needing tags |
| `audio-tagged` | 60 s tone, title/artist/album/track/year + embedded cover | B, C, D, E — every skin readout, album-art visualizer, browser columns | Seek (too short) |
| `audio-untagged` | the same audio, no tags, no art | B, E — fallback title rendering, missing-art placeholder | Anything asserting metadata |
| `video-short` | 10 s H.264 + AAC, 640x360 | B, C, E — a library scan, then the browser's MOVIES tab opens the video window | **`NULLPLAYER_PLAY`** — see below. Seek; audio-only paths |
| `video-srt` / `video-vtt` | `video-short` copied into `subs/` beside a sidecar `.srt` (CRLF, comma timestamps) or `.vtt` whose cues name their format | A — `--cli --file <path> --cast <Chromecast>` shows the sidecar's subtitles on the TV (`cast-testing`); B, E as `video-short` | As `video-short` |
| `playlist-m3u` | extended M3U over the audio rows, absolute paths | B, D — a library scan imports it; the Playlist window's Load is **Route D** | **`NULLPLAYER_PLAY`**, and **Route C** — see below |
| `cue-flac` + `cue-sheet` | 7 min FLAC with a 3-index `album.cue` | B, C, E — `cue-sheets` playback and splitting | — |
| `library-dir` | 3 tagged tracks, 2 artists, 2 albums | B, E — `local-library` scan, browser grouping and sort | A scale test; it is three files |

Route letters are the ones in `SKILL.md`: **A** headless, **B** launch preconfigured, **C** drive
it yourself, **D** hand the user a loaded session, **E** measure.

## `NULLPLAYER_PLAY` does not take every row

It goes through `application(_:openFiles:)`, which accepts exactly
`mp3 m4a aac wav aiff aif flac ogg alac` and `.cue` (`App/AppDelegate.swift:340,357`).
**Anything else is dropped with no log line and no error** — the app comes up idle and reads
exactly like a playback bug. `playlist-m3u` and `video-short` are both in that set.

| Row | Reaches the app by |
|---|---|
| every audio row, and `cue-sheet` | `NULLPLAYER_PLAY="$(scripts/testdata.sh path audio-short)"`; several files `:`-separated queue a playlist, which is how `launch.sh` plays `music` |
| `playlist-m3u` | **a local-library scan** — `importMedia` passes `includePlaylists: true`, and the file lands in `library_playlists` (measured). The Playlist window's Load panel (`PlaylistView.swift:1827`) is reached only through the LIST button's `NSMenu` popup, so it is **Route D, not C** — a synthetic click cannot drive it |
| `video-short` | **a local-library scan, then open it from the browser's MOVIES tab** — that is the only route to the video window; `WindowManager.toggleVideoPlayer` returns early until a video has been opened this way. Or `"$BIN" --cli --file <path> --cast <device>`; without `--cast` the CLI refuses: *"Video casting in CLI mode requires --cast <Chromecast or DLNA TV>."* |
| `library-dir` | a local-library scan of the folder; see `local-library` |

### A playlist long enough to scroll, from one env var

No row here is a long playlist, and driving 200 files in through the GUI is a Route D session per
launch. **A `.cue` is the way in**: `NULLPLAYER_PLAY` accepts one, `AudioEngine.tracksForCueOrSibling`
expands it, and every `INDEX` becomes a playlist row — so a cue written over one long file is an
arbitrary-length playlist that costs one environment variable. This is what reproduced W246:

```bash
ffmpeg -f concat -safe 0 -i <(for f in tmp/testdata/music/*.mp3; do echo "file '$PWD/$f'"; done) \
         -c copy "$SCRATCH/big.mp3"      # ~20 min
{ echo 'FILE "big.mp3" MP3'
  for i in $(seq 1 200); do s=$(( (i-1)*5 ))
    printf '  TRACK %02d AUDIO\n    TITLE "Row %03d of 200"\n    INDEX 01 %02d:%02d:00\n' \
           $i $i $(( s/60 )) $(( s%60 ))
  done
} > "$SCRATCH/big.cue"
NULLPLAYER_PLAY="$SCRATCH/big.cue" skills/app-control/scripts/launch.sh corona
```

**Number the rows in their titles.** "Row 137 of 200" on screen is the scroll position, read
straight off a capture; identical titles measure nothing. And keep the tracks long enough for the
measurement: 5-second rows advance the playing track every 5 seconds, and any surface that follows
the playing track will fight the gesture you are testing — which is a true behaviour, but it is not
the one under test. Widen the `INDEX` spacing when the follow gets in the way.

**The row an agent gets wrong is `audio-short`.** A seek, a drag, a two-capture comparison or any
session long enough to read a log needs `music`. Five seconds is not a test; it is a race
against the track ending.

## Network rows

These cannot be synthesized. The shape is documented here; the CLI answers what is actually
installed on this machine.

| Target | Shape | How to resolve it |
|---|---|---|
| Radio stream | A stable public HTTP/Icecast MP3 stream, e.g. `https://stream.srg-ssr.ch/m/couleur3/mp3_128` | `"$BIN" --cli --play <url>`; see `radio-streaming` |
| YouTube audio | A stable, long, non-age-gated video URL | see `youtube-source` |
| Plex / Jellyfin / Emby / Subsonic | A library id and an album with several tracks | `scripts/testdata.sh servers`, or `"$BIN" --cli --list-libraries --source <name> --json` then `--list-albums` |
| Plex album | An album with 3 songs or more, for a cast to a Plex player (`cast-testing`) | `scripts/testdata.sh plex-album` |
| Cast device | A Chromecast, Sonos or Plex player (Caldera, Plexamp) on the LAN | `"$BIN" --cli --list-devices --json` (5 s discovery wait) |

where

```bash
BIN=.build/arm64-apple-macosx/debug/NullPlayer     # never `nullplayer`
```

A network row is never a regression guard: the stream can go off air and the server's contents
change. Use it to exercise a path, and assert on the local rows.
