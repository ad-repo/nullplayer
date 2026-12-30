# Windows Media Player (`.wmz`) — open backlog

The only live backlog for the WMP skin subsystem, and a list of open rows — nothing else. Read
`skills/wmp-skin-guide/SKILL.md` before picking anything up.

- `.wal` work goes in [`WINAMP5_TASKS.md`](WINAMP5_TASKS.md); the shared video path goes in
  [`MISC_TASKS.md`](MISC_TASKS.md) (read M5 before any `.wmz` video work), as do the local library
  and the playlist-playback path.
- Closed rows move to [`docs/wmp-skin/wmp-backlog-archive.md`](../docs/wmp-skin/wmp-backlog-archive.md)
  in the change that closes them. That file's § *Issuing a number* holds the next free number.
- A row with a defect in the row itself goes to [`LOW_QUALITY_TASKS.md`](LOW_QUALITY_TASKS.md);
  re-measure before reviving anything from it.
- Retired tier prose and post-mortems of closed rows:
  [`docs/wmp-skin/wmp-backlog-notes-archive.md`](../docs/wmp-skin/wmp-backlog-notes-archive.md).

**Every Reach below is authored demand, not result, and several are stale — re-measure a row before
taking it**, especially one whose evidence predates a change to the same subsystem. `harness/instrument.md`
§ *Numbers that are void, and why* lists which classes of count must be re-derived; a corpus number
taken with bare `grep` is not a corpus number. Only a dumped PNG or a `SCRIPT-DIAG` line sees a
rendering defect, and no headless instrument here reaches a hover, drag, tab, scroll or playing
state — that work needs the live loop (`skills/live-ui-testing`, `harness.md` § *Debugging a live
defect*).

## Script runtime

| ID | Item | Reach | Notes |
|---|---|---|---|
| W327 | A `.wmz` skin's library catalog does not check which server its playlists come from, so a skin can list or play another server's playlist | **Read from code 2026-12-28, not reproduced.** Found by CodeRabbit on PR #1284 and confirmed in the code; `main` had both gaps before that PR. Needs two servers of one kind, and for the second gap the same playlist id on both | Two gaps, one cause. **Listing:** `WMPLibrarySource.rebuild()` calls `LibrarySourcePlaylist.list(of:)` without asking `selected.isConnected`, and the manager answers for the server it is connected to. With B selected while A is still connected, A's playlists are stored under B's `sourceID`, and tracks already loaded for one of them are kept for a playlist of B's with the same id. **Playing:** in `WMPMainWindowController.fetchLibraryDemands` a `play:` demand carries only the playlist's id; if the source changes before its fetch starts, the new source's playlist with that id is fetched and played. **Direction:** list only while the source is connected, before and after the fetch, as `SourcePlaylists.refresh` does, and keep `catalog.sourceID` with the play request, dropping the play when it differs. **Check first:** that a rebuild always follows the connection, as this observer does not hear connections (`hearsConnections`), only the preload after one. **First step:** a failing test beside `testAWMPSkinNamesThePlaylistTheQueueIs` in `LibraryBrowserPlexLaunchTests`, whose `PlexStub` can serve two servers that both have a playlist 7 |
| W328 | While a film plays in NullPlayer, a `.wmz` skin's Next and Previous move the audio queue behind it | **Read from code 2026-12-30, not reproduced.** Found in the review of the player keys (#1360): the skin's own buttons always did it, and **B** and **Z** now reach it too | `WMPAudioEngineHost.perform` handles play, pause, stop, seek, volume and mute for `localVideoController`, but `.next` and `.previous` fall through to `engine.next()`/`engine.previous()`. The branch for a cast film above it returns for both, so that a track does not start behind the film. The `.wal` host skips the film ±10 s (`WinampModernAudioEngineHost.next`), as Classic does. **First step:** play a film in a `.wmz` skin with songs queued, press the skin's Next, and see what plays. **Direction:** skip ±10 s, as the other two do. |

Do not add a name to `handlerNames`/`supportedEvents` without its dispatch site — `object-model/classification.md`
§ *Recognising an event is not dispatching it*. Candidate gaps already disproved (incl. the author-typo
list) are in that file § *Verified **not** gaps*; `INERT` members are § *Recognised, answered, and
nothing behind them*.

## Drawing the skin's own controls

| ID | Item | Reach | Notes |
|---|---|---|---|
| W319 | A `<PLAYLIST>` pane showing a **library** playlist draws no EQ profile marker (`∿`) on rows whose track has a profile; the queue's rows do | **Read from code 2026-11-02, not seen on screen.** Found while checking the shared playlist row format across the four skin families (Classic, Original, `.wal` and the `.wmz` queue all draw the marker, checked live on `Xbox Live Skin`). Only skins that point a pane at a library playlist (W136, `playlist1.playlist = …`) reach it | `WMPObjectModel.widgetState()` builds the library rows from `WMPLibraryCatalog.Track` and never sets `WMPPlaylistItemSnapshot.hasEQProfile`. The queue's rows get it from `EQProfileResolver.shared.appliesProfile(to:)` in `WMPAudioEngineHost`. Three things stand in the way: a catalog track is not a `Track`, so it lacks the scope keys `appliesProfile` resolves; the object model runs on the script queue, not the main actor; and `playlistRowsCache` keeps the rows for the whole catalog, so an assignment made later would never reach them. **Direction:** resolve the marker on the main actor at draw time in `WMPPlaylistSurfaceView` (it already redraws on `playlistMarkersDidChange`), keyed by the row's `sourceURL`, rather than storing it in the cached rows. **First step:** find a corpus skin that shows a library playlist in a `<PLAYLIST>`, assign a profile to one of its tracks, and confirm on screen that the marker is missing. |

