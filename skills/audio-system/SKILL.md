---
name: audio-system
description: Audio engine architecture, local/streaming pipelines, EQ, spectrum analysis, and playback flow. Use when working on audio playback, streaming, equalization, spectrum visualization, BPM detection, or ProjectM integration.
---

# Audio System Architecture

This guide describes NullPlayer's audio playback system, including local file playback, streaming audio, equalization, spectrum analysis, and waveform generation.

## Overview

NullPlayer uses two parallel audio pipelines to handle different content types:

| Content Type | Pipeline | EQ Support | Spectrum | Waveform |
|-------------|----------|------------|----------|----------|
| Local files (.mp3, .flac, etc.) | AVAudioEngine | Yes | Yes | Cached 4096-bucket snapshot |
| HTTP streaming (Plex/Subsonic/Jellyfin/Emby/radio) | AudioStreaming library | Yes | Yes | Live stream accumulator from 576-sample PCM chunks |

Both pipelines support the active EQ layout for the current UI mode and real-time spectrum visualization. Classic mode uses the legacy 10-band layout; modern mode uses a 21-band layout. EQ settings are automatically synchronized between them. Adaptive/dynamic spectrum modes share the same broad algorithm across local and streaming playback; accurate mode currently differs by pipeline (local uses BeSpec-style peak aggregation, streaming uses RMS power integration). The waveform window reuses the same playback sources: local files use cached snapshots, while streams start with live accumulation and may promote to a cached seekable snapshot when prerendering is available.

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                         AudioEngine                                  │
├─────────────────────────────────────────────────────────────────────┤
│                                                                      │
│  LOCAL FILES                        STREAMING (Plex/Subsonic)        │
│  ────────────                       ──────────────────────────       │
│                                                                      │
│  ┌──────────────┐                   ┌─────────────────────────────┐ │
│  │ AVAudioFile  │                   │   StreamingAudioPlayer      │ │
│  └──────┬───────┘                   │   (AudioStreaming lib)      │ │
│         │                           │                             │ │
│         ▼                           │  ┌───────────────────────┐  │ │
│  ┌──────────────┐                   │  │ HTTP URL → Decode →   │  │ │
│  │ playerNode   │─────────┐         │  │ PCM buffers           │  │ │
│  │ (primary)    │         │         │  └───────────┬───────────┘  │ │
│  └──────────────┘         │         │              │              │ │
│                           │         │              ▼              │ │
│  ┌──────────────┐         │         │  ┌───────────────────────┐  │ │
│  │crossfadeNode │─────────┼──► mixerNode ─► eqNode ────────────┐ │ │
│  │ (for Sweet   │         │         │  │ AVAudioUnitEQ         │  │ │
│  │  Fades)      │         │         │  └───────────┬───────────┘  │ │
│  └──────────────┘         │         │              │              │ │
│                           │         │              ▼              │ │
│                           │         │  ┌───────────────────────┐  │ │
│                           │         │  │ Spectrum Tap          │  │ │
│                           │         │  │ (frameFiltering)      │  │ │
│                           │         │  └───────────────────────┘  │ │
│                           ▼         └─────────────────────────────┘ │
│                    ┌──────────────┐                                 │
│                    │ mixerNode    │  EQ settings sync ◄──────────►  │
│                    └──────┬───────┘                                 │
│                           │                                         │
│                           ▼                                         │
│                    ┌──────────────┐                                 │
│                    │ eqNode       │                                 │
│                    │ (mode EQ)    │                                 │
│                    └──────┬───────┘                                 │
│                           │                                         │
│                           ▼                                         │
│                    ┌──────────────┐                                 │
│                    │mainMixerNode │                                 │
│                    └──────┬───────┘                                 │
│                           │                                         │
│                           ▼                                         │
│                    ┌──────────────┐                                 │
│                    │ Output Node  │ ─────► Speakers / Audio Device  │
│                    └──────────────┘                                 │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

## Components Quick Reference

### AudioEngine (`Audio/AudioEngine.swift` and its `AudioEngine+*.swift` extensions)

The class body (`AudioEngine.swift`) holds the nested types, every stored property, `init`, and the
notification handlers; each other concern is an extension in its own file (M106):

| File | Holds |
|------|-------|
| `AudioEngine+Graph.swift` | graph setup, reference tuning, playback speed |
| `AudioEngine+GraphRecovery.swift` | audio-configuration changes, graph rebuild and replacement |
| `AudioEngine+SpectrumTap.swift` | the local tap: FFT, PCM, stereo and waveform publishing |
| `AudioEngine+PlaybackControl.swift` | play, pause, stop, previous/next, seek |
| `AudioEngine+TimeUpdates.swift` | the time-update timer, cue boundaries, cast transport, radio sessions |
| `AudioEngine+QueueLoading.swift` | load/append/insert, Play Now, placeholder resolution, `replaceTrack(id:with:)`, `fillPlaceholders(_:)` |
| `AudioEngine+TrackLoading.swift` | `loadTrack(at:)` and the local and streaming loads, load failures |
| `AudioEngine+TrackEnd.swift` | `trackDidFinish`, the natural-end advance, gapless scheduling |
| `AudioEngine+Crossfade.swift` | Sweet Fades |
| `AudioEngine+Output.swift` | volume normalization, EQ, output device |
| `AudioEngine+Playlist.swift` | playlist edits and sorting |
| `AudioEngine+StreamingDelegate.swift` | `StreamingAudioPlayerDelegate` |

Swift's `private` stops at the file, so a member another of these files uses is internal; one used
only in its own file stays `private`. New engine code goes in the file that owns its concern.
`AudioEngineBoundaryTests` draws the boundary the compiler cannot: code outside these files may use
only the members in its `api` list, and may read but never write the ones in `readOnlyState`
(`state`, `playlist`, `currentIndex`, `currentTrack` and the rest), because the engine's own writes
also notify the UI, report to the servers and reset gapless and fade state. A new engine helper is
engine-only without any list change. Add a member to `api` only when it is meant to be called from
outside. The test recognises the engine by its variable's name (`engine`, `audioEngine`,
`resolvedAudioEngine`, `AudioEngine.`).


Main audio controller managing:
- Playback state (play, pause, stop, seek)
- Playlist management
- Shuffle cycle management for non-repeating playback order
- Track loading (routes to appropriate pipeline)
- EQ settings (synced to both pipelines)
- Gapless playback (optional; local files and same-pipeline streaming)
- Volume normalization (optional, local files only)
- Sweet Fades crossfade (both pipelines)
- Reference Tuning pitch shift (both pipelines via a shared `PitchTuningController`; disabled while casting)
- Playback Speed tempo control (`0.25×...4.0×`; local files and HTTP streams; disabled while casting)
- Output device selection
- Delegate notifications for UI updates
- Separate consumer gating for FFT/spectrum work vs live waveform chunk generation

**Key Properties:**
```swift
private var engine = AVAudioEngine()
private var playerNode = AVAudioPlayerNode()
private var crossfadePlayerNode = AVAudioPlayerNode()
private var activeEQConfiguration: EQConfiguration
private var eqNode: AVAudioUnitEQ
private var streamingPlayer: StreamingAudioPlayer?
private var crossfadeStreamingPlayer: StreamingAudioPlayer?
var gaplessPlaybackEnabled: Bool
var volumeNormalizationEnabled: Bool
var sweetFadeEnabled: Bool
var sweetFadeDuration: TimeInterval
```

Shuffle-specific behavior in `AudioEngine`:
- Shuffle playback uses a persistent cycle order instead of choosing a fresh random index for each advance.
- A shuffled cycle visits each playlist index once before stopping or reshuffling for repeat.
- Explicit track selection while shuffle is enabled re-anchors the cycle on that selected track.
- **Shuffle by Album** (`shuffleByAlbum`, `AudioEngine+ShuffleByAlbum.swift`) moves runs of neighbouring rows with one
  album name as a unit, in queue order. An album anchored part-way in goes on from there; its earlier rows
  lie behind the position, so Previous reaches them. It only has an effect with Shuffle on, and is a
  setting of its own: every skin's Shuffle button still switches `shuffleEnabled`. `isShufflingAlbums` is both, and
  `shuffleMode` is the two as one choice: off, songs or albums.
- A move of rows (`moveTracks`) carries the order along; under Shuffle by Album it then puts each album of the
  changed queue together again where its first row came up. The round drawn ahead for Repeat moves along too, unless
  another album is then last in this round or the current one first in that. Every other queue edit draws a new order.
