# Audion face windows: the face's own, and NullPlayer's beside it

Read `../SKILL.md` first; its isolation rule binds every section here. The policy these implement is
`docs/audion-face/phase-0-decision-record.md` § *Auxiliary-window policy* and § *Button mapping*.

## The face window (`Windows/AudionFace/`)

| File | Owns |
|---|---|
| `AudionFaceMainWindowController.swift` | the `SkinFileMainWindow` controller on a shared `SkinnedBorderlessWindow` (borderless, clear, key/main-capable; `App/Skinning/`): loads the selected face off the main thread, swaps between the face and the unskinned view, sizes the window to `base` × UI scale keeping the top-left, then every window is brought back within reach (`SkinFileMainWindow.presentOnScreen`, `ensureAllWindowsOnScreen`: a smaller face after a larger one left past an edge), holds `surfaceStyle` |
| `AudionFaceMainView.swift` | Draws `AudionFaceScene`s through an `AudionFaceCanvas` at `ceil(uiScale × backing)`, marking only the changed rects dirty and painting them in `draw(_:)`; the frame clock; hit-tests; drags; the two slider popups and the info menu; keys; right-click menu; accessibility |
| `AudionFaceSliderWindow.swift` | FaceKit's `AudionSliderWindow`, ported (Panic's header): a borderless popup holding one `NSSlider`, closed when it resigns key |
| `AudionFaceAudioEngineHost.swift` | `AudioEngine` → `AudionFaceHostState`, and an `AudionFaceCommand` (a button, a volume, a seek) → its NullPlayer action |
| `AudionFaceUnskinnedView.swift` | The app-authored fallback when no face is selected or the selected one fails |
| `AudionFace/AudionFaceImporter.swift` | Installed faces, the `audionFaceName` selection, folder/zip install (validate the copy, then one move), remove |
| `AudionFace/AudionFacePalette.swift` | The `SkinnedSurfaceStyle` NullPlayer's windows wear beside a face |