## NullPlayer's own windows beside a skin

| ID | Item | Reach | Notes |
|---|---|---|---|
| W325 | `TDK`'s borrowed frame draws its ribbed strip's lines down over the content of NullPlayer's windows | **Seen live 2026-12-23** on one skin: `launch.sh TDK`, open the library at its 550×637 pt size. Not swept over the corpus | About 13 vertical lines, the pitch of the ribbing at the frame's lower left, run from roughly 40% of the window's height to the bottom rail, over the left 40% of the list, and cross the rows' text. Equalizer Studio showed them too in one capture and not in another of a different size, so it depends on the window's size. Independent of the metal ground: the same lines draw with it turned off |
| W317 | The borrowed frame has two answers to "is this edge tile sized by script?" | **Unmeasured.** Found in the PR #577 code review, not on screen: no skin is known to be drawn wrong by it | `WMPHostedFrameTemplate.note` (the repair-pass `stretchedDown`/`stretchedAcrossNodeIDs`) treats a tiled side piece as script-sized when `number(node, "height"/"width") == nil`, i.e. when the dimension is missing **or** is not a plain number. `isScriptSpannedTile` (`scriptSpans`) also requires `statedAttribute(named:) == nil`, so a dimension given as an expression (`height="jscript:…"`) counts there as authored. One of them is wrong for an expression-sized tile: `note` stretches it to the canvas over a length the build would resolve on its own, or `scriptSpans` leaves one alone that it should span. **First step:** list every tiled ring piece in the corpus whose relevant dimension is stated but not numeric. If there are none, make `note` call `isScriptSpannedTile` (a pure cleanup) and confirm every `HOSTED-FRAME` line is identical. If there are some, dump those frames under both rules and keep whichever matches what the skin draws. |

## Proposals

Suggested restructurings nobody has agreed to. Not defects: get the user's decision before building one.

| ID | Item | Reach | Notes |
|---|---|---|---|
| W326 | **Proposal, not a defect:** keep "which radio song has this skin been told of" per window, in place of the edge held in the shared snapshot | **No known wrong behaviour; nothing here is broken, and closing the row unbuilt is a fine outcome.** Proposed in the PR #1287 review (#1262), read from code only. The one effect found: with several views open, one that drops the edge on a pause has every view told again on resume, a repeat that looks harmless and was not reproduced | The one question is answered in five places in `WMPMainWindowController.swift` (over 4,000 lines): the made-up `radiosong` event, `hostEvents`, `lastTold` (which leaves an older song in `lastScriptSnapshot`), the `toldSong` case in `apply()`, and the reset to nil at the dispatch. **Suggested direction:** a `toldRadioSong` on `WMPViewPresentation`, set when its view loads; at the dispatch, raise `openstatechange` if the station is playing a song other than that one, then store it. A song named during a pause, or dropped by a Stop, stays owed without `lastTold`, the reset or the `apply()` case. Put it in a file of its own. **Before accepting it:** check that a refresh still wakes a view that has only an `openstatechange` handler. **Must keep:** the `WMPHostEventEdgeTests` radio cases, and Stop and Pause holding in `Plus! HueShifter`, live |

## Harness and tooling

Rows that make the harness cheaper to use or harder to misuse. Reach is agent effort and the
wrong-answer risk a script removes, not skins. Filed 2026-09-24 from the token-relief pass that split
`SKILL.md` into `reference/` and added `baseline_worktree.sh`, `wms_grep.py`, `png_diff.py`,
`wmp_corpus.py` and `winhelper raise|capture|capture-all`.

| ID | Item | Reach | Notes |
|---|---|---|---|

## Found during `.wmz` work, owned elsewhere

| ID | Item | Reach | Notes |
|---|---|---|---|
| W276 | A second NullPlayer instance stops a Sonos room it no longer owns | **Measured 2026-09-24** while investigating W271 (archived): with NullPlayer on another Mac still casting to **Dining Room**, a cast from this Mac stopped ~45 s in on every run — current build, the pre-main-merge build `32b20b85`, and the 2026-09-20 build `bf8d15f5` alike — and played through the moment the other Mac stopped casting. The other instance's log was not captured, so **what it sent and why always ~45 s in is unmeasured** | Not blocked, and **not a `.wmz` defect** — owned by `sonos-casting`. Nothing in `Casting/` notices that another controller has replaced its stream: `UPnPManager` never reads the renderer's `TrackURI`/`CurrentURI` back, so a displaced instance keeps its session and keeps acting on the room, and the displacing instance then reads the resulting `STOPPED` as "ended externally" and pauses. **Direction:** on each poll, compare the renderer's current URI with the one this session set; on a mismatch, drop the session quietly (return to a stopped local state, no SOAP to the room). **First step:** reproduce with two instances against one room and capture the *displaced* instance's log around the stop — that names the command. |

## Known hole

**The 2026-09-08 live-QA list was never captured** — the reporter drove Phase 5, reported "tons of
issues", and the list was lost, so every Phase 5 closure in the archive is harness-verified only.
Capture a reporter's list before ranking further Phase 5 work. What Phase 6 recovered is
`harness-history.md` § *After Phase 6*.