- `next()`, `previous()`, `nextAlbum()` and `previousAlbum()` only look a row up; `stepQueue` moves the index and
  shuffle position, plays, casts or loads the row, and puts both back when a cast fails (a new order if Shuffle by
  Album was switched meanwhile). An album skip steps over the
  album as play order has it, which after a Play Now can be a piece of the queue's album.
- Queue replacement, `playNow`, and empty-queue insertion all start playback from the shuffled `currentIndex`, not from index `0`.

### Track change vs. format fill-in

Setting `currentTrack` **is** the track change: the delegate, `eqProfileController.trackDidChange`,
the BPM reset and `.audioTrackDidChange` (playlists jump to the playing row, artwork reloads, Now
Playing updates). A format learned after the track started is not a track change. It goes through
`applyFormatUpdates([id: Track.Format])`, which fills each unknown field (`Track.filling`) in the
playlist rows and on the playing track, writes the latter through `currentTrackStorage`, and calls
only the delegate, so the readouts redraw. The rows changed but the queue did not, so it sends
`audioEngineDidUpdatePlaylistRows` (a repaint, `WindowManager.redrawPlaylistViews`), never
`audioEngineDidChangePlaylist` — a reload reset every playlist's scroll and selection a moment after
each server track started. Two sources feed it. One is
`enrichPlaylistFormatsAsync`, run after any load or append: for rows still `lacksFormat`, it takes
the `MediaLibrary` index when that has all four fields, and otherwise reads the file off main with
`Track.Format.read`. The other is `streamingPlayerDidDetectFormat` (a stream's sample rate and
channels). `Track`'s four format fields are `private(set) var`, so `filling` copies the struct and
can never drop a field added later.

### StreamingAudioPlayer (`Audio/StreamingAudioPlayer.swift`)