- **Hit testing:** the window is the drawn pixels plus `window.png`'s region. The loader turns that
  region into `AudionFace.clickPlate` (dark inside, alpha 1/255, anchored top-left), and the view
  draws the plate under the face. A click anywhere else goes to the window behind (#997).
  The window leaves `ignoresMouseEvents` at its default, so macOS passes a click on an alpha-0 pixel
  through. The plate's 1/255 alpha is what makes macOS count the region as the window's, while no
  one can see it. Audion drew the desktop under the face into an opaque window shaped by the
  region (Panic, "Magic Transparency Trick"), so Smart's clear display is the player's and Edge's
  empty space is not. The 2026-11-01 rule (the user's call: the whole rectangle,
  `ignoresMouseEvents = false`) took Edge's; a face with no `window.png` (3 of 856) has only its
  drawn pixels. Measured live 2026-12-13 by clicking each point and reading the frontmost app.
  Then the topmost visible button by `AudionFaceScene.button(atX:y:face:host:)`, a hit only if
  `AudionFaceScene.isEnabled` (the rule `buttonOps` draws the disabled sprite by: stop needs a
  track, and `interaction.disabled`); then, with a track, a time digit
  (`AudionFaceScene.timeDigitRects`) opens the position slider; anything else drags. `drag.png` is
  not read: every non-button pixel drags, a superset of the authored drag region, and FaceKit
  ignores the file too (decided in Phase 4; `format.md` § *Files FaceKit ignores*).
- **Drag** goes through `WindowManager.windowWillStartDragging` / `windowWillMove` /
  `windowDidFinishDragging` (`SkinnedWindowDrag`, shared with Sonique, used by both the face and the unskinned
  view), and `windowDidMove` applies the snapped position, the Classic recipe — so snapping and
  docked groups work. AppKit's background drag is off for the window and both views.
- **Drawing:** the view is layer-backed and paints the canvas image in `draw(_:)`, so AppKit updates
  only the rects marked with `setNeedsDisplay(_:)`. Setting `layer.contents` instead made Core
  Animation copy and colour-convert the whole image every tick (95% CPU at 300% on the largest face;
  `harness.md` § *Redraw cost*). A size change redraws the whole view through AppKit's default
  `layerContentsRedrawPolicy` (`.duringViewResize` for a view that overrides `draw(_:)`); don't set it.
- **Shadow:** `SkinWindowShadow`, owned by `AudionFaceMainView` (`windowShadow`), attached when the
  view joins a window and pulling the canvas image as the outline; the window's own `hasShadow` is
  off while a face is up. AppKit's traced every non-zero alpha pixel, so a face that bakes in a soft
  drop shadow (BBX • MERCURY™ m2, Audion XP 1) got a hard rim around that shadow's outer edge (#527).
  The view invalidates only when the canvas reports `outlineChanged` (an animation frame clears the
  base under it, a mask swaps, a new face); a marquee tick or a clock digit never does, and the
  fingerprint skips a rebuild when the alpha did not move. `SkinWindowShadow` re-pulls on resize
  itself (a new face, a UI scale). The app-authored unskinned player casts `window.hasSkinShadow`, from what it draws. The
  shared mechanism is `ui-guide` § *Window Drop Shadows (Every Family)*.
- **Launch:** the controller shows no placeholder while the selected face loads, so the window
  never appears at `unskinnedSize` first. `reloadSelectedSkin` presents the
  unskinned view itself when there is no face, or the face fails to load.
- **Buttons** (decision record § *Button mapping*): play, pause, stop, rw/ff (previous/next), eject
  (Open Files…), menu (toggle the playlist), close (quit, as every NullPlayer main window's close
  does), mode (toggle the Library Browser, `WindowManager.toggleMediaLibrary`; labelled "Library"). Volume
  and info are the view's own: volume opens the vertical slider (19 × 96, FaceKit's size) at the
  engine's volume, read when it opens (no face draws volume, so it is not in the host state), with its
  top-left at the button's bottom-right, and the button stays disabled (`interaction.disabled`)
  until the slider closes; info pops a menu of **About Playing…** (`MenuActions.showAboutPlaying`,
  the app's track info) and **About This Face…** (an alert with `faceInfo` and `about.png`).
- **Position slider:** 192 × 19 under the clicked time digit, range `0…duration`, only while
  `AudionFaceHostState.isSeekable` (a live stream counts as a track but has no position). A scrub
  pauses a playing track, seeks on every move, and resumes on mouse-up (FaceKit `adjustTime`) or,
  for a change with no mouse-up (keyboard, VoiceOver), when the popup closes.
- **Commands refresh the host:** the controller re-snapshots `AudionFaceHostState` after every
  `AudionFaceCommand`, so a seek while paused shows at once.
- **Frame clock:** a 60 Hz `Timer` (common run-loop modes) advances the scene's `frame` only while
  `AudionFaceScene.isAnimated` (a multi-frame animation, or a line that scrolls) and the
  window is visible (`windowDidChangeOcclusionState`). A tick redraws only what moved (`rendering.md`
  § *Redrawing only what changed*). The tick count is never reset, as FaceKit's is not, so a new track's
  marquee can start mid-cycle.
- **Stream phase:** radio's `RadioManager.connectionState` picks connecting (connecting),
  lag (reconnecting) or streaming; the controller observes
  `RadioManager.connectionStateDidChangeNotification`. Any other non-file track reads as streaming:
  a server stream's buffering is private to `AudioEngine`.
- **Keys** are the Modern main window's, through the one shared `MainWindowKeys.perform` (`App/`),
  video routing included. Menu key equivalents reach
  the main menu as in any window. The view takes first responder when it joins the window.
- **Accessibility** (FaceKit's elements): one button per visible face button (`audion.<sprite>`,
  labelled with FaceKit's tooltip or NullPlayer's action, enabled by `isEnabled`, pressable), the
  time digits as one button (`Time Digits`, label `mm:ss — Show Position Slider`, press opens the
  slider, disabled unless `isSeekable`), and the artist and album lines as static text with their
  string as value. The elements are kept by identifier across calls, so VoiceOver's focus survives a
  redraw; a new face drops them.
- **Not done:** FaceKit's hover tooltips on the buttons and time digits.

## Shared-code seams

Every change outside the family's directories, each gated on the Audion family.

| Seam | Audion answer | Why not local |
|---|---|---|
| `PlayerUIMode.audion` / `PlayerUIControllerFamily.audion` | display name "Audion Faces"; no modern EQ, no modern skin family | the mode enum is the routing seam |
| `AppFeature.audionFaceMode`, `AppCapabilities.supports` | true in every build since Phase 7 (an edition may still refuse it); `PlayerUIMode.isAvailable` reads it, and `reloadUI` and the init-time stored-mode check refuse an unavailable mode | the one capability seam |
| `PlayerUIControllerFamily.hostsForeignSkin` | true, as `.wal`/`.wmz`: NullPlayer's windows float free — `reopensWhereLeft`, `positionSubWindow`'s tiling, no slide-up on close, no library refit, library reopen keeps its height, `prepareUIRuntime` forgets the Spectrum profile's skin, no compact or main-window vis menu items | one exhaustive switch, so a sixth family is a compile error, not a silent Classic answer |
| `PlayerUIControllerFamily.bringsOwnRuntime` | true, as `.wmz`: no default Classic skin load at init, `prepareUIRuntime` returns early, Compact Mode/Window unavailable (4 `WindowManager` guards, `AppDelegate`), `playlistChromeScale` is the app scale, `tightenClassicCenterStackIfNeeded` skipped, restored centre-stack frames kept | as above |
| `WindowManager.makeMainWindowController` / `runningControllerFamily` | `AudionFaceMainWindowController` | factory |
| `auxiliaryControllerStyle` | `.wmp` — the shared NullPlayer controllers, chrome from `hostedSurfaceStyle` | |
| `hostedSurfaceStyle` → `audionSurfaceStyle` | the controller's face palette, neutral before a face loads | the one style seam |
| `hostedSkinIdentity` | the loaded face folder, so the Spectrum vis_classic profile follows the face | |
| `SkinnedSurfaceChrome.hidesPaletteTitleBar` | true: titleless gloss frame, as `.wmz` | |
| frame-lending switches (`hostedSurfaceFrameArtwork`, `…BorderInsets`, `…Settled…`, `demand…`, `prewarm…`, `…LiveResize`) | lends nothing | a face has no frame to lend |
| `hostedInteriorScope` | `"audion"` | |
| `managedWindowRecords` | main window is a snap target, not a centre-stack member | a face has no column |
| `applyDoubleSize` | `SkinSizedMainWindow` (with `.wal`/`.wmz`): `applyUIScale`, size `base × scale` | |
| `snapToDefaultPositions` | `snapHostedFamilyToDefaultPositions(playerWindow:skinWindows: [])`, the body shared with `.wmz`; it holds `isSnappingWindow` and posts the layout change itself | |
| fallback main size | `AudionFaceMainWindowController.unskinnedSize` | |
| `VisualizationPreferences` reset | the `.wal`/`.wmz` arm | |
| `ContextMenuBuilder+SkinFamilies` | `buildAudionFacesMenu`, `groupedAlphabetically` (A–Z past 40), `RemovableSkin.audion`, actions | |
| `AppStateManager` | `audionFaceName`, saved only in Audion mode; frame restore keeps the top-left | |
| `AppDelegate` | `-audionFacePath`; the acceptance loop's arm | |
| `App/MainWindowKeys.swift` | the face's `keyDown` calls `MainWindowKeys.perform` | **not gated**: the Original (`ModernMainWindowView`) key switch moved there verbatim and both call it, so the face cannot drift from it again |

## NullPlayer's windows beside a face

`AudionFacePalette.roles(for:)` samples the face **as drawn** — stopped, through
`AudionFaceRenderer`, so the mask has cut it to its window: ground = the dominant colour under the
album (else artist) display rect; text = the album colour; current text = the artist colour;
selection = the face body's dominant colour. A display counts only when its rect is wider and taller
than one pixel (`AudionFacePalette.displayed`): 85 faces author a 1×1 box at 0,0 meaning "no display",
whose colour is a default and whose pixel is a corner. Selection must stand 1.3:1 off the ground,
else it is the ground blended 35% toward a text colour that is legible there (the authored one can
be the ground itself), else black or white. A face the renderer cannot draw gets the neutral roles
whole. `surfaceStyle(for:)` is `SkinnedSurfaceStyle(roles:)`, which runs every foreground through
`legible`. A face change posts `.hostedSurfaceStyleDidChange`, so open windows recolour. The windows
wear the titleless gloss rim. Corpus contrasts and the goldens: `harness.md` § *Palette legibility*.

- **Playlist selected rows** keep the classic idiom — white text, no selection fill — but under any
  hosted style (`.wal`, `.wmz`, Audion) the white goes through `style.legibleText(_:on: background)`
  (resolved once per draw in `PlaylistView.draw`); on a light face it was white on white. Classic and Original
  have no hosted style and still get plain white.
- **Playlist width is free:** no 25px PLEDIT step and no 275px minimum, so it can match any face's
  width (AppleClassic is 368 pt). `PlaylistWindowController.isWidthStepped` and
  `hasFreeMinimumWidth` gate it, shared with `.wmz`; its floor, `freeMinimumWidth`, must stay at or below the narrowest face.
- **Equalizer width is the face's:** `EQWindowController` opens it at the player's width. A family
  switch into Audion opens it while the face is still loading, at the unskinned player's 320, so
  `AudionFaceMainWindowController.present` refits a visible Equalizer still at that placeholder
  width to the face's (`fitEqualizerWidth`, M94). Any other width is the user's (it is resizable)
  or a restored session's — a Remember State launch can restore it before the face loads.
- **Route to a track:** the face's menu button toggles the playlist, its mode button the Library
  Browser, and eject is Open Files….
- **Checked live** (A7, debug build, user confirmed): playlist, EQ, Library Browser and Spectrum
  Analyzer beside AppleClassic, Cracked, Chromium, Smart and >maxk_typo<.

## Docking

The face window is a snap target. NullPlayer's windows tile beside it through the shared tiler on
first open and stay where the user leaves them; `AUDION_PLACE_TRACE` (`harness.md`) logs each
placement. A launch straight into Audion (`-uiMode audion`) skips frame restoration, so windows open
where the previous family left them, overlapping the face until moved. Once (Phase 7, release build,
just after that launch) a face switch moved the window's left edge from 740 to 1038; four switches
afterwards held the top-left, so it is not filed.