Wrapper around [AudioStreaming](https://github.com/dimitris-c/AudioStreaming) library:
- HTTP audio streaming with buffering; a remote `.m3u8` plays through `HLSAudioSource` instead (`radio-streaming` § *HLS Stations*)
- Its own AVAudioUnitEQ (stays synchronized)
- Spectrum analysis via frame filtering
- Optional 576-sample waveform chunk generation for live waveform consumers
- State change callbacks

**Why separate EQ?** AVAudioNode instances can only be attached to one AVAudioEngine. Since AudioStreaming uses its own internal engine, we maintain a separate EQ node that stays synchronized with the main engine's EQ.

#### Output device

AudioStreaming renders offline and plays through its own `kAudioUnitSubType_DefaultOutput` unit
(the internal `AudioPlayer.player`), which `AudioEngine.setOutputDevice` never reaches and which
follows the macOS default. `StreamOutputRouting` reaches that unit through `AudioPlayer.outputUnit` (reflection) and sets
`kAudioOutputUnitProperty_CurrentDevice`. `AudioEngine.routeStreamingPlayers()` pushes the selected
device — or the current macOS default under System Default — to both stream players whenever
`currentOutputDeviceID` changes, a stream player is created, or `AudioOutputManager` posts
`routingDidChangeNotification` (device list or macOS default changed). A selected device that is
no longer in `outputDevices` (unplugged) routes streams to the macOS default instead.
`StreamingAudioPlayer` re-applies it before every `play(url:)` and on `.playing`; AudioStreaming
creates the unit through a completion handler that currently runs synchronously inside
`AudioPlayer.init`, and the `.playing` pass covers it turning asynchronous. `StreamOutputRoutingTests` fails if an AudioStreaming
upgrade moves the unit; the app then logs `output unit not found` and streams fall back to
the macOS default.

**Render headroom:** `StreamRenderHeadroom` wraps the same unit's `outputProvider`. When the speed is not
1×, AudioStreaming (1.4.4 to 1.5.1) writes more input frames than the hardware buffer holds, damaging
the heap; it gets a larger buffer and only the output is copied back. It is installed once, right after
`AudioPlayer.init`, so unlike routing it needs the unit created synchronously. `StreamRenderHeadroomTests` fails
if an upgrade moves the callback, or once the library no longer needs this.

#### A seek while paused is held until resume

AudioStreaming acts on a seek only inside its `processSource()`, which returns early while paused and
which its `resume()` never re-runs; newly arriving stream data is what runs it next. Its `pause()`
suspends the download and `resume()` restarts it, so a paused seek used to land a moment after
resume — **unless the download had already reached EOF** (`Finished buffering entry` in the log,
roughly the track's last 10 s, the decoded buffer). Then no data arrives, the seek is never
processed, the clock shows the new position and the buffered audio plays on to the end (M73). A
second `player.seek` after resume does nothing either: the dropped request is still `requested`, so
the library skips it as a duplicate.

`StreamingAudioPlayer.seek` therefore stores a seek made while paused (`pausedSeekTime`, which
`currentTime` reports so the clock follows the drag) and `resume()` sends it to the library once
playing; `play(url:)` and `stop()` discard it. A seek while playing in the same region always worked.
The regression check is `skills/app-control/scripts/stream-pause-seek-test.py` (`app-control`).

#### A seek that changed tracks, once (not reproduced)

Reported 2026-12-26: on a Plex stream, the first click on the Plexamp nano skin's seek bar, early in the
bar, started the next track. Ten first seeks on fresh tracks there, early to late in the bar, did not
repeat it, and that run's log was gone. Two paths could do it, neither seen: `streamingPlayerDidFinishPlaying`
ignores an EOF during a track switch or a crossfade but not during a seek (`isSeekingStreaming`), and a
seek racing the gapless successor queued in AudioStreaming. If it happens again, keep the run's
`/tmp/np.log` (a relaunch overwrites it) and look for `Streaming track finished, advancing playlist`
just after `Seeking streaming to`.

### Track Switch Race Condition Guard

When switching streaming tracks, avoid race conditions with an `isLoadingNewStreamingTrack` flag:

```swift
private var isLoadingNewStreamingTrack: Bool = false

private func loadStreamingTrack(_ track: Track) {
    isLoadingNewStreamingTrack = true
    
    // DON'T call stop() before play() - AudioStreaming handles this internally
    streamingPlayer?.play(url: track.url)
    state = .playing
    
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
        self?.isLoadingNewStreamingTrack = false
    }
}

func streamingPlayerDidFinishPlaying() {
    guard !isLoadingNewStreamingTrack else { return }
    trackDidFinish()
}
```

The flag covers stream → stream only. **An explicit `stop()` needs no guard:** the vendored
`AudioPlayer.stop()` records `.userAction` before its finish callback runs, and
`StreamingAudioPlayer` forwards only `.eof` / `.none` as an end of stream, so Stop, video routing
and the cast handoff all share `haltAudioOutput()`, which stops both pipelines' players with no
flag (measured 2026-10-08, radio cast to Sonos: `reason: userAction`, no reconnect). **Every
state report arrives a main-queue turn after its cause** (AudioStreaming's `asyncOnMain`), so
leaving a stream for a local file or a film, the stream's `.stopped` lands after the new playback
set its own state; `streamingPlayerDidChangeState` ignores every report while `isStreamingPlayback`
is false (`AudioEngineStreamStopTests`).

### NAS Responsiveness for Local Track Switches

See `skills/local-library/SKILL.md` — NAS Responsiveness section.

### Opus in MPEG-4 local files

`LocalAudioFile.open` is the async preparation seam. Some macOS versions recognize Opus-in-M4A
but `AVAudioFile` returns zero frames and throws on read. `openNatively` is a pure
header/readability check (`mayNeedFallbackDecode` names the MPEG-4 extensions); nil means the
full fallback is needed. `open` alone wraps a reader whose identity differs from its backing file.
The fallback asserts it is off-main, loads asset metadata asynchronously and checks cancellation
between PCM buffers.

`CancellablePreparation` is the one owner of background preparation: `start(payload, work:,
publish:)` runs the work detached and publishes on main only while that start is still current.
Reset is explicit; there are no token property observers. Local selections, gapless successors and
Sweet Fades all use it. A selection's `LocalTrackPreparation.Request` carries its track, row,
policy and Play/Pause `intent`, the only copy of that intent: Play and Pause `update` it in place,
and navigation reads `localPlaybackIntent`. `loadTrack(at:intent:transport:)` takes the intent
separately from the `TrackLoadTransport` (skip bound, Play Now rollback, first failure), which the
video route reads too. Both native and async results use `finishLocalTrackLoad` with a typed
`LocalTrackPreparation.Failure` whose folder/file stats were taken on the thread that touched the
file — never re-statted on main, where a dropped NAS would stall. Completion never re-enters `loadTrack` with the same
prepared file, and only an actual failure may select a successor. A Play Now whose playlist was
edited while its file prepared finishes as a plain load, as the graph-recovery path does.

Prepared Float32 CAFs preserve segment seek/cue/gapless behavior and original source bytes/URLs.
`LocalPlaybackFile` owns a single lifetime for its NAS staging copy and decoded directory;
`LocalAudioStaging` owns disk staging/crash cleanup. Normalization receives an explicit
`LocalAudioAnalysisSource` (backing URL, source identity, storage token) and opens its own reader.
Releasing the player does not delete backing files still needed by analysis; all temporary
cleanup runs on a utility queue.

`LocalCrossfadePreparation` is refreshed on track commits, completed fades and queue/options
changes, not timer ticks. Only MPEG-4 readers needing the fallback are decoded early. Native
formats retain their off-main, just-in-time fade-boundary open. If an Opus handle is not ready,
keep outgoing audio through EOF rather than starting a full decode or a late fade. Stop/source
changes cancel the owner's slot. The local gapless successor is one value
(`localGaplessSuccessor`: file and track ID), and `clearGaplessSuccessor()` drops it with any
pending preparation; Stop drops it too, since stopping the node discards what was scheduled.
Turning Repeat One on takes a scheduled or opening successor off; changing Repeat or Shuffle
otherwise re-prepares the successor the new order names (`reconcileLocalSuccessorWithPlaybackOrder`).
Handoff looks the track's row up by ID. Queue edits that change the next track discard pending or
already scheduled old successors and prepare the new boundary; a scheduled one is unscheduled by
re-seeking the current track, because `AVAudioPlayerNode` cannot drop a single segment.

**Every queued or incoming track is held by `Track.id`, never by row (M74, M75).** A stream's gapless
successor (`streamingGaplessSuccessorID`) cannot be taken back out of AudioStreaming's queue, so a
queue edit leaves it queued and the handoff in `trackDidFinish` looks its row up (`playlistRow(of:)`);
a successor removed meanwhile falls through to the normal advance, which loads the next row over it.
Sweet Fades does the same at the last ramp step (each completion looks up `crossfadeTargetID`); a
target removed mid-fade cancels the fade and ends the outgoing track through `trackDidFinish`
(`abandonCrossfadeTarget`). The local successor (`localGaplessSuccessor`) is held by ID too, so a
drag that only moves its row leaves it scheduled; an edit that changes which track is next drops it
(M105). A library track added twice keeps one ID, so `playlistRow(of:preferring:)` takes the row the
queue expects (the next row at a gapless handoff or a Sweet Fade's completion, the clicked row for a
Play held for graph recovery) while it still holds that ID; only a copy that was also dragged can
resolve to its twin. The local gapless handoff restarts `playbackStartDate` with `_currentTime`:
`currentTime` is `_currentTime` plus the time since that date, and a re-seek reads it. Resolved
tracks go in one of two ways. A track resolved to play — a played placeholder
(`placeholderResolutionTasks` is keyed by ID) or the stale-URL retry — gets a fresh ID and reloads
the playlists: `replaceTrack(id:with:)`, which returns the row the ID holds now or nil. A restored
queue's bulk fill keeps each placeholder's ID and only repaints: `fillPlaceholders(_:)`, which leaves
the current row and any row being resolved to play to that resolve. So an ID alone does not say
whether a row is still a placeholder; ask `isStreamingPlaceholder`. No queue edit has to remap any
of these. Measured 2026-12-06 in the debug build: a
Reverse with a Plex successor queued, mid-fade on Plex and on local files, and during a 10,000-row
restore pass each left the playing track marked.

Fallback needs temporary space (~23 MB/minute at 48 kHz stereo) and a full decode before first
playback. Packet-only Opus CAF was tested but rejected: full reads/duration were correct, while
native random seeks failed exact PCM alignment on the tested macOS. Do not replace this without
preserving seek behavior. HTTP/cast codecs are a separate path; waveforms decode separately but share the fallback check.

`LocalAudioFileTests` covers source identity/bytes, pre-skip, exact seek, native AAC/WAV, staging
and explicit analysis-token cleanup. `AudioEngineOpusPreparationTests` covers normalization,
paused intent, Stop/queue cancellation, bounds/rollback/first failures, native and fallback fades,
and successor edits during/after gapless preparation. Set `NULLPLAYER_LONG_OPUS_FILE` to a
synthetic one-hour M4A for the long responsiveness/supersession tests.

### Local waveform decoding and cue cache ownership

Local Opus-in-M4A can expose zero frames through `AVAudioFile`. The waveform service asks the
same check playback uses (`LocalAudioFile.openNatively` returning nil) and streams those inputs
with `AVAssetReader` straight into buckets, without a full PCM scratch file. Asset-reader output
is interleaved Float32 to match its AudioBufferList reader, including the shared prerender path
for server streams. Local frame limits/cache records always describe the full backing asset; each
request receives its own cue presentation duration and corresponding source-bucket slice after
generation, a shared in-flight join, or a disk-cache hit. For the last cue (no duration hint), derive backing duration minus
`cueStartOffset`. The `local-v2` cache-key namespace invalidates earlier truncated records.

`WaveformOpusCueTests` checks Opus output, native AAC, sibling/last cue durations and persisted
full-source samples/duration. A silence-then-tone fixture checks that the rendered cue columns match the audible source window. Remote service waveform behavior still needs live-server QA.

### A Local Track That Will Not Open

Two load paths, one rule: **skip a bad file, but never skip past a file whose folder is gone.**
`AudioEngine.containingFolderIsPresent(_:)` is the test — the file's folder exists and is
non-empty. Present means this one file is bad (corrupt, deleted), so the queue moves on. Absent or
empty means the volume is not there — a disconnected NAS leaves no folder or an empty mount point —
and playback stops with the error, which is the offline behaviour. Skipping in that case silently
landed on whatever local track followed, usually the one that was already playing, and started it
under the error message.

- **Asynchronous** (`loadLocalTrackForImmediatePlayback`, used by `playTrack` and the end-of-track
  advance): the rule is evaluated on `deferredIOQueue` in the catch and passed as
  `advanceToNextTrack`. The advance waits 0.5 s so the error is readable, is cancelled by the load
  token (a manual Stop bumps it), and is bounded by `consecutiveTrackLoadFailures < playlist.count`.
  It reads the failed position from `currentIndex` when it fires, so **anything that replaces the
  playlist must bump the token too** — `setPlaylistTracks` and `setPlaylistFiles` do. They set
  `currentIndex = -1`, and an advance still armed read that as "the failed track was before row 0"
  and started the new playlist's first entry from a call that promises not to play.
- **The failure streak is reset by anything that plays**: `commitLoadedLocalTrack` for a local file,
  the first audio buffer for a stream (`streamingPlayerDidDetectFormat`). Without the stream reset, a
  repeating playlist of streams and a few bad local files kept accumulating across loops and ended
  the queue early. Not `.playing`: AudioStreaming reports that for an address that never answers, so
  a repeating queue of dead stations reset the streak on each one and looped forever.
- **A stream that cannot play fails like a file that will not open**, through one path:
  `failStreamingTrack` stops, posts the readout and, half a second later, runs
  `advancePastFailedTrack` with a user request, so the queue moves on and ends on the "can't be
  played" alert. Two things lead there: a codec or M4A packet-table error
  (`handleStreamingErrorFallback`), and a stream that never answers (M87). AudioStreaming retries a
  connection that times out (`RemoteAudioSource.retryOnError`) without limit and reports nothing,
  so `StreamingAudioPlayer` arms a deadline on `play(url:)` (`connectTimeout`, 15 s). When it
  passes with no audio buffer yet (`hasReportedFormat`) — paused or not — the player stops and
  calls `streamingPlayerDidFailToConnect`. A `RadioManager` station goes to `streamDidDisconnect`
  instead. The log line `First audio N.Ns after play` measures how close a source comes to the
  deadline. Not covered: the incoming player of a crossfade has no delegate, so a dead one there
  is stopped silently.
- **Synchronous** (`loadTrack(at:)`, used by `playNow`, `next()`, `previous()` and the browsers):
  the rule guards its recursive skip. A skip chain that fails through the last row, with no Play Now
  to withdraw, ends the queue (`stopAfterQueueExhausted`, so `.audioQueueDidExhaust` and the sleep
  timer's end-of-queue mode fire), as the asynchronous path's end does; it used to stop silently,
  and the CLI, which exits on that notification, hung on a queue in which nothing opens.
- **A failed load leaves `currentTrack` nil, and `play()` reads nil as "start the playlist from the
  top".** So a caller that does `loadTrack(at:)` then `play()` must guard with
  `if currentTrack != nil` — `playNow`, `loadTracks`, `insertTracksAfterCurrent`, `next()`,
  `previous()` and `skipTracks(count:)` do. An unguarded `play()` after a failed load starts an
  unrelated track. The navigation three also capture `wasPlaying` *before* loading: the failure
  handler sets `.stopped` on the way through the skip, so testing `state` afterwards left the queue
  paused on the track it had just skipped to.
- **A failed `playNow` takes its tracks back out.** `loadTrack(at:skippingNoFurtherThan:)` returns
  a `TrackLoadFailure` when a local file would not open and nothing loaded in its place. `playNow`
  lets it skip a bad file only within the inserted range — past it is the queue the user already
  had, and starting that plays something they did not ask for — and on a failure removes the
  range and restores `currentIndex`; left in, every retried double-click queued another dead copy.
  The returned failure, not `currentTrack == nil`, is the test: a deferred audio graph also returns
  with no track and is not a failure. A skip chain that fails further on still reports the track
  that was asked for.
- **A restored placeholder becomes current; `play()` resolves it.** A restored server track is an
  `about:blank` placeholder until `StreamingTrackResolver.resolveQueue` fills it in: seconds for a
  large Plex queue, minutes for the services asked one track at a time. `loadTrack(at:)` stops the outgoing track and makes the placeholder
  current, so the caller's `play()` resolves just that one and starts it — `playTrack(at:)` uses
  the same branch. Skipping it instead left the outgoing track current, and Next resumed it while
  the highlight moved on (#583). The streaming-failure advance goes through
  `advanceToLocalTrackAsync`, which calls `play()` after `loadTrack(at:)` for a stream or
  placeholder, since the failure left `.stopped` and only a resolved stream starts on load.

**Telling the user.** `.audioTrackDidFailToLoad` feeds each skin family's readout — the Classic and
Original marquees, the `.wal` songticker, and WMP's `player.status` plus `currentMedia.name`. Each host
holds the last message itself and clears it on `.audioTrackDidChange` (`WinampModernHost`,
`WMPAudioEngineHost`), so validator failures count and a cleared playlist reads `Ready`.
Those sit in the player window, which is often behind the library the user clicked, so a failed
play **the user started** also calls the delegate's `audioEngineUserPlayRequestDidFail` (a default
no-op, so the CLI ignores it) and `AppDelegate` shows an `NSAlert` — the one readout every skin
system shares. It fires only when playback stops: `playNow` after a rollback, and `playTrack`
(`userInitiated: true`) when the folder is gone, and a failed stream when the queue ends on it
(`failStreamingTrack`; once per chain, not per track). Automatic advance past local files never calls it, since a disconnected drive would otherwise raise one modal per queued track. The alert
has no "Remove from Library": a missing folder looks exactly like a disconnected NAS.

A reconnected drive plays again only once macOS has remounted the share at the same path; the app
does not mount shares itself. An SMB share that dropped is not remounted automatically.

## Equalizer

### Configuration

Classic mode uses the legacy 10-band configuration; modern mode uses a 21-band configuration derived from `EQConfiguration.modern21`. Which one a mode uses is `PlayerUIMode.usesModernEQLayout`: modern, metal and Sonique (its drawer has 20 sliders) take the 21 bands. Both pipelines build their `AVAudioUnitEQ` from the same active layout at launch.

### Classic 10-Band Configuration

| Band | Frequency | Filter Type | Bandwidth |
|------|-----------|-------------|-----------|
| 0 | 60 Hz | Low Shelf | 1.0 octave |
| 1 | 170 Hz | Parametric | 1.75 octaves |
| 2 | 310 Hz | Parametric | 1.75 octaves |
| 3 | 600 Hz | Parametric | 1.75 octaves |
| 4 | 1 kHz | Parametric | 1.75 octaves |
| 5 | 3 kHz | Parametric | 1.75 octaves |
| 6 | 6 kHz | Parametric | 1.75 octaves |
| 7 | 12 kHz | Parametric | 1.75 octaves |
| 8 | 14 kHz | Parametric | 1.75 octaves |
| 9 | 16 kHz | High Shelf | 1.0 octave |

### Modern 21-Band Configuration

Frequencies: `31.5, 45, 63, 90, 125, 180, 250, 355, 500, 710, 1000, 1400, 2000, 2800, 4000, 5600, 8000, 11200, 14000, 16000, 20000`

- First band: `lowShelf`
- Last band: `highShelf`
- Middle bands: `parametric`
- Parametric bandwidth: `1.0` octave

- Per-band gain: **-12 dB to +12 dB**
- Preamp (global gain): **-12 dB to +12 dB**
- **Disabled by default** to preserve original audio quality
- Saved EQ arrays are remapped between 10-band and 21-band layouts when restoring across classic/modern mode switches

### Modern EQ UI Controls

| Control | Behavior |
|---------|----------|
| ON toggle | Enable/disable EQ |
| AUTO toggle | Apply genre-based preset for current track; auto-enables EQ if off |
| FLAT ROCK POP ELEC HIP JAZZ CLSC buttons | Apply preset and highlight active button; auto-enables EQ if off; clicking active button deactivates (applies flat, no highlight) |
| Drag a fader | Adjust that EQ band; clears active preset highlight |
| Double-click a fader | Reset that band only to 0 dB (not all bands) |
| Integrated `PRE` control | Adjust global preamp from `-12...+12 dB`; double-click resets to `0 dB` |

Modern EQ specifics:
- 21 compact faders across the full slider strip
- Integrated glowing `PRE` control in the graph/header strip instead of a dedicated left preamp slider
- All 21 frequency labels are shown in-window using compact formatting (`1K`, `1.4K`, `2K`, etc.)
- Graph background uses per-band mini tracks so it visually echoes the fader lanes instead of a single connected fill

### EQ Synchronization

When EQ settings change, both pipelines are updated:

```swift
func setEQBand(_ band: Int, gain: Float) {
    let clampedGain = max(-12, min(12, gain))
    eqNode.bands[band].gain = clampedGain      // Local pipeline
    streamingPlayer?.setEQBand(band, gain: clampedGain)  // Streaming pipeline
}
```

The whole-EQ setters (`setEQEnabled`, `setPreamp`, `setClassicEQ`, so presets) post
`.eqChangedOutsideEqualizer` with the engine as its object, so everything showing the EQ follows a
change made anywhere else, stopped or not: the Equalizer windows reload their sliders, and an AIMP
skin's EQ key, sliders and curve redraw (`AIMPSkinAudioEngineHost`, which observes its own engine).
`setEQBand` does not post: the slider being dragged already shows it.

## Reference Tuning and Playback Speed

Reference Tuning shifts playback pitch by a precise cents offset to retune content from one reference frequency to another (e.g. A=440 → A=432). It is implemented as a shared `PitchTuningController` (`Audio/PitchTuningController.swift`) that owns the local `AVAudioUnitTimePitch` node and creates one configured streaming pitch node per AudioStreaming player. This keeps the primary and Sweet Fades crossfade streaming graphs independent while driving all nodes from the same state.

Playback Speed is also owned by `PitchTuningController`, but it is a tempo/time-stretch control, not a pitch shift. The supported user range is `0.25×...4.0×`; `1.0×` is normal speed. Pitch is preserved while tempo changes.

### Graph placement

Local graph: `playerNode + crossfadePlayerNode → mixerNode → profileNode → localPitchNode → eqNode → sound effects → WOW → mainMixerNode` (the profile node is `eq-profiles`'). Placing the pitch node **after** the mixer means a single node handles both the primary and crossfade players, and the spectrum tap on `mixerNode` keeps capturing pre-pitch (source) frequencies — the analyzer shows the source content's spectrum, not the shifted output. This is a deliberate trade-off; moving the tap onto `localPitchNode` would invert it.

Streaming graph: each `StreamingAudioPlayer` receives its own node from `PitchTuningController.makeStreamingPitchNode()` and attaches it between the profile node and the EQ node, the same place as the local chain (AudioStreaming wires custom nodes in attach order). These streaming pitch nodes only carry Reference Tuning cents: they always keep `node.rate = 1.0`. Streaming tempo is applied through AudioStreaming's own private `rateNode` via `StreamingAudioPlayer.rate` / `AudioPlayer.rate`. This avoids double-applying rate when Reference Tuning and Playback Speed are used together.

When `AudioEngine.setPlaybackSpeed(_:)` changes the rate, it updates the controller, persists the preference, applies the rate to the active primary streaming player, and applies it to the crossfade streaming player if one exists. Newly-created streaming players must immediately inherit `tuningController.rate`.

### Math and clamp

Cents offset = `1200 · log2(target / source)` (e.g. 440 → 432 ≈ −31.766 cents). `AVAudioUnitTimePitch.pitch` is in cents, ±2400. The controller clamps `appliedCents` to that range; the Custom… dialog validates input at entry time and rejects out-of-range frequencies rather than silently clamping.

Playback Speed clamps via `PitchTuningController.minRate` / `maxRate` (`0.25...4.0`). Local file time display is wall-clock based, so local `currentTime` must multiply elapsed wall time by `playbackSpeed`; streaming time comes from AudioStreaming's own player progress.

### Local time baseline (`_currentTime` + `playbackStartDate`)

For local playback the `currentTime` getter returns `_currentTime + (now − playbackStartDate) · playbackSpeed` while `state == .playing` (`AudioEngine+TimeUpdates.swift`, `currentTime`). `_currentTime` is a base offset re-established only at discrete events (load → 0, seek, pause, speed change); the 0.1s UI timer (`startTimeUpdates`) only *reads* `currentTime`, it never advances the baseline. The streaming and cast branches of the getter ignore `playbackStartDate` entirely.

**Invariant:** any code that resets `playbackStartDate = Date()` while already playing locally must first fold the elapsed time into the baseline, or `currentTime` collapses back to the stale `_currentTime`:

```swift
_currentTime = currentTime          // capture true position (old startDate still set)
lastReportedTime = _currentTime
playbackStartDate = Date()          // now safe to re-baseline
```

`setPlaybackSpeed(_:)` follows this idiom. `play()` also folds on a redundant press while playing (issue #348) but gates on `state == .playing` **and the active local node still playing**. The node clause is essential: the pipeline-reload path (`commitLoadedLocalTrack`) zeroes `_currentTime` and stops the node while leaving `state == .playing`, so folding there would read a stale `playbackStartDate` and jump the clock *forward*. The active node is `crossfadePlayerNode` when `crossfadePlayerIsActive` (e.g. after a completed Sweet Fades crossfade) and `playerNode` otherwise — check the right one (`crossfadePlayerIsActive ? crossfadePlayerNode.isPlaying : playerNode.isPlaying`), or a post-crossfade press folds against the wrong (stopped) node and the rewind returns. A genuine continuous-playback press is the only case that folds.

### Persistence and overrides

UserDefaults keys (mirrors EQ/volume normalization pattern):

- `referenceTuningEnabled: Bool`
- `referenceTuningSourceHz: Double` (default 440)
- `referenceTuningTargetHz: Double` (default 432)
- `playbackSpeedRate: Float` (default 1.0; `UserDefaults.float(forKey:) == 0` means missing/default)

CLI flags (`--tuning`, `--tuning-source`, `--tuning-offset-cents`) provide session-only overrides — they do not write back to UserDefaults, matching `--volume` and `--eq`.

### Casting

Casting paths (Sonos / Chromecast / DLNA) hand the remote renderer a stream URL with no local AVFoundation graph to insert into, so Reference Tuning and Playback Speed are intentionally unavailable while casting. Their menus grey out with a "Not available while casting" tooltip; `engine.isAnyCastingActive` is the gate. The persisted speed remains stored and resumes for local/HTTP playback after casting ends.

## WMP WOW and TruBass

**Playback ▸ Effects ▸ SRS** (and a `.wmz`'s SRS controls) drive an optional stereo butterfly and bass
enhancement stage after EQ/tuning in both audio pipelines. Read [the design and implementation reference](../wmp-skin-guide/reference/audio-enhancements.md)
before changing `WMPWOWAudioUnit`, `WMPTruBassDSP`, or their graph integration. The controller follows
Reference Tuning’s per-player node ownership. It is app-wide in every skin family and persists in
UserDefaults (`srsEnabled`, `srsWOWLevel`, `srsTruBassLevel`, `srsSpeakerSize`).

## Sound effects: echo, reverb, flanger, chorus

**Playback ▸ Effects** (`ContextMenuBuilder+Effects.swift`) and an AIMP skin's effect knobs drive
`SoundEffectsController` (`Audio/SoundEffects.swift`), one app-wide setting in every skin family,
persisted as JSON under `soundEffects`. Its nodes sit between the EQ and WOW in both pipelines, in
signal order: `ModulationAudioUnit` (the flanger, then the chorus: `ModulatedDelayKernel`, a delay
line swept by a slow sine, 1 ms + depth for the flanger with feedback, 15 ms + depth for the chorus
with none and the right channel a quarter cycle behind), Apple's `AVAudioUnitDelay` (echo, its
repeats low-passed at 6 kHz) and `AVAudioUnitReverb` (a factory preset). Each comes from an
`AudioUnitFanout`, one local node and one per AudioStreaming player, as WOW's does; graph
replacement makes fresh local nodes (`replaceLocalNodes`). An effect is heard while it is on, at its
Mix: off, Apple's two are bypassed and the kernel skips its line, so the chain is the dry signal
sample for sample (`SoundEffectsTests`). A reverb's preset is reloaded only when its room changes,
not on every turn of a knob. VLC's video audio bypasses both engines, as for the EQ.

Each effect's window (`Windows/SoundEffects/SoundEffectWindowController.swift`, #1167) and the MCP
`effects` tool read one table of settings, `SoundEffect.parameters` (`Audio/SoundEffectParameters.swift`):
id, range in display units, `scale` to the stored value, step, and a logarithmic slider for Speed and
Delay. Ranges stay inside the kernel's 40 ms line and 0.9 feedback. A click, a stepper step or an
entered value writes with `update` (saved and announced at once); a slider drag or a knob writes with
`adjust` (heard at once, saved and announced 0.5 s after the last value, or by `savePending` at quit). Mix through the table writes
`mix[effect]` (`settings[mixOf:]`) and never switches the effect on; `setMix` (a skin's knob) still
does. Presets (`Audio/SoundEffectPresets.swift`) carry only their effect's fields
(`SoundEffectSettings.take`), never `on`: built-in ones per effect, Default first. The user's are
`SoundEffectPresetStore` (`controller.presetStore`), which owns their naming, dedupe and UserDefaults
`soundEffectPresets`; the graph never reads it, and a built-in name cannot be saved over. Saving or
deleting a preset posts `.soundEffectsDidChange`, which every open effect window re-reads. The window's Delete
removes the preset its popup shows (`shownPreset`: the last pick while its values match, else the first
that matches), so a saved preset found after relaunch is deletable; Save… snapshots the values after a
refresh, so a change not yet shown is not saved unseen. An open
window observes the model only while it is open. A value field is updated from the model unless it holds typing
not yet entered (its text differs from what the window last showed); Return, Tab, a click
elsewhere, Save…, a preset pick or closing the window enters it, and an untouched field writes nothing. No
field is focused when a window opens. Sound effects are unavailable while casting
(`AudioEngine.soundEffectsUnavailable`), the one rule the Effects menu, the windows and `effects` share.

## Spectrum Analyzer

Both pipelines feed spectrum data to the UI for visualization.

### Processing Pipeline

1. **Sample extraction** - Get float samples from PCM buffer (mono-mix stereo)
2. **Windowing** - Apply Hann window to reduce spectral leakage
3. **FFT** - 2048-point DFT using Accelerate framework
4. **Magnitude calculation** - Convert complex output to magnitudes
5. **Band aggregation** - Accurate mode is pipeline-specific; adaptive/dynamic modes interpolate at band center frequencies
6. **Frequency weighting** - Apply compensation curve (adaptive/dynamic modes)
7. **Normalization** - Scale based on selected mode
8. **Smoothing** - Fast attack, slow decay for visual appeal

### Normalization Modes

| Mode | Gain Control | Preserves Balance | Best For |
|------|--------------|-------------------|----------|
| **Accurate** | Fixed dB mapping | Yes (true levels) | Technical analysis |
| **Adaptive** | Global adaptive | Yes (scaled together) | General listening |
| **Dynamic** | Per-region (bass/mid/treble) | No (independent) | Visual appeal |

### Shared Processing And Accurate-Mode Difference

Both local and streaming use a **2048-point FFT** and 75 logarithmic output bands:
- FFT size: 2048 samples
- Bin width: ~21.5 Hz at 44.1kHz
- Latency: ~46ms

Accurate mode is not identical across pipelines:
- **Local `AudioEngine`:** BeSpec-style peak aggregation per band, calibrated by `2 / sqrt(fftSize)`, mapped from `-20...0 dB`.
- **Streaming `StreamingAudioPlayer`:** RMS power integration per band with bandwidth compensation, mapped from `0...40 dB`.

Adaptive and dynamic modes use the same algorithm shape in both pipelines: center-bin interpolation, bandwidth scaling, frequency weighting, adaptive normalization, and fast-attack/slow-decay smoothing.

### Volume-Independent Visualizations

Spectrum analyzer and ProjectM show audio levels independently of user volume:

**Local:** Tap on `mixerNode` before volume control (mainMixerNode.outputVolume)

**Streaming:** AudioStreaming's `frameFiltering` captures after volume, so `processAudioBuffer()` compensates by dividing samples by current volume (capped at 20x).

## Waveform Window Pipeline

The waveform window shares the audio engine but intentionally does not share the same demand gate as FFT/spectrum analysis.

### Local Files

- `WaveformCacheService` opens the active file with `AVAudioFile`
- Decodes PCM in chunks and stores max absolute amplitude into 4096 buckets
- **The reduction is vectorised, never per sample.** `WaveformBucketAccumulator.addSamples` takes a
  chunk of one channel and runs one `vDSP_maxmgv` per bucket it spans; call it once per channel.
  The per-frame `add(frameAmplitude:at:)` path (a format lookup and a throwing generic call per
  sample) cost 26x the decode itself — 3.9 s for a 7-minute FLAC, 11.5 s for a 20-minute MP3 in a
  debug build, against 0.19 s and 0.56 s now. It remains only as the fallback for non-Float32 buffers,
  and `WaveformBucketAccumulatorTests` pins the two paths to identical buckets.
- **One generation per cache key.** `loadSnapshot` shares an in-flight `Task` per key: the window
  reloads on track change, on show and on every rebuild (a skin switch rebuilds it), and each reload
  used to start its own decode — for a Plex stream its own full download — while cancelling the last.
  The shared task is unstructured, so a caller's cancellation does not discard nearly-finished work;
  it completes and is cached. What cancels it is a `loadSnapshot` for a *different* key (the user
  moved on), so skipping through Plex tracks does not leave a full download running per track. The
  decode loops (`generateLocalSnapshot`, the asset-reader path) are `nonisolated`: they never
  suspend, and on the actor they would block that cancel, and every cache hit, until they finished.
- Every generation logs `WaveformCacheService: Generated waveform for <source> in N.NNs` (or
  `…generation failed for <source> after N.NNs: <error>`) — grep that first when a waveform is slow.
- Persists snapshots under `~/Library/Application Support/NullPlayer/WaveformCache/`
- Cache key is based on canonical path + file size + modification date

### Streams

- Live path:
  - `AudioEngine` and `StreamingAudioPlayer` emit `.audioWaveform576DataUpdated`
  - `BaseWaveformView` listens only for non-file audio tracks
  - `StreamingWaveformAccumulator` builds progressive seekable waveforms for timed streams, and rolling non-seekable waveforms for live/radio streams
- Prerender path (service-backed tracks with stable identity + known duration):
  - `WaveformCacheService` can prerender remote waveforms and persist them as seekable snapshots
  - Service cache key: `WaveformCacheService.serviceCacheKey(serviceIdentity:duration:bitrate:sampleRate:)`
  - Live placeholders or unknown-duration streams skip prerender and stay on live accumulation
  - Generation tries `AVAssetReader` first, then falls back to URL download + local decode. For a
    Plex HTTP stream the reader always fails (`Failed to create asset reader: Operation Stopped`), so
    the real cost is the download plus the local decode above
  - Once a seekable service prerender is ready, `BaseWaveformView` freezes on that snapshot and ignores subsequent live 576-sample chunks for the same track

### Consumer Gating

Do not assume spectrum demand implies waveform demand.

- `AudioEngine.spectrumConsumers` controls FFT/spectrum work
- `AudioEngine.waveformConsumers` controls 576-sample waveform chunk generation
- `AudioEngine.stereoConsumers` controls separate L/R downsampled PCM (`.audioStereoPCMDataUpdated`)
- `AudioEngine.magnitudesConsumers` controls raw linear FFT magnitudes (`.audioFFTMagnitudesUpdated`)
- The waveform window registers a waveform consumer only while visible on a non-file audio track
- `SpectrumAnalyzerView` registers a waveform consumer only while `qualityMode == .visClassicExact` and the analyzer is actively rendering
- The Audio Analyzer window registers per-pane consumers (see audio-analysis-window skill); a closed window deregisters all of them

This split matters for CPU usage: hidden waveform windows and inactive `vis_classic` views should not keep paying the live waveform callback cost.

### Stereo PCM and FFT-magnitudes paths (Audio Analyzer)

Two analysis-only paths exist alongside the mono PCM/spectrum/waveform feeds, each gated by its own
consumer set so it costs nothing when unused:

- **`.audioStereoPCMDataUpdated`** — `["left": [Float](512), "right": [Float](512), "sampleRate": Double]`.
  Separate downsampled L/R buffers (mono streams are duplicated into both). Gated by `stereoNeeded`.
- **`.audioFFTMagnitudesUpdated`** — `["magnitudes": [Float](fftSize/2 linear), "sampleRate": Double, "fftSize": Int]`.
  Raw **linear** FFT magnitudes (not dB, not the 75-band normalized spectrum). The FFT runs when
  `spectrumNeeded || magnitudesNeeded`; this notification is posted right after the magnitudes are
  computed, gated by `magnitudesNeeded`, and the 75-band spectrum work is gated separately by
  `spectrumNeeded`. So a magnitudes consumer is independent — it does not require a spectrum consumer.

**Both paths are wired in `AudioEngine` (local) and `StreamingAudioPlayer` (streaming) and emit the
identical payload shape.** A consumer listening to only one path silently misses the other engine — the
`stereoNeeded`/`magnitudesNeeded` mirror flags bridge engine → streaming the same way `spectrumNeeded` does.

### Consuming tap notifications safely — never observe on `queue: .main` ⚠️

`.audioPCMDataUpdated`, `.audioStereoPCMDataUpdated`, `.audioFFTMagnitudesUpdated`, and
`.audioWaveform576DataUpdated` are posted **directly from the realtime audio tap thread** (see
`AudioEngine.processAudioBuffer`; `.audioSpectrumDataUpdated` is the exception — it is dispatched to
main at the source). `NotificationCenter` delivers a `queue:`-based observer **synchronously**: it
enqueues an `NSOperation` on that queue and calls `waitUntilFinished`. So an observer registered with
`queue: .main` blocks the audio tap thread on the main queue.

That deadlocks against tap teardown: `AudioEngine.commitLoadedLocalTrack` calls
`mixerNode.removeTap(onBus:)` on the **main thread**, which waits on the AVFoundation RealtimeMessenger
lock the tap thread holds while it is blocked posting to main. Rapid track loads (e.g. spamming Play)
make teardown coincide with a tap callback and hang the app.

**Correct pattern for any window/view consuming these tap notifications** — register with `queue: nil`
(runs synchronously on the posting thread, no `OperationQueue` wait) and hop to main yourself:

```swift
observer = NotificationCenter.default.addObserver(
    forName: .audioPCMDataUpdated, object: nil, queue: nil   // NOT .main
) { note in
    guard let pcm = note.userInfo?["pcm"] as? [Float] else { return }
    DispatchQueue.main.async { [weak self] in
        self?.ingest(pcm)   // UI / mutable state touched only on main
    }
}
```

This is poster-agnostic, so it covers both the `AudioEngine` and `StreamingAudioPlayer` posting paths.
Reference implementations: `BaseWaveformView`, `PeppyMeterLevelModel`, `ScopePaneView`, `OctavePaneView`.
Views needing lowest latency (e.g. `ProjectMView`, `SpectrumAnalyzerView`) instead do their work
directly on the posting thread with their own locking — also `queue: nil`, just no main hop. Either way,
**never `queue: .main`** for a tap-posted notification.

## BPM Detection

Real-time BPM detection using **aubio** 0.4.9's tempo code, compiled into the app from source (no dylib):

1. Mono-mixed PCM samples fed in 512-sample hops
2. aubio's `aubio_tempo_t` performs onset detection + beat tracking
3. Median filter over last 10 readings for stability
4. Posts `.bpmUpdated` notification (throttled to 1/second)
5. Displays only when confidence >= 0.05

**Source (`Sources/CAubio/`):** the 16 upstream 0.4.9 `.c` files that tempo detection needs, and their headers, unedited, under
`upstream/` with `COPYING` (GPL-3.0). `include/` holds only the `CAubio` module map, which points at those headers.
Built with Accelerate and single precision (`HAVE_ACCELERATE`), the setup of the Homebrew dylib it
replaced. Do not add `io/`: it needs libsndfile. **To update:** take the new upstream tarball, check its
SHA-256, copy the same files, and confirm beat hops and BPM match the previous version on the click and
real-track inputs before committing.

**Integration:**
- Both `AudioEngine` and `StreamingAudioPlayer` own a `BPMDetector`
- Fed every tap buffer whole, mixed to mono, ahead of the spectrum's 2048-frame slice and 60 Hz throttle. aubio treats its input as one continuous signal: feeding it only the FFT's slice of each ~4410-frame buffer squeezed time and broke the tempo.
- Runs while a spectrum, magnitudes or beat consumer is registered (`addBeatConsumer` keeps it running with no spectrum shown)
- Also posts `.audioBeatsUpdated` per tap buffer on the audio thread: `beats` ([Bool], whether aubio put a beat in each 512-sample hop) and `hopMs`. AVS's advanced beat detection consumes it (`avs-port`)
- Display reset on track change

**Key Files:**
- `Audio/BPMDetector.swift`
- `Audio/AudioEngine+SpectrumTap.swift`
- `Audio/StreamingAudioPlayer.swift`

## ProjectM Visualization

### Low-Latency PCM Delivery

PCM data is pushed directly via `NotificationCenter`:

```swift
NotificationCenter.default.post(
    name: .audioPCMDataUpdated,
    object: self,
    userInfo: ["pcm": pcmSamples, "sampleRate": sampleRate]
)
```

Eliminates polling latency - total latency now **15-20ms** (down from 60-80ms).

### Idle Mode

When audio isn't playing:
- Beat sensitivity reduced from 1.0 to 0.2
- Visualization continues but responds less dramatically
- Auto-returns to normal when music starts

### Fullscreen & Controls

- Press **F** to toggle fullscreen
- Press **Escape** to exit
- Arrow keys: Next/Previous preset
- **R**: Random preset
- **L**: Toggle preset lock

## File Support

### Local Playback (AVAudioEngine)
MP3, M4A (AAC, ALAC, or Opus via the decode fallback in *Opus in MPEG-4 local files*), AAC, WAV,
AIFF, FLAC, ALAC, OGG. Bare `.opus` (Ogg Opus) is not in `AudioFileValidator.supportedExtensions`.

Route-change graph rebuilds catch Objective-C exceptions from disconnect/connect via `ObjCExceptionCatcher`; Swift `do/catch` cannot catch them. `AudioGraphRecoveryCoordinator` owns the typed deferred/retry lifecycle and pending playback intent; `AudioEngine` owns only AVFoundation graph mutation and playback restoration. An exception can leave a partially mutated graph (including persistent `-10868` failures after long idle periods). Recovery replaces the engine and the local nodes, including the controller's local pitch node and the EQ profile node, but keeps the WMP WOW node and re-attaches it (`testReplacementCarriesTheSRSNodeIntoTheNewGraph`), then restores output selection, EQ layout/gains/preamp/bypass, pitch/rate, volume, and balance. Streaming pitch nodes remain independent. If the saved output device is gone, replacement falls back to the system default rather than failing every retry. Configuration observers move to the new engine; stale notifications from the retired engine are ignored. Invalidate playback completion generations before stopping old players.

Local graph recovery gates only playback paths that use the local graph. Streaming renders through AudioStreaming's own engine and EQ, so `play()`'s streaming branch and `loadStreamingTrack` are deliberately ungated — a local graph awaiting replacement must never block a stream.

Casting stops the local players (`stopLocalForCasting()` → `haltAudioOutput()`), which discards everything scheduled on it. When a cast ends, `stopCastPlayback()` leaves the local file where Stop leaves it — position 0, file queued again via `resetStoppedTransportToStart`, which Stop (`stopLocalOnly`) shares — because `play()` sees `audioFile` still set, skips the reload, and would otherwise run an empty node: the clock advances, the output device runs, and nothing is heard (`AudioEngineCastHandoffTests`). It stops the node before re-queueing — a Stop pressed during the cast (Sonos soft stop, or Chromecast Stop, which also ends the cast) already queued the file through `stopLocalOnly`, and a second copy would play the file twice. A track picked during the cast replaces only `currentIndex`/`currentTrack`, never `audioFile`, so when `audioFile.url` is not the current track's the file is dropped instead, and `play()`'s pipeline-reload check loads the track on screen. Every local schedule of the current track — load, seek, Stop, Stop Casting, graph rebuild — goes through `scheduleLocalFile(_:fromTrackPosition:generation:)`, which takes a position within the track and adds the cue track's `cueStartOffset`, so none can start a cue track at the file's first track (`testReplacementReschedulesCueTrackAtItsOffset`). Position 0 schedules the whole file; a later start uses a segment, whose frame count is 32-bit.

A configuration change during streaming leaves the local engine paused and does **not** restart it: streaming renders through AudioStreaming's own engine, the spectrum tap is not on the local mixer while streaming, and the next local `play()` starts the engine itself. The local graph is still reconnected so it is ready when playback returns to a file.

The configuration-change notification arrives on an unspecified thread. Only the lock-guarded rebuild flag may be read there; `engine` is a `var` reassigned on main during replacement, so engine identity is compared after the hop to main. Notifications arriving mid-rebuild are dropped — most are provoked by the rebuild's own mutation — but recorded: a completed rebuild re-reads its output format and rebuilds once more if it no longer matches what was connected, which is what keeps a genuine device change from being lost without looping on self-provoked ones. Recovery state is reset when the debounced rebuild actually runs, not when the notification arrives — clearing it early opens a window where playback paths see a ready gate and schedule onto a graph that has not been rebuilt.

If replacement cannot recover the device, deferred retries back off from 250 ms to 4 seconds and stop after six retries. A fresh Play request or device-change notification permits another recovery cycle. Stop/Pause clear deferred playback intent so recovery cannot restart canceled playback. A user request held for recovery must be held as what it asked for: `playTrack(at:)` checks the graph before loading and holds `.playTrack(index:)`, and Play Now holds `.playNow(PlayNowRequest)`, because `loadTrack` holds only `.loadTrack(index:)` (load, no autoplay), and a following `play()` would replace that intent with `.play` for whatever track was loaded before the cast. A held Play Now replays through `startPlayNowLocally`, keeping Play Now's rules — skip a bad file no further than the last inserted track, take the inserted tracks back out if none opens — while `PlayNowRequest.isInPlace` says its tracks are still where it put them; if the playlist was edited meanwhile, it plays the chosen track as a plain `playTrack(at:)`. `playbackUsesLocalAudioGraph` is false for video, which plays in its own window, so neither path holds a video. Tests in `AudioEngineGraphRecoveryTests` inject Objective-C exceptions into disconnect/connect to exercise replacement and persistent-failure exhaustion without waiting days.

### Debugging a live defect

For a screen-only audio defect, read `skills/testing/SKILL.md` and `skills/winamp-modern-skin-guide/reference/harness.md` § *Debugging a live defect* before diagnosis. For graph failures, capture the disconnect/connect failure and subsequent replacement/retry logs; preserve the affected process until its route and engine state have been inspected.

### Streaming Playback (AudioStreaming)
HTTP/HTTPS URLs with MP3, AAC, Ogg Vorbis

**M4A Limitation:** Only "fast-start" optimized M4A files supported. Non-optimized M4A (moov atom at end) will fail. Fix with: `ffmpeg -i input.m4a -movflags +faststart output.m4a`

## Recording (`AudioRecorder`)

AIMP's Record key (`acPlayerRadioCapture`) is a tape deck: it records whatever the app plays.
- **Capture point:** a `ProcessAudioTap(role: .recording)` (unmuted) on the app's own output, so the local
  engine, the streaming engine and VLC's video audio are all heard after the EQ, pitch and WOW.
  Tapping an engine instead cannot reach video. Casting stops local audio, so nothing is recorded
  then; a pause records silence.
- **Line level:** the tap hears the signal after the volume, so each buffer is multiplied by
  `AudioRecorder.gain(forVolume:video:)`: 1/volume for both engines, 1/volume³ while a video plays,
  as VLC applies its volume cubed (measured with a tone; the local engine and a stream recorded
  identically at 100/40/20% and 60/30%). The volume counts as no lower than 0.05 and is polled at
  20 Hz, through the `gain` closure the caller of `toggle(gain:report:)` supplies (AIMP's host): the
  recorder reads no window state itself. At 0 or muted the recording is silence.
- **File:** a float CAF in `AudioRecorder.folder` (`recording.folder`, else
  `~/Music/NullPlayer Recordings/`), written by `ExtAudioFileWriteAsync` (primed off the IO
  thread). Stop encodes it with ffmpeg to `RecordingFormat.saved` (`recording.format`) through
  `RecordingEffects.saved` and deletes the CAF, then hands the outcome to the caller's `report`
  (`AudioRecorder.Event`: not started, kept as CAF, encoded). `AudioRecorderUI.present` shows it:
  an alert, or `RipTagsPanel` with its Add to Library box. Without ffmpeg, or if it fails, the CAF
  is kept and the alert says where. A quit leaves the CAF.
- **Threads:** the IO proc retains a `RecordingWriter` (file, gain, scratch buffers, first write
  error, behind one lock it holds through each write), never the `RecordingSession`, so nothing it
  touches is freed under it whatever order the HAL stops and destroys in; `finish()` takes the file
  out under the lock before closing it. The gain is set before the tap starts, so no buffer is
  written at the wrong level.
- **Failures:** `ExtAudioFileWriteAsync` and the close report errors late; the first is kept. The
  50 ms timer stops a failed recording (the Record key goes dark) and reports
  `Event.failed`: "Recording Incomplete", the partial CAF kept, not encoded.
- **Names:** `Recording yyyy-MM-dd HH.mm.ss.SSS`, to the millisecond, so two starts never share a
  CAF; the encoded file keeps the name.
- **Who ends it:** Record again, the user's Stop, leaving AIMP mode, or a quit (left as CAF). A
  skin script's or timer's Stop stops playback but not a recording (`AIMPSkinRuntime.perform(_:byUser:)`).
- **Effects** (`RecordingEffects`, ffmpeg filters only, no new dependency): Cassette Effect at
  three strengths (head bump, low-pass at 15/12.5/9 kHz, tanh soft clip, `vibrato` wow at 0.6 Hz
  and flutter at 7 Hz, pink hiss about 71/65/57 dB down mixed in as a second `lavfi` input), and
  Remove Hiss (`afftdn`, 6/12/24 dB), which runs first. Every setting is encoded through real
  ffmpeg in `AudioRecorderTests`. The settings menu is `AudioRecorderUI.settingsMenuItem()`;
  `ContextMenuBuilder.addRecordingMenu` puts it in the player menu and the menu bar's Playback menu,
  gated there once on `controllerFamily == .aimp`.

## Playback Reporters

### Plex
- Timeline updates every 10 seconds
- **Music is never scrobbled**: the server counts the play itself from the timeline updates, about
  halfway through the song. `/:/scrobble` on top counted every song twice
- Video is scrobbled at 90% or the end, after at least 60 seconds of play, from the video window only.
  A cast started outside that window is not scrobbled (`playback-flows.md` § *Scrobbling*)
- Supports both audio (`PlexPlaybackReporter`) and video (`PlexVideoPlaybackReporter`)

### Subsonic/Navidrome
- "Now playing" on track start
- Scrobble at 50% or 4 minutes, whichever comes first

### Jellyfin
- Session API for "now playing"
- Progress updates with ticks (1 tick = 10,000 ns)
- Same scrobbling rules as Subsonic
- Supports both audio (`JellyfinPlaybackReporter`) and video (`JellyfinVideoPlaybackReporter`)

### Emby
- Session API for "now playing" (same structure as Jellyfin)
- Progress updates with ticks (1 tick = 10,000 ns)
- Scrobble at 50% or 4 minutes, whichever comes first
- Supports both audio (`EmbyPlaybackReporter`) and video (`EmbyVideoPlaybackReporter`)

## Dependencies

| Library | Purpose | Version |
|---------|---------|---------|
| AVFoundation | Local file playback, EQ | System |
| Accelerate | FFT for spectrum analysis | System |
| CoreAudio | Output device management | System |
| [AudioStreaming](https://github.com/dimitris-c/AudioStreaming) | HTTP streaming | 1.4.0+ |
| [aubio](https://aubio.org) | BPM/tempo detection | 0.4.9+ |

## Additional Documentation

For detailed information, see:
- [audio-pipelines.md](audio-pipelines.md) - Gapless playback, Sweet Fades (incl. Fade Out Only), Fade on Pause/Resume, volume normalization
- [playback-flows.md](playback-flows.md) - Plex Radio/Mix, Subsonic streaming, output device selection
- [spectrum-algorithms.md](spectrum-algorithms.md) - Complete spectrum analysis algorithms for all three modes

## Key Files

| Area | Files |
|------|-------|
| Core | `Audio/AudioEngine.swift` and `Audio/AudioEngine+*.swift`, `Audio/AudioGraphRecoveryCoordinator.swift`, `Audio/StreamingAudioPlayer.swift` |
| EQ | EQ node configuration in AudioEngine, StreamingAudioPlayer |
| Spectrum | `Audio/AudioEngine+SpectrumTap.swift` (FFT processing) |
| BPM | `Audio/BPMDetector.swift` |
| Output devices | `Audio/AudioOutputManager.swift` |
| Track URL resolution | `Audio/StreamingTrackResolver.swift`, `Audio/StreamingTrackResolver+Queue.swift` (a restored queue) |
| File validation | `Audio/AudioFileValidator.swift` |
| ProjectM | `Visualization/ProjectMWrapper.swift`, `Windows/ProjectM/` |
| Reporters | `Plex/PlexPlaybackReporter.swift`, `Plex/PlexVideoPlaybackReporter.swift`, `Subsonic/SubsonicPlaybackReporter.swift`, `Jellyfin/JellyfinPlaybackReporter.swift`, `Jellyfin/JellyfinVideoPlaybackReporter.swift`, `Emby/EmbyPlaybackReporter.swift`, `Emby/EmbyVideoPlaybackReporter.swift` |

## Debugging a live defect

For an audio-control defect that only reproduces on screen, read `skills/live-ui-testing/SKILL.md`
and `skills/winamp-modern-skin-guide/reference/harness.md` § *Debugging a live defect*. Instrument
the control-to-engine path before changing DSP; use offline PCM tests for sample-level behavior.

Before instrumenting, take a playback snapshot (`skills/app-control/scripts/playback-snapshot.sh`,
see `app-control`): engine and player state, a measured main-mixer level, graph recovery with its
pending intent, and the device the output unit is really bound to. The level is taken after the
volume control: with `engine volume` above 0 and audible source material, `player.playing=true`
with an advancing `player.sampleTime` and `mainMixerPeak=0` is an empty schedule, not a routing
fault.

## Credential-safe logging

Use `URL.redacted` from `Utilities/URL+Redacted.swift` whenever logging a media,
artwork, radio, or casting URL. Use `String.redactingSensitiveURLQueryItems` for
error descriptions and strings containing URLs, including optional diagnostics.
These helpers are for log output only: requests, track URLs, and persistence
must retain the original values.

The shared helper covers Plex, Subsonic/Navidrome, Jellyfin/Emby, common radio
auth/signature parameters, URL user info, nested/escaped query delimiters, JSON
credential fields, auth headers, and LocalMediaServer capability paths.
Never log a standalone capability token in full: log `logToken(_:)`'s
four-character prefix, which keeps one stream followable across registration,
proxying, and completion without publishing the token.

Response bodies go through the helper rather than being dropped — a SOAP
fault's `errorCode` and a server's error JSON are the primary diagnostics for
casting and server failures. Bound them with `prefix(500)` (Plex: 1000) and
redact. UPnP's gated logger redacts the formatted message before emitting it,
so its call sites pass the body directly.

Regression coverage lives in `Tests/NullPlayerAppTests/SensitiveURLRedactionTests.swift`.
