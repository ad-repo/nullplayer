---
name: ui-guide
description: Coordinate systems, scaling architecture, hit testing, skin sprite rendering, window layout, and Compact Mode for NullPlayer's UI. Use when working on window scaling, skin rendering, coordinate transforms, visual layout, compact/status-item windows, or playlist/marquee text rendering.
---

# UI & Skin Rendering Guide

Reference for working on NullPlayer's skin-style UI and skin system.

## Coordinate Systems

**Winamp**: Y=0 at top, Y increases downward  
**macOS**: Y=0 at bottom, Y increases upward

Apply this transform before drawing:

```swift
context.translateBy(x: 0, y: bounds.height)
context.scaleBy(x: 1, y: -1)
```

**Text requires counter-flip** (NSString draws upside-down after the transform):

```swift
context.saveGState()
let centerY = textY + fontSize / 2
context.translateBy(x: 0, y: centerY)
context.scaleBy(x: 1, y: -1)
context.translateBy(x: 0, y: -centerY)
text.draw(at: NSPoint(x: textX, y: textY), withAttributes: attrs)
context.restoreGState()
```

## Scaling Architecture

NullPlayer uses two different resize modes for windows:

### Scaling Mode (Main Window, EQ)

Windows scale via context transform. Draw at original size, everything gets bigger/smaller proportionally:

```swift
var scaleFactor: CGFloat {
    bounds.width / originalWindowSize.width
}

override func draw(_ dirtyRect: NSRect) {
    let scale = scaleFactor
    context.translateBy(x: 0, y: bounds.height)
    context.scaleBy(x: 1, y: -1)
    
    // Use low interpolation for clean sprite scaling on large monitors
    // .none causes artifacts, .high causes blur
    // NOTE: For non-Retina specific fixes, see non-retina-fixes skill
    context.interpolationQuality = .low
    
    if scale != 1.0 {
        let scaledWidth = originalWindowSize.width * scale
        let scaledHeight = originalWindowSize.height * scale
        let offsetX = (bounds.width - scaledWidth) / 2
        let offsetY = (bounds.height - scaledHeight) / 2
        context.translateBy(x: offsetX, y: offsetY)
        context.scaleBy(x: scale, y: scale)
    }
    
    let drawBounds = NSRect(origin: .zero, size: originalWindowSize)
    // Draw using drawBounds, NOT bounds
}
```

### Stretch Expansion Mode (Playlist, Spectrum, Waveform)

Center-stack secondary windows now support horizontal and vertical stretching:
- Playlist, Spectrum, and Waveform use skin minimum sizes and `maxSize = .greatestFiniteMagnitude`
- Default open width still aligns to main window width
- Reopen without a saved frame resets to default docked frame below main
- Restored classic frames preserve width for windows that support stretch (playlist + waveform)

For classic playlist rendering, UI scale is derived from the main-window UI Size level, not the stretched playlist width. This keeps bitmap text and chrome stable while allowing wider windows:

```swift
private var scaleFactor: CGFloat {
    if let mainWidth = WindowManager.shared.mainWindowController?.window?.frame.width,
       mainWidth > 0 {
        return mainWidth / Skin.baseMainSize.width
    }
    return Skin.scaleFactor * WindowManager.shared.classicScaleMultiplier
}
```

Anti-pattern (regression source):
- Letting classic playlist width stretch freely while deriving scale from a different source can create fractional skin-space widths.
- With `PLEDIT` tiled title bars, fractional widths produce visible section seams/line artifacts in the top decorative bar.

Safe pattern:
- Derive classic playlist render scale from current main-window width.
- Snap classic playlist width in skin space to `width = (N * 25) + 50` before applying frame updates.

`effectiveWindowSize` expands in both dimensions in skin space:

```swift
private var effectiveWindowSize: NSSize {
    let scale = scaleFactor
    let effectiveWidth = bounds.width / scale
    let effectiveHeight = bounds.height / scale
    return NSSize(width: effectiveWidth, height: max(originalWindowSize.height, effectiveHeight))
}
```

## Hit Testing (Scaling Mode)

Convert view coordinates to skin coordinates:

```swift
private func convertToWinampCoordinates(_ point: NSPoint) -> NSPoint {
    let scale = scaleFactor
    let scaledWidth = originalWindowSize.width * scale
    let scaledHeight = originalWindowSize.height * scale
    let offsetX = (bounds.width - scaledWidth) / 2
    let offsetY = (bounds.height - scaledHeight) / 2
    
    let unscaledX = (point.x - offsetX) / scale
    let unscaledY = (point.y - offsetY) / scale
    let winampY = originalWindowSize.height - unscaledY
    
    return NSPoint(x: unscaledX, y: winampY)
}
```

## Classic Tooltips

`Windows/ClassicTooltips/ClassicTooltips.swift` names the buttons and sliders of the Classic main window, equalizer and playlist
with standard macOS tooltips, always on. A new control needs its text there; a key appears only if that window's own
`keyDown` answers it. Each view calls `place(_:on:viewRect:)` with the areas that take its clicks and its own
conversion from the skin: the main window and equalizer on layout, the playlist as it draws, since its scale is the
main window's. Playlist rows have none, since a tooltip would cover the next songs. The same views inside another
family's frame (`.wal`, `.wmz`) get none. The rolled-up strips' are in `ClassicTooltips+Windowshade.swift`, placed as
a strip draws. Covered by `ClassicTooltipsTests`.

## Skin File Structure

`.wsz` files are ZIP archives containing:

| File | Purpose |
|------|---------|
| MAIN.BMP | Main window background |
| CBUTTONS.BMP | Transport buttons |
| TITLEBAR.BMP | Title bar sprites |
| SHUFREP.BMP | Shuffle/repeat/EQ/playlist toggles |
| POSBAR.BMP | Position slider |
| VOLUME.BMP | Volume slider |
| NUMBERS.BMP | Time display digits |
| TEXT.BMP | Marquee font |
| EQMAIN.BMP | Equalizer (275x315) |
| PLEDIT.BMP | Playlist sprites |
| PLEDIT.TXT | Playlist colors |

A skin can leave files out. `Skin.balanceSheet` draws the balance slider from `VOLUME.BMP` where there is no
`BALANCE.BMP`, and `Skin.equalizerSheet` draws the equalizer from NullPlayer-Silver's `EQMAIN.BMP` where there is
none, with the name and buttons Silver's blank title bar lacks. Draw from those two; `skin.eqmain` stays nil, as
other windows take their title colours from it.

### BMP Parsing

Classic skin BMPs may be 1-bit, 4-bit, 8-bit, 16-bit (uncompressed 5-5-5, its top bit unused), 24-bit,
or 32-bit. Row stride must be computed in bits and then aligned to 4 bytes:

```swift
let rowSize = ((width * bitsPerPixel + 31) / 32) * 4
```

Do not approximate packed formats as `max(1, bitsPerPixel / 8)` bytes per pixel. That treats 4-bit
skins as one byte per pixel and misaligns every row after the first, which scrambles 16-color skin
sprites such as `CBUTTONS.BMP`, `NUMBERS.BMP`, and `PLEDIT.BMP`.

## Sprite Drawing

Sprites are defined in `SkinElements.swift` and drawn via `SkinRenderer`:

```swift
private func drawSprite(from image: NSImage, sourceRect: NSRect, to destRect: NSRect, in context: CGContext) {
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    let flippedY = image.size.height - sourceRect.origin.y - sourceRect.height
    let sourceInCG = CGRect(x: sourceRect.origin.x, y: flippedY, width: sourceRect.width, height: sourceRect.height)
    if let cropped = cgImage.cropping(to: sourceInCG) {
        context.draw(cropped, in: destRect)
    }
}
```

### Classic Time Display

Classic main-window skins bake the colon into `MAIN.BMP`, while `NUMBERS.BMP` supplies 9×13
digit sprites. Normal `MM:SS` times use the two standard minute cells at x=48 and x=60.

For times of 100 minutes or more, keep the full `MMM:SS` value and seconds:

- Draw the leading minute digit at x=36, reusing the normal minus-sign slot.
- Keep the remaining minute digits at x=48 and x=60 so all three use native-size skin art.
- In remaining mode, draw the minus at x=24 and shift the playback-status icon from x=26 to x=14.
- Only pathological 4+ digit minute values compress within the expanded three-cell field.
- Clamp every sprite digit index to `0...9` before calculating its source rectangle.

Do not convert long classic times to `H:MM`; users need the seconds, and the unused left-side
space makes a native-size third minute digit possible.

## Tile-Aligned Widths

Windows using PLEDIT tiles (25px) must have tile-aligned widths to avoid artifacts:

```
Width = (N * 25) + 50  (50 = left corner + right corner)
```

Valid widths: 275, 300, 425, 450, 475, 500, 550px

**Seams**: aligned widths don't prevent them: at a fractional scale tiles meet inside a device pixel. Draw frame pieces with `drawFrameSprite`; see the non-retina-fixes skill, § 3.

## Classic Playlist-Style Window Chrome

`drawPlaylistWindow` / `drawSpectrumAnalyzerWindow` / `drawProjectMNormal` / `drawPlexBrowserWindow` all share three helpers in `SkinRenderer` and render as one continuous U-shape outline:

- **`drawPlaylistStyleSideBorders`** — vertical `leftSideTile` (mirrored on the right). The side borders extend to `bounds.height`, INCLUDING the bottom-corner regions, so the outer gold trim runs continuously down each side.
- **`drawPlaylistStyleBottomBorder`** — rotated `leftSideTile` strip inset between the side borders (`x = 12` to `bounds.width − 12`), plus a 2px-tall gold-trim row tiled across the FULL window width at the very bottom. The gold trim is cropped from the rotated tile's bottom 2 rows, which come from the source's gold-bevel column, so every pixel matches the side borders' outer trim color.
- **Top-right corner fix** — the right corner of the title bar is rendered by MIRRORING the `leftCorner` sprite (not by drawing the original `rightCorner`). The original `rightCorner` artwork was designed to abut the legacy 20-wide scrollbar tile, so its inner bevel sits too far inward and leaves the interior content area visibly wider under the title bar than below. The close (and shade, where applicable) button icons baked into the original `rightCorner` are re-drawn on top from sprite coords `(167, 3, 9, 9)` and `(158, 3, 9, 9)` (with `+21` y offset for the inactive state).

**Bottom-border thickness lives in layout structs**: `Playlist.bottomHeight`, `SpectrumWindow.Layout.bottomBorder`, `WaveformWindow.Layout.bottomBorder`, `ProjectM.Layout.bottomBorder`, `PlexBrowser.Layout.statusBarHeight`, and `LibraryWindow.Layout.statusBarHeight` are all `7 * Skin.scaleFactor`. Interior content rendering uses these constants, so keep them in sync if you change the strip height.

**Pixel snapping**: every piece of a frame, in these helpers and in the title bars, is drawn with `drawFrameSprite` or `drawFrameRow` (`Skin/SkinRenderer+Frame.swift`), which put its edges on whole device pixels so no seam shows between pieces. See the non-retina-fixes skill, § 3.

### Winamp Classic playlist style

Under Classic (`runningControllerFamily == .classic`, not embedded) with `ClassicPlaylistStyle.current == .winamp` and a skin that has PLEDIT.BMP (the built-in default has none, so it keeps the NullPlayer look), `PlaylistView.Layout` returns `PlaylistChrome.winamp` and `draw` calls `SkinRenderer.drawWinampPlaylistWindow` (`Skin/SkinRenderer+WinampPlaylist.swift`) instead of the U-shape above. That renderer draws the skin's ORIGINAL title-bar `rightCorner` (it abuts the 20px `rightSideTile` scrollbar border it was drawn for), the bottom bar as `bottomLeftCorner` + `bottomTile` repeats + the 150-wide `bottomRightCorner`, the scrollbar thumb, and the running / track times in TEXT.BMP.

- **Geometry** is `SkinElements.Playlist.Editor` (`Skin/SkinElements+PlaylistEditor.swift`): bar height, borders, every bar control's rect (measured from base-2.91's PLEDIT.BMP art; the right-hand ones relative to `width − 150`), the scrollbar groove, the time origins, and the close glyph with its 12px hit width (short of the shade glyph beside it). `WinampPlaylistBarTests` pins them.
- **The style's differences are data, read at three seams:** `PlaylistChrome` (`closeWidth`, `hasScrollbar`, `repaintsBottomBar` — the bar's times tick with the list), `PlaylistView.RowStyle` (row font, selection fill, text colours, whether the playing title scrolls; built once per draw by `rowStyle`), and the chrome branch in `draw`.
- **Resize bands:** the mini transport, scroll arrows and the buttons' lower edges sit inside `ResizableWindow`'s 14pt bottom and right resize bands (at 90% the transport is ~13pt up). `PlaylistWindowController` sets `ResizableWindow.excludesResize` to `PlaylistView.isOverWinampControl`, so those presses reach the view while the bar's empty spots still resize; every other window leaves the hook nil.
- **Scroll offset:** the two styles' list heights differ (38px bar against 7px border), so `layout()` and `skinDidChange()` call `fitScrollOffsetToStyle()`, which clamps the offset to `maxScrollOffset` — Classic's own playlist only.
- **Behaviour** is `PlaylistView+WinampStyle.swift`: `pressWinampBar` (mouseDown) and `performWinampHotkey` (keyDown) each return false outside the style; `WinampPlaylistBar` holds the press menus (ADD and LIST OPTS are `PlaylistMenuBuilder.addMenu` / `playlistMenu`, the context menu's Add ▸ / Playlist ▸) and the hotkey table. The mini transport and the Classic main window's buttons share `WindowManager.perform(_: TransportAction)`.
- **The choice** is `ClassicPlaylistStyle.current` (read once, saved and redrawn on set); the context menu's **Playlist Style ▸** comes from `PlaylistMenuBuilder.State.playlistStyle`, sent to `PlaylistMenuTarget.choosePlaylistStyle`.

## Menu Bar Integration (AppKit)

When adding or refactoring top menu bar content:

- Build dedicated menu-bar trees (`buildMenuBar*`) instead of reusing context-menu `NSMenuItem` instances.
- Avoid `NSMenuItem.copy()` for action-bearing items; copied items can lose expected target/action behavior in this app.
- Keep side effects (network discovery, long-running work) out of menu construction.
- Prefer lifecycle startup for services and `menuNeedsUpdate(_:)` for state refresh when a menu opens.
- Keep entries in the menu that owns their action, not merely the object they configure. In
  `.winampModern`, **Text Size** is adjacent to **UI Size** in Windows, and named skin-owned windows
  form a flat section after NullPlayer-owned windows; neither belongs in Skins. Filter the skin block
  through the reconciled surface catalog so playlist, EQ, library, video, and visualization never
  acquire duplicate rows. NullPlayer's **Compact Mode** and **Compact Window** are omitted because a
  `.wal` skin owns its compact/shade layouts.
- For Sonos room selection UX, use `SonosRoomCheckboxView` when persistent-open submenu behavior is required.
- For library-browser column visibility menus, use `ColumnVisibilityCheckboxView` for persistent-open checkbox rows. Keep column preferences mode-scoped: Modern uses `BrowserVisible*Columns`; Classic uses `ClassicBrowserVisible*Columns`.

## Adding a Window

Create its folder under `Windows/`, add its controller and view, and register it in
`WindowManager.swift`. When classic and modern implementations share behavior, add an `App/`
provider protocol (see the center-stack list below). A NullPlayer-owned window that should inherit
`.wal` chrome goes through the hosted-window registry; see
`winamp-modern-skin-guide/reference/components.md`.

## Dockable Center-Stack Windows

Main, EQ, Playlist, Spectrum, Waveform, Audio Analysis, PeppyMeter, Flow, Sonos Rooms, Stream Ripper, and Lyrics all participate in the center stack managed by `WindowManager`.

- Width is normalized to the main stack
- Height is window-specific: Flow is single-height; PeppyMeter uses a 1.75x landscape height; Sonos Rooms and Lyrics use a double-height baseline and preserve a taller restored frame; Stream Ripper is triple-height the same way (`CenterStackWindowKind.heightMultiplier` holds them all)
- Saved frames are restored through `WindowManager` rather than ad hoc per-window logic
- Opening a center-stack window must calculate gaps from windows actually docked below main, not
  every visible stack-capable window. Use `dockedCenterStackWindowsBelowMain(mainFrame:)` (vertical
  adjacency within `dockThreshold` plus horizontal overlap) so detached windows moved aside do not
  make new windows drift downward below the floating stack.
- Modern and classic implementations should expose a provider protocol in `App/` so `WindowManager` can manage both without mode-specific branching outside window creation
- Modern dockable windows must not create a second visual border by adding their own outer content gutter or rounded inner panel around the main content. Use the shared auxiliary chrome inset (`ModernSkinElements.*BorderWidth`) as the only window border. If content needs internal breathing room, apply it inside the renderer/content layout, not by shrinking the whole chrome content rect. Flow and PeppyMeter are explicit regression examples: extra content padding made their modern windows look like they had heavy borders, while Metal used the correct thin-edge treatment.
- A dockable window that **draws its own content rect** (rather than hosting a child view that fills the content area) must pass that rect through `NSRect.expandingThroughJoinedEdges(in:borderWidth:adjacentEdges:)` before drawing — in **every** render style (classic, modern, metal). On any edge docked to a neighbor the shared border is suppressed (modern seamless docking, Metal's thin border, classic flush docking); without the content bleed a ~1px background strip shows through as a hairline seam on 1x displays. This was issue #364 (PeppyMeter/Flow): the helper originally short-circuited for non-metal render styles, so only Metal was immune. The helper self-guards on `borderWidth > 0 && !adjacentEdges.isEmpty` and only expands across small edge-adjacent chrome/border gaps, so it is a no-op on non-docked edges and will not jump body content across a visible title bar. Windows that host a child view filling the content area do not need this.
- Animated dockable windows whose content reaches a joined edge need a separate repaint guard. Do not blindly copy PeppyMeter's `setNeedsDisplay(contentAreaRect())` content-only redraw if the content is flush with a chrome or docked edge. Invalidate a smaller animation rect that excludes the edge strip, clip drawing to that rect, and still pass the stable full content rect into the renderer. Full paints should draw animated content before chrome/borders so the chrome owns the final edge pixels. Flow's bottom-edge flicker when locked above Waveform was the regression that proved this rule.

For new center-stack windows, follow the waveform/spectrum pattern:

1. Shared non-UI logic in a neutral folder (for example `Waveform/`)
2. Classic chrome in `Windows/...`
3. Modern chrome in `Windows/Modern...`
4. Registration and docking behavior in `WindowManager`

Registration is two cases and one row. Add the case to `CenterStackWindowKind`
(`App/CenterStackWindows.swift`, which sizing and docking switch on) and to `CenterStackFeature`
beside it, where it should open and be raised among the feature windows, with its `kind`,
`hostedID` and `savedVisibility` / `savedFrame` key paths; then its row in
`WindowManager.centerStackFeatureWindow(_:)` (controller, `show`). The window on screen and its
visibility follow from the row and `hostedID` (`centerStackWindow(_:)`,
`isCenterStackWindowVisible(_:)`), so `isXVisible` is a one-liner over them. Every list that tracks
feature windows walks `CenterStackFeature.allCases`, `stackOrder` or `spectrumFamily` and reads
that row: docking records, Compact Mode and UI-switch snapshots, detached frames, saved state, launch
restore, the classic stack repair, the UI Size reflow, Snap To Default, skin-change fan-out and
teardown. The exhaustive switches make a missing row a compile error; `CenterStackWindowTests` fails
if the `AppState` fields are missing from `CodingKeys` or the decoder, or written under a key other
than the flat `isXVisible` / `xWindowFrame` every earlier build wrote. What stays per window is what
differs per window: the stored controller, `showX` / `toggleX`, the teardown's `close()` + `nil`,
`nativeWindowDefaultSize`, `hostedBorderWindows` and the `.wal` re-homing switches
(`classicHostedFallbackWindow`, `showClassicHostedWindowForWinampModern`).

Sonos Rooms, Stream Ripper and Lyrics share one base (`AuxiliarySurfaceWindowController` /
`AuxiliarySurfaceView`, `Windows/Shared/AuxiliarySurfaceWindow.swift`): the window, the chrome
from `AuxiliaryWindowChrome`, drag, close and the `.wal` hosted-surface adapter. The Sonos Rooms
scrollable list must leave Refresh and casting controls in a fixed footer. Explicitly lay out controls on first show and resize, including when the room list
is empty, and match native AppKit control appearance to the skin's background. The implementation,
volume semantics, lifecycle, and rendering fixtures are owned by the
[Sonos casting skill](../sonos-casting/SKILL.md#sonos-rooms-window).

### Window Dragging (MUST)

A center-stack window's `mouseDown` must end with a content-area fallthrough that starts a window
drag for any click that did not hit an interactive region — the close button, sliders, playlist rows,
a seek/scrub area, or a body that is itself a click target. Windows whose body is a control are the
exceptions and do **not** whole-face drag: Waveform's body is a scrub area, and ProjectM drags only
from its top-quarter zone because the lower body opens the preset-ratings overlay. For every other
"plain display" window (Spectrum, Flow, Audio Analysis, PeppyMeter) the whole face drags.

Use `SpectrumView.mouseDown` as the canonical implementation. Order the checks:

1. Close button → set pressed state, `return`.
2. Any `clickCount == 2` action (e.g. Flow's direction toggle, Spectrum's quality cycle) → `return`.
   This must come before the fallthrough or it becomes dead code.
3. Title bar → start a title-bar drag, `return`.
4. Fallthrough → start a window drag for the remaining face.

Dragging is not just `mouseDown`. A draggable window also needs, mirroring `SpectrumView`:

- `override func acceptsFirstMouse(...) -> Bool { true }`
- `isDraggingWindow` / `windowDragStartPoint` state set in `mouseDown`
- `mouseDragged` that moves the window origin through `WindowManager.shared.windowWillMove(_:to:)`
- `mouseUp` that calls `WindowManager.shared.windowDidFinishDragging(_:)` and clears `isDraggingWindow`

Pass `WindowManager.shared.windowWillStartDragging(window, fromTitleBar:)` to begin the drag. The
`fromTitleBar` argument is currently inert (the drag logic ignores it); pass whatever documents the
click origin — title-bar branches pass `true`, and the fallthrough conventionally passes the window's
Hide-Title-Bars state (`hideTitleBars` classic / `effectiveHideTitleBars(for:)` modern). Do not agonize
over the value; it does not change behavior today.

## Library Window Position Memory

The Library/browser window is **not** a center-stack window — it does not snap back into the
column below the main window. Instead it remembers where the user last put it (issue #326):

- `WindowManager.lastPlexBrowserFrame` caches the frame on every hide/close.
  `togglePlexBrowser()` caches before `orderOut`; both controllers' `windowWillClose` call
  `rememberPlexBrowserFrameBeforeClose()` for the red-button path.
- `showPlexBrowser(at:)` applies a priority chain: explicit restored frame (launch / mode
  rebuild) → remembered session frame → default right-of-stack layout (first-ever open only).
- **Always capture the frame** via `LibraryBrowserWindowProviding.frameForPositionMemory`,
  which returns `window.frame`.
- **Do not leak across UI mode switches**: `teardownModeDependentWindows()` clears
  `lastPlexBrowserFrame` after nil'ing the controller so a classic frame can't apply to the
  modern window (or vice-versa). An open library that must survive the switch is repositioned
  explicitly from `recreateModeDependentLayout`'s snapshot frame.
- **Persistence** (`AppStateManager`): saves `wm.plexBrowserFrameForPersistence` — the live
  controller frame even when `orderOut`-hidden (fixes Compact Mode) or the last remembered frame
  (closed at quit). On restore, `seedPlexBrowserFrame(_:)` primes the cache when the library was
  not reopened, so the first open uses the saved position.

## Custom Sprites

For on/off states, stack vertically in NSImage:
- y=0-11: ON state (active)
- y=12-23: OFF state (inactive)

Due to coordinate flipping:
- `sourceRect y=12` selects bottom half (active)
- `sourceRect y=0` selects top half (inactive)

```swift
let sourceRect = isActive ?
    NSRect(x: 0, y: 12, width: 27, height: 12) :
    NSRect(x: 0, y: 0, width: 27, height: 12)
```

## Classic EQ Skin Art

The classic EQ should use `EQMAIN.BMP` for themed slider and graph art, not hardcoded color bars.

Slider tracks use the 28-state spline sprites in `EQMAIN.BMP`:

| States | Source region |
|--------|---------------|
| 0-13 | `x = 13 + state * 15`, `y = 164`, `15x63` |
| 14-27 | `x = 13 + (state - 14) * 15`, `y = 229`, `15x63` |

Map EQ values with `state = round(normalizedValue * 27)`, where `normalizedValue = (value + 12) / 24`.
State 0 is lowest/cut (green in the default skin), and state 27 is highest/boost (red in the default
skin). Draw the track sprite first, then draw the 11x11 thumb (`x=0, y=164`) on top.
Before drawing a skin-art track, validate that the full source rect is present in `EQMAIN.BMP`.
Some placeholder or partial skins omit the extended 315px EQ art region; those must fall back to the
programmatic slider track/knob instead of stretching a partial crop or silently drawing nothing.

The graph well is already part of the `EQMAIN.BMP` background (`0,0,275,116`). Do not paint a
separate black background, grid, or border over it. The classic graph curve samples its color ramp
from the 1x19 vertical gradient at `EQMAIN.BMP` coordinate `(115,294)`, with top = +12 dB and
bottom = -12 dB. This keeps non-default skins (for example purple or monochrome EQ themes) visually
consistent with their source artwork. If that gradient is absent, keep the built-in fallback color
ramp.

## Playlist Text Rendering

The playlist window renders all text using the same bitmap font (`TEXT.BMP`) as the main window, ensuring visual consistency across the application.

### Implementation

Located in `Windows/Playlist/PlaylistView.swift`:

```swift
// All playlist text uses bitmap font from TEXT.BMP
// CGImage is cached outside draw cycle to prevent cross-window interference
private var cachedTextBitmapCGImage: CGImage?

private func cacheTextBitmapCGImage() {
    guard let skin = WindowManager.shared.currentSkin,
          let textImage = skin.text else { return }
    cachedTextBitmapCGImage = textImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
}

// Characters are drawn using CGContext with proper coordinate flipping
private func drawBitmapText(_ text: String, at position: NSPoint, in context: CGContext, skin: Skin?, isSelected: Bool = false) {
    // Crop each character from cached CGImage
    // Apply Y-flip for CGContext coordinate system
    // For selected tracks, convert green pixels to white
}
```

### Marquee Scrolling

The currently playing track marquees when its title is too long:

```swift
// Timer-based marquee offset (8Hz update rate)
private var marqueeOffset: CGFloat = 0
private var currentTrackTextWidth: CGFloat = 0

// In drawTrackText(), current track uses marqueeOffset for scrolling
let xOffset = needsMarquee ? -marqueeOffset : 0
```

### Track Row Font

Track rows always draw in the system font (`drawTrackText`; the row marquee layer is set to
`useSystemFont`), at every title, so `updateCurrentTrackTextWidth` measures in the system font too.
The main window marquee picks a font per title instead; see *Title Font Tiers*.

### Selected Track Appearance

Selected tracks display white text instead of green. This uses pixel manipulation:

```swift
private func convertToWhite(_ charImage: CGImage, charWidth: Int, charHeight: Int) -> CGImage? {
    // Convert green (0, G, 0) pixels to white (G, G, G)
    // Magenta (255, 0, 255) pixels are treated as transparent
}
```

### Unfocused selection

While its window is not key, a list's selection dims (M54), the way a macOS list greys an unfocused
one, in the skin's own colours: `UnfocusedSelection` (`App/Skinning/`) draws the fill at half alpha
(so it composites halfway to whatever is behind it — list colour, art or Cava) and moves selected
text halfway to the plain row's colour. Whether a list dims is `UnfocusedSelection.dims(in:)`,
the one family seam: every family but `.wal`, which instead takes the skin's
`wasabi.list.text.selected{,.background}.inactive` pair through `UnfocusedSelection.hostedStyle(in:)` and
keeps its selection when the skin declares neither (`winamp-modern-skin-guide`,
`reference/rendering/colour.md`). Only a `.wal` *fallback library* shows that pair: a `.wal`
fallback Playlist draws the NullPlayer row style, which has no selection bar and white selected
text, and it keeps that in both states — swapping in the inactive bar would give the selection a bar
only once the window loses focus, louder than the focused one (decided on #835). The draw sites are `PlaylistView.RowStyle.unfocused()`,
`LibraryBrowserListPainter.Style.unfocused()` (both library browsers), `ModernPlaylistView`'s row
loop and `WMPPlaylistSurfaceView` (a `.wmz` `<PLAYLIST>` pane, which observes its own window's key
changes). Each window controller redraws its view on `windowDidBecomeKey` *and*
`windowDidResignKey`; a window that only redraws on the first keeps the focused look after it
loses focus. A list in a layer-backed subview needs its own redraw too: the Original library's
embedded Queue is redrawn through `ModernLibraryBrowserView.windowKeyStateDidChange()`. `ClassicLibraryBrowserView` caches its hosted style per key state.

### Auto-Selection

When the playlist opens while music is playing, the current track is auto-selected:

```swift
override func viewDidMoveToWindow() {
    // Auto-select the currently playing track when playlist opens
    if selectedIndices.isEmpty && engine.currentIndex >= 0 {
        selectedIndices = [engine.currentIndex]
    }
}
```

### Cross-Window Interference Prevention

A key issue was `NSImage.cgImage()` affecting shared graphics state during render cycles, causing the main window marquee to switch fonts when the playlist scrolled.

**Solution**: Cache `CGImage` representation of `TEXT.BMP` outside of draw cycles, called only when skin changes or view initializes.

## Main Window Marquee

The main window uses a scrolling marquee to display the current track title.

### Title Font Tiers

`MarqueeLayer` draws a title in the first of three fonts that can spell it (#798). The choice is
`SkinElements.TextFont.titleFont(for:)` in `Skin/SkinTitleFont.swift`, made once per render; the
whole title always draws in one font.

1. **The skin's `TEXT.BMP`.** It has A–Z, 0–9, `Å Ö Ä` (row 2, columns 0–2) and
   `" @ : ( ) - ' ! _ + \ / [ ] ^ & % . = $ # ? *`. `bitmapText(_:)` folds the title onto that set
   first: accents are stripped (`é`→`E`), compatibility forms expand (`Ⅱ`→`II`, `…`→`...`,
   full-width→ASCII), curly quotes and dashes go straight, and `Ø Æ Œ Ł Đ Þ` get letter stand-ins.
   Every Latin-script title lands here. `,` has no cell and draws as a space.
2. **Tiny5** (`Resources/Fonts/Tiny5-Regular.ttf`, read from the bundle, never registered) for what
   does not fold: Greek, Cyrillic, `♥`, and ASCII with no cell (`;`, `~`). Drawn in capitals at
   8 pt — one font pixel per point, 5 px capitals — unsmoothed at 1x and stretched with nearest
   sampling like the glyph sprites, in the colour `glyphColor(in:)` samples from the `A` cell.
   A skin whose lettering is a gradient or outline gets one flat colour here.
3. **The system font** for scripts Tiny5 has no glyphs for (CJK, kana, Hangul; Tiny5 also lacks
   Roman numerals, so tier 2 expands them with NFKC first). A layer with `useSystemFont` set (the Playlist's) or a skin with no
   `TEXT.BMP` always draws here.

### Scaling

`MainWindowView.updateMarqueeLayerFrame()` sizes the `MarqueeLayer` at base skin size and scales it
up by the window scale with a transform. Its `contentsScale` must therefore be backing scale ×
window scale; `MarqueeLayer.applyDisplayScale(_:backingScale:)` sets the transform and the contents
scale together, on every frame update and backing change, and the content layer uses `.nearest`
filtering for the scroll animation's fractional positions. At backing scale alone the text is stretched on the GPU and
the bitmap glyphs blur into halos — invisible-ish on Retina, obvious at 1x (#611). Guarded by
`ClassicMarqueeScaleTests`. The Classic playlist's marquee (`PlaylistView`) uses the same transform
with backing scale only.

### Pause and resume

`MarqueeLayer.pauseAnimation` freezes the content layer (`speed = 0`, clock saved in `timeOffset`);
`resumeAnimation` acts **only on a paused layer**. Resuming a running one rewound its clock behind
the scroll animation's start and froze the title until the next track added a fresh animation — the
Classic playlist and main-window marquee stood still after a skin switch or Play, because a window
shown for the first time reports visible with no pause before it.

The Classic playlist re-measures the playing row in `PlaylistView.layout()`:
`WindowManager.redrawPlaylistViews` marks every playlist for layout when row text changes without the
queue changing (an EQ marker, Show Artist / Show Album), the same hook `ModernPlaylistView.layout()`
uses to re-set its marquee text.

## TEXT.BMP Off the Marquee

TEXT.BMP is authored for the marquee's display, so its cells carry their own background. On a ground of
another colour that shows as a box behind the text. Text drawn there passes the ground as `on:` to
`ClassicLibraryTab.drawSkinText` or `SkinRenderer.drawSkinText`, whose default is `.marquee`, the sheet as authored:

- `.list`, the playlist's `normalBackground`: the classic library, its tabs (the Equalizer Studio's buttons too)
  and Compact Mode's footer.
- `.titlePlate`: the dark plate behind the title of the windows a skin has no artwork for. Only
  `SkinRenderer.drawTextBmpTitleText` uses it, and draws from `textSheet(white:on:)` itself.
- `.display(color)`: a display of our own, such as the Studio's profile name or Compact Mode's player bar.

It is then drawn from `UnboxedTextSheets`: the same sheet with its background transparent, in a playlist colour,
black or white if any of the font's own can't be read without the box. A second colour that makes up most of
some letter (Santamp) stays solid; soft edges, darker shades and glows stay soft.

A sheet whose background is transparent or visibly patterned (judged by the space cell) is used as authored,
with no check that it can be read there. Refurbished Hitachi Stereo's title keeps its box.

**White text**, such as the library's source name and selected tab, is `white: true` with a ground: white, or
what stands in for it by the same rule, whether or not there is a box. On `.marquee`, and with a sheet used as
authored, it is the font's own colour.

The main window, the playlist's counters and a title in GEN.BMP's font don't use it.

## Titles in GEN.BMP's Letters

`SkinRenderer.drawGenFontTitleText` titles the windows a skin has no artwork for (Library, Visualizations, Waveform,
PeppyMeter and others) in the letters of its GEN.BMP: `Skin.genFont`, a `SkinElements.GenFont`, read with the skin.
Every skin has its own letter widths, so there is no table of positions: the letters are 7 px rows at y 88 (focused)
and 96 (not), and the colour at a row's top left separates them, in its top line only. A sheet without all 26, or
whose letters can't be read on their own background (`TextFont.minimumContrast`), has no font, and the title is in
TEXT.BMP's letters instead.

The title bar is 20 pt at every UI Size, so in either font the letters stop growing at that height. `drawTitleText`
draws the dark plate behind both.

## Common Pitfalls

1. **Using `bounds` instead of `drawBounds`** after scaling transform
2. **Forgetting text counter-flip** - text appears upside-down
3. **Hit testing in view coords** - must convert to skin coords first
4. **Non-tile-aligned widths** - causes sprite interpolation artifacts
5. **Drawing over skin sprites** - they already contain labels
6. **Using blend modes for color conversion** - causes sub-pixel artifacts when scaling; use offscreen pixel manipulation instead
7. **Tile seams** - visible lines where frame pieces meet, on any display; draw them with `drawFrameSprite` (see non-retina-fixes skill, § 3)
8. **Setting `NSTextField.backgroundColor` alone** - it is inert unless `drawsBackground = true`
9. **Trusting a requested window frame without checking the result** - required Auto Layout constraints in the content tree can derive a larger minimum size, causing `setFrame` to return a different frame silently. Hidden views still contribute constraints; `isHidden` does not remove them, so remove the view from the hierarchy when its constraints must stop applying. Log the requested frame next to `window.frame` before theorising. See `winamp-modern-skin-guide/reference/components/video.md` for the worked 395pt case.
10. **Leaving `.resizable` on a `ResizableWindow`** - from macOS 27, AppKit claims a press near a borderless `.resizable` window's frame in `super.sendEvent` and runs its own resize loop, so the view never gets `mouseDown`: a Classic close button in the top-right corner showed a resize cursor and ignored clicks. Create one with `ResizableWindow(contentRect:)`, which is `[.borderless, .miniaturizable]`; `.resizable` is held only during native fullscreen (`toggleFullScreen` adds it, exit drops it), which needs it to fill the screen, and `detectEdges` owns every edge, including the 3pt frame band AppKit used to supply on the right and top edges. Measure with `winhelper drag` at 1-14pt in from each edge before changing those bands, and drive the windows those bands belong to with `winhelper` to confirm they still open, stretch and close (or with `window-interaction-matrix.sh`; move the mouse to stop it).

## Key Files

| File | Purpose |
|------|---------|
| `Skin/SkinElements.swift` | All sprite coordinates |
| `Skin/SkinRenderer.swift` | Drawing code |
| `Skin/SkinLoader.swift` | WSZ loading, BMP parsing |
| `Skin/MarqueeLayer.swift` | Main window marquee (bitmap font, CALayer-based) |
| `Windows/Playlist/PlaylistView.swift` | Playlist view with bitmap font rendering |
| `Windows/*/View.swift` | Window views |
| `App/WindowPlacement.swift` | The single definition of "on screen" — pure `NSRect` statics |

## Art Window

The playing track's cover, star rating and VIS effects, in a centre-stack window that opens under
the player at its width with its height cut to the cover's aspect ratio. One shared content view
(`Art/ArtView.swift`) inside per-family chrome (`Windows/Art/`, `Windows/ModernArt/`). Owned by
[album-art-visualizer](../album-art-visualizer/SKILL.md) — read it before changing the window.

## Spectrum Analyzer Window

A standalone Metal-based spectrum analyzer visualization window that provides a larger, more detailed view of the audio spectrum than the main window's built-in analyzer.

### Opening the Window

- **Click** the spectrum analyzer display in the main window
- Context Menu → Spectrum Analyzer
- Window menu → Spectrum Analyzer

**Note:** Double-clicking the visualization area cycles the main window vis mode (Spectrum → Fire) instead of opening this window.

### Window Docking

The Spectrum Analyzer participates in the docking system alongside Main, EQ, and Playlist:
- Docks and moves with the window group when dragged
- Opens below the current vertical stack (Main → EQ → Playlist → Spectrum)
- State (visibility and position) saved with "Save State on Quit"
- **Center stack collapse**: hiding a stack window (EQ, Playlist, Spectrum) slides windows below it up by the closed window's height. Implemented via `slideUpWindowsBelow(closingFrame:)` in `WindowManager`. The closing frame must be captured BEFORE `orderOut`.

### Key Files

| File | Purpose |
|------|---------|
| `Visualization/SpectrumAnalyzerView.swift` | Metal-based spectrum view component |
| `Visualization/SpectrumShaders.metal` | GPU shaders for bar rendering |
| `Visualization/FlameShaders.metal` | Fire mode shaders (compute + render) |
| `Visualization/CosmicShaders.metal` | JWST mode shader |
| `Visualization/ElectricityShaders.metal` | Lightning mode shader |
| `Visualization/MatrixShaders.metal` | Matrix mode shader |
| `Visualization/SnowShaders.metal` | Snow mode shader |
| `Windows/Spectrum/SpectrumWindowController.swift` | Window controller |
| `Windows/Spectrum/SpectrumView.swift` | Container view with skin chrome |

### Quality Modes

| Mode | Description |
|------|-------------|
| **Winamp** | Discrete color bands from skin's `viscolor.txt` with floating peak indicators, 3D bar shading, and segmented LED gaps |
| **Enhanced** | Rainbow LED matrix with gravity-bouncing peaks, warm amber fade trails, 3D inner glow cells, and anti-aliased rounded corners |
| **Ultra** | Maximum fidelity seamless gradient with smooth exponential decay, perceptual gamma, and warm color trails |
| **Fire** | GPU fire simulation with audio-reactive flame tongues in 4 color styles |
| **JWST** | Deep space flythrough with 3D star field, vivid JWST diffraction flares as intensity indicators, and rare giant flare events |
| **Lightning** | GPU lightning storm with fractal bolts mapped to spectrum peaks and multiple color schemes |
| **Matrix** | Falling digital rain with procedural glyphs and selectable color/intensity styles |
| **Snow** | Audio-reactive layered snowfall with smooth flurry-to-blizzard intensity shifts |

### Decay/Responsiveness Modes

Controls how quickly spectrum bars fall after peaks:

| Mode | Retention | Feel |
|------|-----------|------|
| Instant | 0% | No smoothing, immediate response |
| Snappy | 25% | Fast and punchy (default) |
| Balanced | 40% | Good middle ground |
| Smooth | 55% | Original Winamp feel |

### Window Specifications

- **Default size**: 275x116 (same as main window at 1x)
- **Stretching**: Width and height can expand; minimum width stays skin-defined
- **Bar count**: 84 bars (vs 19 in main window)
- **Refresh**: 60Hz via CVDisplayLink
- **Skin colors**: Uses skin's `viscolor.txt` (24 colors)

### Context Menu

Right-click on the spectrum window for:
- **Mode** submenu - Switch between Winamp/Enhanced/Ultra/Fire/JWST/Lightning/Matrix/Snow modes
- **Responsiveness** submenu - Adjust decay behavior
- **Normalization** submenu - Choose Accurate/Adaptive/Dynamic scaling
- **Flame Style** - Choose flame color preset (Fire mode only)
- **Fire Intensity** - Choose Mellow or Intense reactivity (Fire mode only)
- **Lightning Style** - Choose lightning palette (Lightning mode only)
- **Matrix Color** - Choose matrix palette (Matrix mode only)
- **Matrix Intensity** - Choose matrix reactivity profile (Matrix mode only)
- **Close** - Close the window

Settings are persisted across app restarts.

## Hide Title Bars Mode (Modern UI Only)

Two-tier behavior controlled by `effectiveHideTitleBars(for:)` in `WindowManager`:

- **HT Off (default baseline)**: EQ/Playlist/Spectrum/Waveform always hide titlebars when docked, regardless of the HT setting. Main, ProjectM, and Library Browser show titlebars.
- **HT On**: ALL 6 windows hide titlebars unconditionally (docked or not). Main window frame size remains unchanged; the main view internally remaps/scales content to fill the reclaimed titlebar area with no top gap.

Key implementation details:
- `toggleHideTitleBars()` keeps the modern main window at full-height geometry and refreshes all managed window views (`needsDisplay` + `needsLayout`)
- **Startup**: `showMainWindow()` normalizes legacy compact HT frames back to full-height geometry via `normalizeModernMainWindowForHTIfNeeded()`
- `ModernMainWindowView` applies HT-only internal reflow in draw with a Y-axis context transform (`withMainContentLayoutTransform`, `contentLayoutScaleY`)
- HT internal reflow is mirrored in interaction math (`basePoint`/`scaledRect`) so hit testing, dirty-rect invalidation, marquee frame, and Metal mini-spectrum overlay geometry stay aligned with rendered controls
- Each view's `titleBarHeight` computed property returns `borderWidth` (not 0) when hidden, preserving the top border line
- Library Browser uses lazy drag: `mouseDown` records `windowDragStartPoint`; `mouseDragged` starts the drag on first movement when HT is on

## Every window closes

The base window rule: **every window closes from its top-right corner.** A skin that draws its own
close keeps it. Where a window has none, `FallbackCloseArea` (`Windows/Shared/`) stands in: a 14pt
square, 6pt in from the top and right edges, not drawn, outranking whatever content sits under it.
The inset keeps it off a rounded corner's transparent pixels (the window server sends those presses to
the window behind) and off AppKit's resize band. The hosted families' drawn closes (a `.wmz` palette
window, `.wal` glass chrome) are a different target, `SkinnedSurfaceChrome.closeButtonRect`, flush in
the corner where their art paints the ×.

Two seams own it, one per family; no content view knows about it:

- **Original/Metal** — `BorderlessWindow.sendEvent` takes the press itself whenever
  `effectiveHideTitleBars(for:)` is true (HT on, or a docked sub-window), ahead of the resize edges and
  any subview, and closes on a release still inside the corner. What closing means is the window's:
  `performCloseAction()` runs the controller-set `closeAction` (the main window quits, Sonos goes
  through `toggleSonos()`) or `close()`, and a drawn close button whose action is more than `close()`
  calls the same method, so the two cannot drift. Classic never reaches the corner —
  `effectiveHideTitleBars` is false outside Modern UI.
- **`.wal`** — `WinampModernMainView.hostChromeHit` answers `.close` for the corner when the scene has
  no close of its own (`needsFallbackClose`: no glass chrome, no visible `action="CLOSE"`); `hitTest`
  and `mouseDown` each test it once, and every close goes through `requestClose()`. It closes on the
  press, as the glass chrome's close always has. See
  `winamp-modern-skin-guide/reference/components.md` § *The window layer these views sit in*.

Any managed window closing in Modern UI posts the layout change from
`handleModernManagedWindowWillClose` (the willClose observer), the Modern half of
`handleCenterStackWindowWillClose`, so the seamless stack shadow and the neighbours' shared edges stop
outlining it.

## UI Size Mode (Both UI Modes)

UI label is **UI Size** with mutually-exclusive percentage rows: **50%**, **90%**, **100%**, **105%**, **110%**, **115%**, **125%**, **135%**, **150%**, **175%**, **200%**, **250%**, and **300%**.

AIMP skins also get **25%**, **30%**, **40%**, **60%**, **70%** and **80%**, because an AIMP deck can be larger than the screen. The family trait `offersSmallUISizes` gates them, and `UIScaleLevel.levels(for:)` builds each family's menu from it. A mode switch carries a small step into another family as the nearest level that family offers (`offered(by:)`), so AIMP at 25% becomes 50%. The exception is WMP: `performReloadUI` does not carry a level into a WMP window (it opens at 100%), so a switch from AIMP at 25% to `.wmp` lands at 100%.

`UIScaleLevel.nearest(toScaleFactor:)` maps an arbitrary multiplier onto the ladder (ties to the larger level, ends clamp). It exists for callers that think in factors rather than menu rows — a `.wal` skin's `setScale`, which is answered by this system and not by a scale of the skin's own; 175/250/300 are on the ladder because that skin's configurator offers them.

- **Scale levels**: `UIScaleLevel` stores percentage raw values (`"100"`, `"105"`, etc.); `scaleFactor` is `percent / 100`.
- **Two scales**: `WindowManager.playerScale` is the player's and a skin's own windows'; `classicScaleMultiplier` is NullPlayer's own windows'. They differ only below 100% in a family that `shrinksSkinOnly` (`.wal`, WMP, Audion, Sonique, AIMP), where the second stays at 1. A NullPlayer window drawn in a `.wal` skin's frame takes the second: a hosted one (`WinampModernHostedWindowMaterializer`), a synthesized playlist or library, and the separate frame window some skins (Ebonite, Itemskin) put around them (`auxiliaryScale(of:)`). A container the skin declares takes the first. `applyDoubleSize` sizes the player by the first and everything else by the second.
- **Free-scale drags**: a drag resizes on every mouse move and AppKit rounds each frame, so `applyDoubleSize` scales from `UnroundedWindowSizes`, not from the frame, in a family that `drawsPixelArt`.
- **Source of truth**: `WindowManager.uiScaleLevel`; the legacy `isDoubleSize` API remains a compatibility shim (`true` writes 150%, reads are true for any non-100% value).
- **Modern UI**: live toggle — `ModernSkinElements.scaleFactor` is computed (`baseScaleFactor * sizeMultiplier`). Do NOT cache `scaleFactor` in a `let` property. Views should refresh renderers on `.doubleSizeDidChange`.
- **Classic UI**: also live (no restart). `MenuActions.setUIScaleLevel(_:)` assigns `WindowManager.uiScaleLevel`; `applyDoubleSize(previousScale:)` resizes every window in place using the exact `newScale / oldScale` transition ratio. Classic views self-scale their skin rendering from their own `bounds`, so resizing is enough -- **but** they're layer-backed with `.onSetNeedsDisplay`, so a bare resize leaves a stale, stretched "ghost" of the old size (visible until the window is recomposited, e.g. by switching Spaces). `applyDoubleSize()` ends by walking every visible window's view tree (`forceRedrawTree`) setting `needsDisplay = true` + `displayIfNeeded()` to force the repaint.
- **Classic Library content**: the Library window remains freely stretchable, so its fonts must not derive from window bounds. `ClassicLibraryBrowserView.contentScale` uses `WindowManager.classicScaleMultiplier` to scale bitmap text, system fonts, row height, column-header height, and matching text hit-test measurements. Manual Library resizing therefore adds space without changing text size, while changing **UI Size** scales the text and row metrics.
- **Minimum sizes**: `WindowManager.nativeWindowMinimumSize(for:)` is the one table of a native window's least size at the current UI Size; `HostedWindowBorderLayout` keeps `window.minSize` at it plus the border in play, on every layout change. Never set `minSize` alone: the next layout change puts the table's back.
- **Library and Visualizations size** (`WindowManager+SideWindows.swift`): both windows beside the player follow the same rules. Their minimum (`minimumSize` on each controller) follows UI Size and stops at the screen's height, a lent border included. The size scales from `UnroundedWindowSizes` in every family, so a step held at the minimum or the screen's height still comes back to the size it started from. In Classic and Original they span the center stack when other windows are docked under the player; with the player alone, or beside a foreign skin, each scales its own height. A closed one is resized too, by its own height even beside a stack, as is the frame remembered before there is a window (`lastPlexBrowserFrame`, `lastProjectMFrame`). The interior stored for a `.wmz` skin carries the UI Size it was read at and is converted when read.
- **Fast switching guard**: `WindowManager` tracks the last applied level separately from the requested level. If another UI Size change arrives during a resize pass, it records the pending value and applies only the final requested level after the current pass finishes, using the last actually-applied scale as the ratio base.
- **Startup restoration**: `uiScaleLevel` is restored in `AppStateManager.restoreSettingsState()` before sub-windows are shown, so saved enlarged geometry is not double-applied during restore. The main window's frame goes on before the scale, so a `.wal` window comes back at the skin's canvas (`mainFrameForRestore`), recorded beside the frame in `winampModernMainCanvas` because below 100% a rounded frame does not divide back to it. With no skin loaded the error placeholder keeps its own size. Scale and window frames restore only when the saved and running `PlayerUIMode` values match exactly; Modern and Metal share controller families but have incompatible geometry and therefore count as a mismatch. A mismatch starts at 100% and uses default frames while mode-independent audio/EQ/playlist state still restores. Saved states without `uiScaleLevel` fall back from legacy `isDoubleSize=true` to 150% only for an exact-mode restore.
- **App-state policy**: See `../app-state/SKILL.md` for session restore scope, preference ownership, edition scoping, and reset rules.
- **Interaction with mode switching**: `reloadUI(to:)` captures the current `uiScaleLevel`, collapses to 100% in the current mode *before* the switch, then re-applies the captured level in the target mode after windows are recreated but **before** `enterCompactMode()` (so a Compact-Mode capture records the enlarged layout, not a 1x one). The two UI systems have different window geometry -- and modern layout is driven by the global `ModernSkinElements.sizeMultiplier` -- so forcing old-mode enlarged frames onto freshly-created target-mode windows renders them distorted. `prepareUIRuntime` also pins `sizeMultiplier` to the current `uiScaleLevel` when entering a modern family, so modern windows are *created* at the right base scale rather than inheriting a stale value. The collapse runs `applyDoubleSize()`, which temporarily force-docks every visible auxiliary into its canonical layout. `reloadUI` therefore captures every detached auxiliary frame first and restores those exact floating frames after re-applying UI Size. This applies whether the regular main window or Compact Window is active; docked windows are intentionally recomputed against the target family.
- When title bars are hidden, all window drags pass `fromTitleBar: true` to allow undocking
- Classic windows use drawing transform offset (`translateBy`) to shift the skin image up; modern windows use conditional `titleBarHeight`

## Live UI Mode Switching (Modern ↔ Classic, no restart)

Switching UI mode rebuilds **only the mode-dependent window layer** in-process — no app
restart. `AudioEngine` is owned by `WindowManager` (not by any window), so playback,
casting, playlist, current track, seek position, and play/pause survive the switch
untouched; audio state is deliberately never snapshotted.

**Entry points** (`ContextMenuBuilder` / `MenuActions`): `setClassicMode()` /
`setModernFamilyMode(_:)` (Original and Original-Metal), plus the skin-driven switches
`selectClassicSkin` / `selectModernFamilySkin(_:)`
(picking a skin for the other mode switches into it). All call
`WindowManager.reloadUI(to:)`. Classic **UI Size** changes are also live
(see the UI Size Mode section) — nothing in the UI still requires a relaunch.

**`WindowManager.reloadUI(to:)`** orchestration:
1. `captureModeDependentLayout()` — snapshot which mode-dependent windows are open + frames; snapshot Compact Mode.
2. `teardownModeDependentWindows()` — synchronous; completion gates recreation. Orders out, calls `prepareForUITeardown()` on each controller (cancels tasks/timers, stops render loops, unregisters audio consumers), detaches docked children, `close()` + nils the mode-dependent controllers, clears drag/snap/dock state, and flushes the `ObjectIdentifier`-keyed geometry caches. **Preserves `videoPlayerWindowController`** (`video-playback` § *Window lifetime*).
3. Flip `isModernUIEnabled` — the `show*()` paths read it to choose classic vs. modern controllers, so it must change *between* teardown and recreate.
4. `prepareUIRuntime(forModernUI:)` — `ModernSkinEngine.shared.loadPreferredSkin()` entering modern; reset classic spectrum transparent-bg keys entering classic. Classic `currentSkin` is loaded once at init and survives, so no classic reload is needed for a plain mode toggle (skin-driven classic switches load the chosen skin via `loadSkin` *before* `reloadUI`).
5. `audioEngine.applyEQLayout(forModernUI:)` — reprograms the shared fixed-21-band EQ node to the target layout (mirrors to the streaming player internally); guard-idempotent.
6. `rebuildMainMenu()` via `(NSApp.delegate as? AppDelegate)?`.
7. `recreateModeDependentLayout(snapshot)` — `showMainWindow()` + `makeKeyAndOrderFront`, restore sub-window visibility/frames via `show*(at:)`, re-push presentation state; restore Compact Mode last.

**The main window keeps the outgoing *position* and the incoming *size*.** Every family lays its
main window out at its own base size — classic `Skin.mainWindowSize * scale`, modern off
`ModernSkinElements`, a `.wal` skin at whatever its own layout declares — so
`recreateModeDependentLayout` must not stamp the snapshot's whole frame onto the freshly created
target-mode window. `WindowManager.mainFrameForModeSwitch(outgoing:ownSize:)` keeps the snapshot's
origin, substitutes the new window's own size, and anchors the top-left (the corner
`applyDoubleSize` resizes around). It runs **unconditionally**: the UI Size re-apply below happens
only when the captured level is not 100%, so relying on it left `.wal` (Ebonite, 197×297) → Classic
drawing a 275×116 skin scaled down inside a 197×297 window at 100% — and the bug correspondingly
*vanished* at any other UI Size, which is what pinned the mechanism. This is the same rule
`AppStateManager.mainFrameForRestore` applies at launch (see the `winamp-modern-skin-guide`
rendering reference, BB2c); a test asserts the two agree.

**Sub-windows keep only their position across a family switch.** `recreateModeDependentLayout`
passes a sub-window's snapshot frame through `carried(_:)`, which is nil when the switch crosses
families, so the window opens at the incoming family's own default size and placement; a detached
one gets its top-left back from `restoreDetachedWindowFrames`. The Equalizer
and the Playlist follow this rule (M94: Classic and Audion kept a Sonique-era 320-wide Equalizer;
M96: an `Aqua_x1` 275x116 Playlist came back at 344x145 after a round trip through Classic or
Original). A Playlist resized in Classic or Original therefore keeps that size only within the family.

**Classic's column is always main, EQ, playlist, top to bottom.** A Classic skin's art often runs
across all three windows as one picture (`kakarin_christmas_by_rika24` is one face over main, EQ and
playlist), so any other order splits it. Launch opens the EQ before the playlist; a switch into
Classic from another family does the same and opens both fresh beneath the main window
(`recreateModeDependentLayout`); an EQ opened later goes directly under the
main window and pushes the windows docked there down by its height (`insertClassicEqualizerBelowMain`;
closing it slides them back up); Snap To Default stacks EQ then playlist
(`centerStackWindowsBelowMain`). A detached EQ still opens in that slot, so when the restore moves it
away the windows docked beneath the vacated slot move up (`closeClassicEqualizerSlot`, `performReloadUI`).
A change to any of those paths keeps that order. To check it, apply a
Classic skin from another family (Skins ▸ Search Skins…, or `osascript menu.applescript skin`) and read
`winhelper windows`: NullPlayer, Equalizer, Playlist by rising `y`.

**Audio-consumer ordering safety**: consumer sets in `AudioEngine` (spectrum/waveform/
stereo/magnitudes) are **ref-counted** (`[String: Int]`), so a late `remove` from an old
view's deferred `deinit` cannot wipe a same-id registration the replacement already made.

**DEBUG-only** `debugRecreateModeDependentWindows()` (Window menu → "Recreate Windows
(Debug)") runs the same teardown/rebuild in the *same* mode — the leak/lifecycle test that
de-risks the live switch. Requires a debug build: `./scripts/kill_build_run.sh --debug`.

### Edition persistence policy

`AppPersistence` is the single edition-neutral seam for UI-mode and session-geometry
persistence. The full edition returns `forcedUIMode == nil` and leaves every key unchanged.
A build compiled with `EDITION_CUSTOM` supplies `EditionPolicy.forcedUIMode` and
`EditionPolicy.preferenceNamespace`. Treat these as one required isolation package:
forcing a downstream mode without namespacing its session state can let the full edition
decode that unknown mode through the legacy Classic/Modern fallback and accept incompatible
geometry as an exact match.

- `PlayerUIMode.stored(in:)` returns the forced mode before consulting any defaults domain,
  including the `-uiMode` launch argument. `persist(in:)` writes nothing in a forced edition.
- EQ layout initialization also resolves through `PlayerUIMode.stored()` rather than reading
  the shared `modernUIEnabled` mirror. Use the distinct `usesModernEQLayout` policy when adding
  a downstream mode: it may intentionally differ from `usesModernControllers` (for example,
  custom controllers with the 21-band modern EQ).
- `WindowManager.uiMode` is seeded once and held in memory, so launch-argument defaults cannot
  pin or revert later live switches. Both the setter and `reloadUI(to:)` reject a target that
  differs from the forced mode; the reload guard is required because rejecting only the setter
  would still let teardown/recreation use the invalid target.
- `AppPersistence.key(_:)` scopes only `rememberStateEnabled`, `savedAppState`, and the legacy
  `*WindowFrame` channels. Accounts, server configuration, media data, skins, and other
  intentionally shared preferences remain unscoped.
- The full edition uses identity keys and retains its legacy-frame behavior. A scoped edition
  never resolves or clears the unscoped frame/session keys, so it starts with fresh
  edition-specific UI geometry instead of migrating an ambiguous snapshot.
- `WindowManager.saveWindowPositions()` is a compatibility-only legacy writer in NullPlayer;
  current launch restoration uses `AppStateManager`, and `restoreWindowPositions()` has no
  NullPlayer caller. The namespaced legacy channel remains for downstream consumers and
  migration compatibility.

## Window Drop Shadows (Every Family)

- Every skin window casts `SkinWindowShadow` (`Windows/Shared/`): a click-through child window
  ordered below it, holding a blur of the window's outline with the outline knocked back out.
  AppKit's own (`hasShadow`) is not used on a skin window: it traces every non-zero alpha pixel,
  and macOS draws a hard rim along that edge — around a face's baked-in soft shadow, for one (#527).
- `.wal`, `.wmz`, Audion, Sonique and AIMP attach it to their engine's outline (their skills). Classic, Original
  and every shared window — playlist, EQ, library, visualizers, video — set
  `window.hasSkinShadow = true` (`Windows/Shared/NSWindow+SkinShadow.swift`): the outline is the
  content view's layer tree rendered at one pixel per point, and an opaque window's is its frame.
  `render(in:)` draws nothing for a GPU layer, so each visible opaque `CAMetalLayer` and every
  `CAOpenGLLayer` (projectM) is filled solid; a Metal layer made translucent is left out.
  A new window or a new family sets the same property, never `hasShadow`.
- **Rebuilt on** attach, resize (`SkinWindowShadow` itself), a skin change — Classic's
  `SkinWindowShadow.skinDidChange` from `WindowManager.notifySkinChanged`, Original's own
  `ModernSkinEngine.skinDidChangeNotification` — pulled a turn late so it reads the new skin's
  pixels, and `window.invalidateSkinShadowShape(_:)` when content moves the outline at the same
  size. The outline is fingerprinted, so a pull that finds it unchanged rebuilds nothing.
- **Seamless docking (Original):** a seamless skin casts **one shadow per docked group**.
  `SeamlessStackShadow` (`Windows/Shared/`) casts once per layout change, right after
  `windowLayoutDidChange` is posted, so every view has already updated its corner mask, and a turn
  after every window move (`setNeedsCast()`, coalesced), since a snap or a carried child posts no
  layout change. It pulls the docked groups from `WindowManager.seamlessStackLayout` — a window
  dragged alone is left out of them — and gives each skin-shadowed
  member a `SkinShadowRole` through `window.castSkinShadow(_:)`. The main window when it is in the
  group, else the lowest window number, casts the union of every member's outline through
  `SkinWindowShadow.outlineBounds` (a shape rect larger than its parent), and the rest are hidden
  (`isSuppressed`). Members need no part in it, so Stats, Sonos and video join too. The caster
  pulls again when membership or a member's relative frame changes. A view whose corner squared or
  rounded calls `window.invalidateSkinShadowShape("corners")`, and a hidden member hands that to
  its caster. Mid group drag nothing regroups, because the dragged window lands a step after its
  peers, so the shape holds until the drop. Outside Original mode, or in a skin that docks with
  visible seams, the pass hands every former member its own shadow back and touches nothing else.
  Any change to the shadow's size — a new `outlineBounds`, a resize, a `.wal` layout switch — clears
  its image and fingerprint and bumps `sizeGeneration`, and `finishBuild` drops a build pulled
  under an older generation and pulls again. The frame changes at once, the build lands later, and the
  old image laid into the new frame (`contentsGravity = .resize`) read as a stray box. Every dock
  produces such a build: the views' `"corners"` pull runs on `windowLayoutDidChange`, just before
  the stack regroups. Trace: `stale <size>`. A member's
  outline is its content view's layer, so a skin-shadowed window's content view must be
  layer-backed (`wantsLayer`) or it casts nothing and leaves a hole in its group's shadow.
- **An app unhide re-links every shadow.** After the app is hidden and shown again, AppKit keeps the
  shadow a child of its window (`parent` still names it) but carries it the wrong distance on every
  drag — up to twice as far, measured on an Original main window with no code of ours touching the
  shadow during the hide — so it slid off the skin as a window-sized outline until something
  re-linked it. `SkinWindowShadow.relink()` removes and re-adds the child on
  `NSApplication.didUnhideNotification`. Trace: `relink after unhide`; a `reassert frame` line names
  the shadow's frame before (`was=`) and after (`want=`), so a shadow not following its window shows
  as one such line per drag step.
- **The shadow wears its window's alpha.** `SkinWindowShadow` observes the parent's `alphaValue`
  and copies it to the shadow window, so any code that hides a skin window by alpha hides its shadow
  too. A `.wmz` hosted window restored at launch is held at alpha 0 while its frame renders
  (`HostedWindowBorderLayout.hold`, up to ~2 s on Combat_Flight_Simulator_3's Library) and cast an
  empty shadow box for the whole hold before this. Only the final alpha is followed, not a fade.
- **AppKit's shadow stays** on transient panels (skin-loading overlay, row thumbnail preview, Audion
  slider popups), on the app-authored `.wmz` fallback player, and on the Compact Mode window: it
  fades by `alphaValue`, which AppKit's shadow follows and a separate shadow window does not, so
  `CompactModeWindowController.setupWindow` turns the borrowed browser's skin shadow off.
- **Shared code that walks windows exempts `SkinShadowWindow` by type:**
  `updateDockedChildWindows` keeps it as a child of the main window, and Compact Mode's
  `orderOutOrphanedAppWindows` skips it (the video player's shadow stays visible with the player).
- Toggle: **Window Shadows** (Windows menu and right-click menu), every family, `skinWindowShadows`,
  default on. Trace: `NP_SKIN_SHADOW_TRACE=1`.
- The shadow is its own window, so `winhelper capture` of a skin window never shows it: use
  `capture-region`, or capture the `NullPlayer.SkinShadow` window by id.

## Windowshade Mode (Classic Only)

The Classic main window, equalizer and playlist roll up into 14 skin-pixel strips drawn from the skin's own art. The
0.27.0 version was removed for layout glitches: every view had to lay itself out a second way. This one doesn't touch
the normal views' layout.

- **One view draws all three strips.** `ClassicShadeView` takes the window's place as `contentView` while it is rolled up
  (`ClassicShadeController.syncShade`), so the normal view is out of the window and never sees 14 pixels.
- **State** is `WindowManager.classicFullHeights`: a rolled-up window's full height, at UI Size 100%. Everything that
  computes a Classic window's height goes through `shadedHeight(_:full:scale:)`. A new height rule that skips it opens
  the window strip-high or full-high at the wrong time.
- **The strip's height** follows UI Size (`classicShadeHeight(scale:)`); the title bar stays where it is and docked
  windows are carried (`setRolledUp`).
- **A strip is lower than the gap the stack repair closes** (`repairClassicCenterStackFrames`), so with one docked under
  the main window the repair reaches half a strip only (`stackedStripHeight`). Any other near-dock tolerance has to stay
  below a strip's height too.
- **`contentView` is the strip** while a window is rolled up. Code that pictures or reads the main window through it asks
  `isRolledUp` first, as `SkinPreviewStore.saveShownSkin` does.
- **Leaving Classic** unrolls everything. `AppStateManager` saves `rolledUpWindows` and restores it before the frames.
- **Geometry and sprites** are `SkinElements.Windowshade`, drawing is `SkinRenderer+Windowshade`. A skin whose strip has
  no buttons painted on (the bundled Silver) or no strip art gets plain glyphs. Strip pieces that touch are drawn with
  `drawFrameSprite` (`non-retina-fixes` § 3). `Windowshade.controls` is the one list of a strip's controls: clicks, plain
  glyphs, accessibility and tooltips read it, and a new one needs its tooltip in `ClassicTooltips+Windowshade.swift`.

Covered by `ClassicShadeTests`.

## Compact Mode

Compact Mode is a WindowManager state transition, not a second main window style.

Key implementation details:
- `WindowManager.enterCompactMode(revealWindow:)` snapshots regular windows, establishes the compact window's presence on the current Space, detaches docked child windows, orders regular windows out, switches the app to `.accessory`, **re-activates NullPlayer** (`NSApp.activate`) so the `.accessory` transition doesn't hand the Space to a fullscreen app, creates the status item, and owns the Compact Mode state (`regular`, `compactVisible`, `compactHidden`). See the Spaces gotchas below.
- `Windows/CompactMode/CompactModeWindowController.swift` owns a private browser controller (`ClassicLibraryBrowserWindowController` or `ModernLibraryBrowserWindowController`) and calls `setCompactMode(true)`. Do not replace this with a custom compact-only view; Compact Mode must keep the same browser compact surface and embedded compact player bar behavior as the old implementation.
- Compact updates are forwarded through the compact controller (`updateCompactBarTime`, `updateCompactBarTrack`, `updateCompactBarPlaybackState`) so playback state stays live while the regular windows are hidden.
- The status item left-click toggles compact visibility. Right-click opens the compact menu. Hidden compact mode remains in `.accessory` until explicitly exited.
- Exiting Compact Mode removes the status item, switches back to `.regular`, rebuilds the main menu asynchronously, restores the regular window snapshot, then reattaches/restores docked windows. It then **bounces the activation policy** (`.accessory` → `.regular` back-to-back) to force the menu bar to re-own, and calls `reassertRegularActivation()` (activate + make the main window key + re-apply the Dock icon) on the next runloop turn. See the `.accessory → .regular` menu-bar gotcha below.
- Entry points: the **Compact Mode** item in the main-window right-click menu and the `Windows` menu (placed on its own line, separated, above Always On Top), plus the modern main window's **CP** toggle button (`btn_compact`). The CP button click forces the button's active (on) highlight and `display()`s it synchronously *before* deferring `toggleCompactMode()` to the next runloop — `enterCompactMode` is heavy synchronous AppKit work (activation-policy switch, window teardown, status-item creation) that, run inline in `mouseUp`, would block the press repaint and beachball. The fallback toggle-button renderer keys its highlight off the on-state only (not `isPressed`), so `compactButtonActivating` forces the on-look during the transition.

Placement rules:
- The compact window is positioned by `CompactModeWindowController.position(anchoredTo:)`.
- On show, align the compact window's top edge to the current screen `visibleFrame.maxY`; do not leave a top margin/gap below the menu bar.
- The window is centered **exactly** under the status-item icon (`origin.x = iconCenterX - width/2`) with **no clamping**. Do not clamp the origin back onto the screen — clamping a wide window centered under a near-right-edge icon is exactly what jammed it against the right margin. If the icon sits near a corner, the window legitimately sits near that corner.
- **No fallback placement.** There is no top-right / screen-center / "button not available yet" fallback. The reveal is gated on a *settled* anchor (see *Compact window reveal positioning*); if the anchor never resolves, the window stays unrevealed rather than appearing at a guessed spot. The dead-end is surfaced — not silently swallowed: `startAnchorDiagnosticTimer` runs in **all** builds and `NSLog`s after ~2.5s with no reveal (and additionally `assertionFailure`s in DEBUG). This is the only release-safe signal for the rare case where `button`/`button.window` is nil at `show()` time (status-item layout churn), so the frame observers never attach and nothing else could reveal or report the alpha-0 window. Do **not** "fix" that case by revealing at a guessed position — a guessed spot is the right-edge bug this whole design exists to avoid.
- Keep the compact width based on the browser surface's `minimumCompactContentWidth`. Do not force a narrower hard-coded width, and do not abbreviate/truncate browser tab labels just to make the window thinner.
- Use `.moveToActiveSpace` for the compact window, not `.canJoinAllSpaces`. Showing/hiding from the status item should reveal the compact window on the user's current desktop/Space, not stick to a previous Space or appear everywhere.
- The setup-time `position(anchoredTo: nil)` call **sizes only** (once, while `needsInitialSizing`) and never sets the origin. Use `display: false` for hidden frame changes and delay shadow/key/display until the final centered frame is applied on reveal.

### Spaces / virtual-desktop gotchas (hard-won)

These are subtle and only reproduce with multiple Spaces / a fullscreen app on another desktop. Verify any change to the enter/exit sequence against that setup.

- **`.accessory` transition steals the Space.** `NSApp.setActivationPolicy(.accessory)` makes macOS resign NullPlayer and **activate the next app in the stack**. If that app is in native fullscreen on another Space (e.g. Console), macOS switches the user to that Space, and the `.moveToActiveSpace` compact window then follows. The diagnostic signature is a `NSWorkspace.didActivateApplicationNotification` for another app firing immediately after the policy change. Fix: call `NSApp.activate(ignoringOtherApps:)` right after `setActivationPolicy(.accessory)` so NullPlayer stays frontmost on the current Space. The exit path already does this after `setActivationPolicy(.regular)`; entry must mirror it. (Merely ordering the compact window front/key does **not** prevent the handoff — the policy change yields activation regardless.)
- **Re-activation needs a current-Space window to land on.** Because the regular windows are ordered out before the policy change, call `compactWindowController?.establishPresenceOnActiveSpace()` (orders the invisible alpha-0 compact window front on the current Space) *before* `orderOutRegularWindows()`, so the `NSApp.activate` above has a NullPlayer window on the current Space to focus.
- **Never `orderOut`/`orderFront` a native-fullscreen window.** Doing so forces macOS to switch to that window's own Space to run the show/hide animation. `orderOutRegularWindows`, `orderOutOrphanedAppWindows`, and `restoreRegularWindowSnapshot` all skip windows where `isInNativeFullScreen(_:)` (`styleMask.contains(.fullScreen)`); leave them untouched on their Space.
- **`.accessory → .regular` menu bar does not rebuild while the app stays active — bounce the policy.** On exit two things lag behind the transition: (1) macOS rebuilds the Dock tile and substitutes the **generic executable icon**, and (2) the **whole menu bar stays owned by the previously-active regular app** — the system menu bar shows *another app's* menus (not empty NullPlayer menus), and it persists until the user minimizes/restores a window. Root cause: the menu bar only re-owns on a genuine activation transition, but NullPlayer is **already the active app** throughout the round trip (exiting from the status-item menu keeps it active; the launch-straight-into-Compact path launches active and `enterCompactMode` re-activates it under `.accessory`). In that already-active state **both `NSApp.activate` *and* `NSApp.deactivate()` are no-ops** — confirmed by diagnostics: after `NSApp.deactivate()`, `NSApp.isActive` is still `true` and the menu bar still shows the other app. The **only** reliable trigger is bouncing the activation policy: `NSApp.setActivationPolicy(.accessory); NSApp.setActivationPolicy(.regular)` back-to-back in the deferred restore block, which forces AppKit to re-own the menu bar. `exitCompactMode` does this, then re-asserts the rebuilt menu + `reassertRegularActivation()` (activate + `makeKey` + Dock icon) on the next runloop turn. Verified with screenshots across launch-into-compact and live-toggle exits, app active and inactive at exit. The `restoreRegularWindows: false` live-UI-switch path skips this (it re-enters compact immediately). **The bounce has one cost:** it makes macOS rebuild the Dock tile *asynchronously*, and that rebuild can land after the re-assert and stamp the tile with the **generic executable icon** (a black tile literally labelled "exec"). `exitCompactMode` therefore re-applies `restoreDockIconImage()` at `+0.3s` and `+0.8s` after the bounce so it wins that race. This is only observable on the **un-bundled dev binary** (`kill_build_run.sh`), which has no bundle icon to fall back to; a shipped `.app` rebuilds from its `CFBundleIconFile`. Both fixes verified with Dock screenshots (bare binary and a real `.app` bundle).
- **Compact Mode needs its own Quit — `.accessory` has no menu bar or Dock icon.** The only in-app quit while compact is the status-item right-click menu, so `presentCompactStatusMenu` includes a **Quit nullPlayer** item (`NSApplication.terminate(_:)`). Without it users are forced to Activity Monitor / force-quit, which bypasses `applicationWillTerminate → AppStateManager.saveState()` and loses that session's persisted settings (e.g. the selected skin restores to a stale value on next launch, because the stale AppState blob overwrites the newer UserDefaults skin key). A clean `terminate` runs `saveState` and the skin persists — verified.

### Live UI switch (Classic↔Modern) while in Compact Mode

`reloadUI(to:)` must not naively call `exitCompactMode()` then `enterCompactMode()`:

- `exitCompactMode` restores asynchronously (state stays `.exiting` until a deferred block), so a synchronous re-enter hits the `.regular` guard and is silently dropped. `exitCompactMode` is **completion-based**; run the teardown/rebuild/re-enter inside the completion.
- Pass `exitCompactMode(restoreRegularWindows: false)` on this path: re-showing the still-hidden `.managed` regular windows would pull the user to whatever Space they live on. Derive the rebuild snapshot from the pre-compact capture (`modeDependentLayout(from: regularWindowSnapshot)`) instead of the live (hidden) windows.
- `enterCompactMode()` re-captures `regularWindowSnapshot` from the live windows, which **loses hidden mode-independent app panels** (they survive teardown but stay hidden). Carry those fields forward with `reapplyModeIndependentWindows(from:)` after the rebuild. The debug console is exempt from Compact Mode hiding and stays visible throughout, as does the video player (`video-playback` § *Window lifetime*).

### Compact window reveal positioning

The reveal is **event-driven with no fallback** (this replaced the old retry-polling budget, which revealed at a guessed position once the ~0.3s budget expired). In `show(anchoredTo:)` for a not-yet-visible window: keep it at alpha 0, register `NSWindow.didMove`/`.didResize` observers on `button.window` **first**, then do a synchronous `isStatusAnchorReady` check. Reveal **exactly once** (guarded by `hasRevealed`) the instant the anchor is ready — no attempt cap, no timeout. AppKit always posts a move when it slots the icon into the menu bar.

- `isStatusAnchorReady` requires **both** signals: (1) **Y** — menu-bar proximity (`buttonScreenRect.maxY` near `screen.frame.maxY`), and (2) **settled X** — the icon's rect is **not flush against either screen horizontal edge** (`statusItemEdgeInset`). During the `.accessory` entry churn a brand-new `NSStatusItem` is briefly reported **flush in the screen's top-right corner** (right edge == `screen.frame.maxX`) before AppKit slides it into its real slot. A real status item never sits in a corner (Control Center et al. are always to its right), so a flush-edge X means "still laying out — keep waiting for the next move notification." Centering under that transient corner X is what put the window hard against the right edge — the bug that survived PRs #306/#307, which chased the rarely-fired fallback rather than the bad measurement. This same check also rejects the older near-left-origin placeholder ("left-aligned" bug). It is correct ~90% of the time without the check; the failure mode is the slow `.accessory` churn (e.g. entering Compact Mode with all windows open) losing the layout race.
- **Re-anchor only** on the initial reveal and on `NSApplication.didChangeScreenParametersNotification` (display reconfig). After `hasRevealed`, incidental status-button `didMove`s are ignored so a menu-bar relayout (another app adding/removing an item) can't snap a **user-dragged** compact window back under the icon.
- **No-fallback de-risk:** a DEBUG-only timer fires `assertionFailure`/`NSLog` if the anchor hasn't resolved after ~2.5s, so a genuinely stuck invisible window surfaces loudly in development rather than silently. It is purely diagnostic — never a positional fallback.
- Tear down both frame observers, the display-config observer, and the diagnostic timer in `hide()` and `deinit`.
- The logic lives entirely in the shared `CompactModeWindowController` (`modernUI` only selects the embedded browser surface), so classic, modern, and metal skins all reveal through this one path — there is no mode-specific positioning to keep in sync.

## Compact Window

Compact Window is the free-floating sibling of menu-bar Compact Mode. It reuses
`CompactModeWindowController` and the embedded browser compact surface, but it must not
change activation policy or create a status item.

Implementation rules:
- `WindowManager.compactWindowEnabled` is the source of truth and persists under
  `compactWindowEnabled`. It is mutually exclusive with `compactModeEnabled`.
- Entering Compact Window hides **only** the main window, records whether main was visible,
  creates the shared compact controller if needed, and calls `showFloating(level:)`.
  Secondary windows stay visible and keep their frames.
- `CompactModeWindowController.showFloating(level:)` uses `.normal` level by default,
  `.managed` / `.fullScreenAuxiliary` collection behavior, immediate alpha-1 reveal, and
  frame persistence via `compactWindowFrame`. Do not run status-anchor observers,
  display-reconfig anchoring, diagnostic timers, or `.statusBar` level juggling in floating mode.
- `showMainWindow(reveal:)` must not reveal main while `compactWindowEnabled` is true. Generic
  app reopen handling should call `WindowManager.handleAppReopen()`, which focuses/re-shows
  Compact Window and keeps main ordered out. This prevents returning from another Space or a
  fullscreen app from reopening both Compact Window and the main window.
- The compact-bar update forwarders must run for `compactModeEnabled || compactWindowEnabled`
  so track/time/play state stays live in both variants.
- The classic and modern compact player bars should start a window drag from non-control
  regions when `compactWindowEnabled` is true. Keep playback buttons, seek, volume,
  close/minimize hit targets consuming their own events. Menu-bar Compact Mode remains anchored
  and should not become draggable from the title/player bar.
- **Pill look (Original and Metal skins).** The Compact Window has a rounder window and capsule tabs, panels
  and sliders; Compact Mode and the full library keep the skin's own shapes.
  `CompactModeWindowController.isFloatingMode` decides, pushed to
  `ModernLibraryBrowserView.isFloatingCompactWindow`. The radii and metrics are in
  `ModernSkin/PillLook.swift`; `ModernSkinRenderer.pill` and `ModernLibraryTab`'s `pill:` draw with
  them. A skin's own slider images still win.
- Live UI switching should exit Compact Window, rebuild the mode-dependent window layer, then
  re-enter Compact Window so the embedded classic/modern compact surface matches the new mode.

### Library and Compact Window visual backdrops

The regular Library and Compact surfaces each support a durable visual mode: **Off**, **Cava**,
**Art**, or **Cava + Art**. They persist independently as `libraryBackdropMode` and
`compactBackdropMode`. Controls live under **Visuals > Library Window** or
**Visuals > Compact Window** and in the corresponding surface's context menus.

The classic browser (Classic, and the `.wal` fallback, `.wmz`, Audion and Sonique library windows) has its
own Library Window choice, `ClassicLibraryBackdropMode` (registered default Art,
`BrowserBackdropMode.classicDefaultMode`); `migrateLegacyArtworkPreference` seeds it once from the
legacy `showBrowserArtworkBackground` toggle (on → Art, off → Off), so Classic keeps its look until
Cava is picked. Its Cava covers the list area only (`BrowserBackdrop`'s
`region`), so a hosted frame's keyed-out corners stay clear. It never shows in classic Compact Mode
or in the `.wal` embedded library holder, which has no controller. Classic resolves the Compact mode
to Off.

Modern and Metal default both windows to **Cava + Art** on first use; persisted
window-specific selections still win. When those keys are absent on upgrade, the legacy
`showBrowserArtworkBackground` value seeds both: enabled maps to Cava + Art and disabled maps to
Cava. Reset All Visualization Preferences clears both new mode keys and restores Cava + Art.

Implementation rules:
- Both browser window controllers install a clear container as the window content view.
  `BrowserBackdropView` (`Windows/LibraryBrowser/BrowserBackdropView.swift`, placed by
  `BrowserBackdrop`) and the browser view are siblings in it (Modern: in both regular and Compact
  presentations), with the backdrop positioned below the browser. Do not make the backdrop a child
  of the browser; the browser's layer clipping and redraw behavior would clip or erase it.
- Size the backdrop from the content container's `bounds` (the classic view: its list `region`) on
  creation and every layout pass. Do not
  copy the browser's `frame`: an offset or partially sized browser frame can restrict Cava to one
  side of the compact window. Keep the backdrop autoresizing in width and height. Propagate the
  browser's `sharpCorners` into the backdrop layer mask whenever docking changes so both siblings
  square the same joined corners.
- When a backdrop is first selected from Off, mark the complete container subtree for display and
  layout immediately and again on the next main-run-loop turn. This transition changes the browser
  from an opaque cached surface into a translucent sibling composition; invalidating only the
  browser can leave a horizontal cached region covering the backdrop until relaunch.
- The browser remains above the backdrop and uses translucent background/panel fills while a
  backdrop is active. Text, controls, borders, and hit testing remain browser-owned and fully
  interactive. `BrowserBackdropView.hitTest` returns `nil`. Each view supplies its own
  `BrowserBackdropLook` (background, default bar colours, corner radius).
- Art and Cava + Art must use the existing legacy browser artwork renderer and its list-area
  geometry. Never add a full-window/aspect-fill artwork sibling: it duplicates the legacy image and
  changes its established size. Art creates no backdrop sibling; Cava + Art draws the one legacy
  artwork image in the browser above the Cava sibling. Current-track and selection artwork loads
  share one display generation: concurrent work may fill caches, but only the newest request may
  assign the visible `currentArtwork`.
- Cava uses `CavaPresenter(scope: .libraryWindow)` in the regular Library and
  `CavaPresenter(scope: .compactWindow)` in Compact. It draws into the backdrop's complete `bounds`.
  Both scopes default to 64 bars. Library's first-use mode is Mono. Compact's first-use mode is
  Stereo and its smoothing is Smooth (`noiseReduction = 0.80`). In backdrop Mono, mirror the
  combined spectrum center-out across both horizontal halves; a one-way frequency sweep can look
  like half the surface is unused. Start the audio consumer only while Cava is selected and the
  owning window is visible, non-miniaturized, and on-screen; stop it for Off, Art, hide, occlusion,
  and teardown.
- Backdrop Cava menus omit standalone-only Transparency and Close actions. Library and Compact
  tuning/colors use `cava.libraryWindow.*` and `cava.compactWindow.*` keys and participate in
  visualization reset independently.
- Every Compact Window visuals menu entry point must check
  `AppCapabilities.supports(.compactWindowVisualsMenu)`: the top-level Visuals submenu, compact
  surface context-menu injection, the shared menu builder, and its selection action. This is a UI
  visibility seam only; backdrop rendering and persisted mode resolution remain independent.

## List, Flow and Tiles (Library browser, all skin families)

Three icon buttons in the source bar, before refresh (**F5** in Classic, a boxed refresh icon
drawn from `LibraryBarIcon.refresh` in the modern browser), switch how the browser shows its rows:
**List**, **Flow** (a 3D Cover Flow carousel) and **Tiles** (a grid of art tiles). Flow and Tiles
are visual lenses over the browser's current `displayItems`, not separate queries. The mode is
`LibraryViewMode`, persisted under the `LibraryBrowserViewMode` default, shared by both browsers and
kept across tab switches and relaunches. The buttons show only while the list has art rows at its
root (`list.lens.hasItems`); over a list without any (Radio, playlists) the browser draws its list
whatever the mode, and the art view hides.

The shared art views live in `Windows/LibraryArt/`, beside neither browser: both use them equally.

The source bar has no separate item-count field: `withItemCount(_:)` appends the count to the
library name (server sources) or the source name (Local, Radio, YouTube) — "Music (1110 items)".
`LibraryBrowserModel.sourceBarContent` (`SourceBarContent`: built-in source, configured server, or
unconfigured prompt) is the one switch over the source; the draw and the natural-width measure both
read it. A server's library field grows from its minimum (`minLibraryFieldWidth` 80 pt modern,
`minLibraryFieldChars` 10 classic) to the free space before the right-side buttons, and scrolls when
even that is short. The scroll lives in `LibraryBrowserCoordinator` (`serverName` / `libraryName`,
each a `Marquee`): the draw calls `showNames` (a changed name scrolls from its start), draws each
name at its `offset`, and reports how far each travels before it wraps through `namesDrawn` (0 when
it fits), which starts the tick on overflow; the tick only advances offsets and stops when nothing
overflows.

**`LibraryBrowserCoordinator`** (`Windows/LibraryBrowser/LibraryBrowserCoordinator.swift`) is the
non-drawing half both views share. It takes the model's `onChange` and passes each change to
`LibraryBrowserList` and the view (`Host.redraw`, `updateHistory`, `visibilityChanged`); follows
minimize, occlusion, the docked-group highlight (`isHighlighted`), the library scan and row
thumbnail loads; routes clicks on the server bar's buttons, the tabs, Sort and the search bar
(`mouseDown`, before `list.mouseDown`) and file drops; steps the loading, row and scan spinners
(`spinnerStep`, which the painter draws at); and tears the model, actions and list down. Each view
draws the controls and records where in `coordinator.rects`. A click on the server bar that hits
none of its controls returns false, and both views' `hitTestTitleBar` take it as a window drag (an
embedded Classic browser: its embedded drag). An unconfigured server source's prompt is a control
of its own (`rects.prompt`): before Plex sign-in it opens the link sheet, otherwise the Source menu. **Each band resets its own rects as it draws**
(`beginServerBar`, the tab bar's `rects.tabs.removeAll`), never the whole set at the top of `draw`:
both views have a fast path that redraws the server bar alone on every marquee tick, and a full
reset there wipes the tab and Sort rects. What the list area shows comes from
`LibraryBrowserModel.listState` (not linked, loading, error, rows), and an empty list's text from
`emptyMessage(enterKey:)`.

**Model changes.** `loadState` (`idle`, `loading`, `failed`) is one value, set whole — never an
"is loading" and an error set one after the other; a load that ends without its own error calls
`endLoading()`, which leaves a failure reported meanwhile in place. It emits `.listState` only when it
changes, and the Plex link state emits `.listState` too. A `browseMode` change clears the selection
and the list scrolls to the top on `.browseMode`; `rowsReplaced()` is only for a new list on the same
tab (re-clicking a tab, a refresh, a library pick, a search starting). `.rebuilt` fires after a
rebuild.

**Server sources.** Subsonic, Jellyfin and Emby load, list, search, expand and offer radio through
one implementation, `LibraryBrowserModel+Servers.swift` (expand: `fetchServer…` in
`LibraryBrowserModel+Expand`), written over the protocols in `LibraryBrowserServer.swift`:
`MusicServerBrowsing` (the three managers) and `VideoServerBrowsing` (Jellyfin and Emby, adding
Movies and TV), with `Browsable…` protocols on each model type naming the row it becomes
(`itemType`) and its expansion kind. `currentServerManager` maps the source to its manager; the model
dispatches through it rather than switching per server. A server's differences are protocol
members, not branches: Subsonic's index-letter name sort (`sortIndexLetter`) and playlist dates
(`addedDate`), Jellyfin's background album fetch after Artists (`warmsAlbumsAfterArtists`). A new
server-specific behaviour joins as such a member. Picking a server library or music folder only
calls the manager; the model reloads on the manager's notification.

**`LibraryArtLens`** (`Windows/LibraryArt/LibraryArtLens.swift`) owns the mode, the art view
standing in for the list, and the tree navigation. `LibraryBrowserList` makes the one lens per
browser (`list.lens`) and fills its `LibraryArtLens.Host` from the model, actions and art: the rows,
search state, selection, blocked state (loading, error, Plex not linked), the `LibraryArtItem` for a
row (`LibraryBrowserArt.artItem(for:)`), expand, play (`actions.activate`), the row's context menu
(select it, then `actions.contextMenu(for:)` — every art view's right-click goes there), album info
(`actions.playable(for:)` → `LibraryAlbumInfo`) and next page. Only the style comes from the view
(`LibraryBrowserList.Host.artStyle`).
Rows conform to `LibraryArtRow` (`isArtItem`, `isAlbumItem`, `isVideoContainer` from the item type).
`LibraryBrowserList.modelDidChange` calls `rowsDidChange()` on a row change, `resetNavigation()` on a
tab or source change, and `updateVisibility()` when loading state changes. The view's own touch points: `restyle()` wherever the browser
recolours its other embedded views (skin change, and in the classic browser a pushed or re-resolved
`.wal`/`.wmz` palette — the art view takes its colours only when made, so a family switch left
tiles in the old skin's colours), `frame` from the
embedded content rect, `isCovered` while the compact window shows its playlist (the art view is a
subview above the see-through queue, #1285), `teardown()` in `prepareForUITeardown`, `isPresenting`
in the draw path (draw nothing over the list area so a Cava backdrop shows through; classic fills its
list background), and `mode` from the buttons. The lens hands keyboard focus to the art view on a mode change, and from
the old view to the new one when it swaps them (an album opening, Back out of it) — read before the
old view is removed, since removing the first responder hands focus to the window.

The **alphabet index stays beside Flow and Tiles**: the art view's `frame` is the list area less the
alphabet strip (mode-independent, since the lens reuses `frame` on every mode change), the art
branch of the draw path still draws the index, and `LibraryBrowserList.headerColumns()` drops the
column header while `isPresenting`, so the index runs full height. A letter goes to
`lens.jump(to:)` — the first row of the level shown with that sort letter — before
`scrollToLetter`'s list path; only at the root does an unmatched letter fall through to a local
library's letter-offset paging (inside a container that would rebuild the rows out from under the focus).

- **Tree navigation**: a focus **stack** of the containers drilled into. `isArtItem` covers
  artists, albums, folders, tracks, movies, shows, seasons and episodes across every supported
  source, and YouTube channels and videos (`youtube-source` § *Cards*). Activating a **track**, **movie** or
  **episode** plays it; any container (`hasChildren`)
  drills in — an **album** into its own screen (below) — the lens expands the row (guarded by `isExpanded`, since
  `toggleExpand` toggles) and pushes its id; the visible level is the container's direct children
  (`indentLevel == parentLevel+1`), so TV follows show → season → episode. A synthetic **‹ Back**
  item at index 0 pops. Re-centring: `centerFirstChild` on drill-in, `pendingCenterId` on Back and on
  a Flow ↔ Tiles switch (which keeps the level and the item) — both retained across rebuilds because
  children may load asynchronously. Search results drill only into albums and video containers. Switching on
  from List with an expanded, selected container opens inside it (`seedFocusFromSelection`).
- **Rebuilds are coalesced.** `rowsDidChange()` schedules one `DispatchQueue.main.async` rebuild:
  `buildArtistItems` and peers mutate `displayItems` many times per reload, and a synchronous
  rebuild per mutation beachballs.
- Root eligibility matches what the view can show: normal modes use art rows at level 0, Search
  uses level-1 rows beneath its synthetic category headers. Local Artists/Albums are paginated: the
  view's `onApproachingEnd` reaches `Host.loadNextPage` only at the root level.
- Art comes from the per-source loaders, `LibraryBrowserArt.itemArtwork(for:)`; Plex, Jellyfin and Emby
  video items use their native posters, local video items embedded art from the file (shows and
  seasons use their first episode). Local track/album resolution (`MediaLibraryStore` lookups)
  happens **inside** the async loader via `Task.detached`, never in the item-mapping pass.

**Both views** conform to `LibraryArtView` (`setItems`, `setCenterIndex`, `centerIndex`,
`onActivate`, `onApproachingEnd`, `style: LibraryArtStyle`) and take `LibraryArtItem`s — title,
subtitle, the browser's in-memory full-size art (`cachedArtwork`), and the row's
`LibraryRowThumbnails.Source` (`art`).

**`CoverFlowView`** (Flow):
- A layer-backed `NSView` with a `containerLayer` whose `sublayerTransform` applies perspective
  (`m34 ≈ -1/900`). The view's own layer sets `masksToBounds`: the stacked side covers are laid
  out past its width, and unclipped they drew over the host window's borders in every skin family
  (W261). Each cover is a `CoverLayer` (a `CALayer` with the artwork as `contents`, a
  gradient-masked flipped reflection sublayer). **Never** render
  placeholders with `NSImage.lockFocus` — that bitmap path was a main-thread hang; use the layer's
  `backgroundColor`. The Back cover uses one cheap `CATextLayer`.
- Full-size art: `cachedArtwork()`, else `art.load()`. Cover size is keyed to the view **height**
  (minus a reserved bottom label band); a wider window shows **more** covers (`virtualRadius` grows
  with width, capped by `maxRadius`), not bigger ones. An item with a wide `artAspect` (a YouTube video) gets a
  cover of that shape, its art fitted whole (`LibraryArtItem.artGravity`, never cropped), and the covers
  spread by the level's widest. Classic passes
  `flowLabelPlacement: .belowCenteredCover` so its freely stretchable, taller window keeps the title
  attached to the artwork rather than stranded at the bottom edge.
- Interaction: continuous 1:1 scroll snapped to the nearest cover on release, using the dominant
  horizontal/vertical axis so trackpads and ordinary mouse wheels both work, with a `maxLead` cap so
  a momentum fling can't outrun artwork loads; Left/Right arrows; click a side cover to centre it,
  click the centred cover to activate it. Artwork loads are throttled to covers near centre,
  ordered centre-out, and each index loads **at most once** (`attemptedIndices`).

**`ArtAlbumView`** (an open album, `Windows/LibraryArt/ArtAlbumView.swift`): whenever the
top of the focus stack is an album the lens shows this instead of the mode's view, and Back returns
to it. It is a flipped, `draw(_:)`-based view that sets `clipsToBounds` (off by default since
macOS 14; without it the scrolled header drew over the source bar and tabs): ‹ Back, the cover (memory preview, else
`previewImage`), title, a detail line it builds from the opener the lens hands it (the opener's
title — the artist — · the album's own subtitle, its year · track count), the facts line and
**▶ Play** (plays the album), the description cut to three lines with **More** / **Less** (measured
once per text and width — text layout per track row was the cost), then the tracks (number, title,
duration). Item 0 is always ‹ Back (an album is only ever drilled into) and the rest are the tracks,
so it is driven like the other views: click selects,
double-click or Return plays **that track alone**, right-click shows the track's row menu and on the
cover or title the album's, Esc goes back. The backdrop is the opener's (the artist's) full-size
art, aspect-filled behind the scrolling content at 14 % — stronger washed out Classic's dimmed text
on light skins.

**`LibraryAlbumInfo`** (`Windows/LibraryArt/LibraryAlbumInfo.swift`) is built once from `LibraryPlayable`, so neither
browser has a per-source switch for it: Plex gives genre, label (`studio`), release date, length and
`summary` from the album list; local albums genre and length from their tracks; Subsonic genre and
length; Jellyfin and Emby genre and length, with the description fetched on open
(`fetchOverview(itemId:)`, the single-item endpoint — the album list requests leave `Overview` out,
and asking for it there would pull every description during preload).

**Missing art** (#1263): Flow, Tiles and the album screen draw `MissingArtPlaceholder.image` until art loads
or when there is none, a CD (`MissingArtDisc`, drawn once in code) or the image chosen in **Libraries ▸
Missing Album Art** (a `PictureOverrides` picture). It is one shared `CGImage`, never drawn per cover.
`LibraryArtLens` restyles the open views on `didChangeNotification`. The ‹ Back cover keeps the solid
`placeholderFill`.

**`ArtTileGridView`** (Tiles, `Windows/LibraryArt/ArtTileGridView.swift`):
- Tiles at most 120 pt wide (columns round up against `maxTileSide`, so a narrower window never
  gets wider tiles; a level of 16:9 YouTube videos allows them 16:9 as wide), sharing a row's width
  evenly, with title and subtitle under each. Square, or 2:3 posters or 16:9 videos when every item on
  the level is one (`LibraryArtItem.artAspect`, set from `ItemType.artAspect`: movies, shows and seasons
  are posters, YouTube videos are 16:9; episodes carry a landscape still and stay square). A mixed level
  (search results) stays square, with wide art fitted whole inside its tile. Layer-backed and
  virtualised: only on-screen rows have `TileLayer`s; the view scrolls itself
  (no scroller). Click selects (`centerIndex` is the selection), double-click or Return activates,
  arrows move by one or by a row.
- Art is the 400 px **preview** rendition from `LibraryRowThumbnails` (below), so tiles share loads,
  the 4-at-once queue and the disk cache with the list's row thumbnails: a new tile takes the
  memory preview (`cachedPreview`) or the browser's `cachedArtwork` synchronously; otherwise each
  layout pass requests the visible tiles (then a row either side) and redraws on
  `didLoadNotification`, reading a loaded preview back with `previewImage(for:)` once
  `hasLoaded(_:)` says both renditions are stored; the rest wait in the queue.

## Library browser list layout (both browsers)

`ModernLibraryBrowserView` and `ClassicLibraryBrowserView` each work out the list's geometry in one place,
`listLayout()`, returning a `LibraryBrowserListLayout` (`Windows/LibraryBrowser/LibraryBrowserList.swift`):
`area` (below the tab and search bars, full inner width; the loading, error and art views fill it),
`header` (the column-header rect and its columns, `nil` when the list has no columns), `rows`
(under the header, left of the scrollbar and alphabet index), `alphabet`, and `banner` (the
offline-volume banner under `area`, `nil` when no watch folder is offline). Both views build it with
`LibraryBrowserListLayout(content:bannerHeight:…)`, which splits everything under the tab and search
bars the same way for both; a view passes only its metrics and coordinate flip. `LibraryBrowserList`
reads it for scrolling, clicks, the header and the menus, in the layout's own coordinates
(`isFlipped`). Drawing, every hit test, every column-width calculation and every
scroll range read it; a site that needs the columns or the group their widths are keyed by takes
`header.columns` / `header.group`, never a second `currentColumnGroup()` call.
Never rebuild "tab bar, then search bar, then header" at a call site: PR #480 was a header reserved
on one condition when drawn and another when hit-tested, so every click landed one row up.

- **Coordinates:** classic is skin space (top-left origin, `bounds.size`); modern is view
  space (bottom-left). `listTopY` is the bottom of the tab bar, or of the search bar in search mode.
  A classic dirty rect goes through `convertFromSkinCoordinates`, which knows about Hide Title Bars.
- **Scroll ranges use `rows.height`.** The header and the offline-volume banner are not visible
  list height; counting them hid the last row (M8).
- **The header band matches at any x** (`isInHeaderBand`), so a right-click above the alphabet
  index opens the column menu, in both browsers.
- The modern alphabet index stops under the header; the classic one spans `area`'s full height
  (`alphabetBesideHeader`). Where it stops short, `headerGap` is filled as header.

**One painter draws the list for both views.** `LibraryBrowserListPainter`
(`Windows/LibraryBrowser/LibraryBrowserListPainter.swift`) draws the header, rows (column cells and
plain title lines, spinners, thumbnails, star ratings) and alphabet index; a view makes one per draw
with a `Style` of its skin's fonts and colours and calls `drawList()` (or `drawAlphabet()` behind Flow
/ Tiles). What goes where — insets, centred radio columns, the ★/☆ colouring, the disclosure
triangle — is decided there once; never add a row-drawing rule to one view. In a flipped layout
(classic) the painter draws text, thumbnails and spinners inside `upright(about:)`, a counter-flip
about the band's own centre, so every y in it reads as if y ran up. Classic's non-Retina fills and
point-snapping are `Style` fields (`rowFill`, `listFill`, `snapsRowsToPoints`), and the modern
skins' full-alpha text is `textIgnoresContentAlpha`. The tab bars share
`LibraryBrowseMode.fitTabWidths` and `slotLabels`. The active tab is `model.browseMode`, and the
strip a source shows is `model.tabs` (`LibraryBrowseMode.tabs(local:)`); `widestTabs` is only for sizing.

**One header, every row under it (M19).** The list has one column header, Finder-style:
- `currentColumnGroup()` → `LibraryColumnVisibility.headerGroup`: the most detailed music group
  anywhere in `displayItems` (track, then album, then artist). Expanding an artist brings up album
  columns; expanding an album brings up track columns. A row left expanded off screen, or in
  another tab (expansion state is shared across tabs), counts too.
- Every artist, album and track row draws **the header's columns** and keys their widths by
  `header.group` (`rowColumns(for:header:)`), filling each by `columnValue(for:)`, keyed by column id. So an artist under album
  headings shows its genre under Genre and nothing under Year. Never draw a row's own group's
  columns under another group's header: that put an artist's album count under "Genre".
  Radio and YouTube video rows keep their own fixed columns (`rowColumns`' other two arms).
- A child row indents **inside its Title cell only** (the painter's `drawCells`); every other cell
  sits at the header's x. Shifting the whole row by the indent misaligned every cell once the
  columns overflowed into horizontal scroll. A hit test over a row's cells (the radio rating)
  uses the same unindented positions.
- The column menu (`LibraryBrowserActions.columnMenu`) lists only the header's group, so every box
  ticked is on screen. YouTube's and radio's columns are fixed: their header has no column menu
  (`configurableColumnGroup` is nil).

## Library row thumbnails (Library browser, all skin families)

Every library list row that can carry art draws it as a small circle before its title; hovering
the circle shows the art large, in its own shape, beside the row. Shared code lives in
`Utilities/` and `Windows/LibraryBrowser/`; each browser view (`ModernLibraryBrowserView`,
`ClassicLibraryBrowserView`) only draws.

**Per browser** — the touch points, mirrored in both views:
- `LibraryBrowserArt.rowThumbnailSource(for:)` (shared) maps a display item to a `LibraryRowThumbnails.Source` (a cache key
  plus an async loader), or nil for rows that never carry art (headers, playlists).
  It reuses `itemArtwork(for:)` — the Flow / Tiles loaders above — for artists, albums, tracks
  and video items, and adds YouTube channels and videos, radio station icons and local playlist
  tracks. Local albums and artists have no cache key there, so they key on `item:<id>`.
- A `LibraryRowThumbnailTracker` (`rowThumbnails`), handed to the painter: `beginPass(placeholder:)`
  at the top of `drawList`, `draw(...)` at each thumbnail, `hover(at:toScreen:)` from `mouseMoved` (only
  while the mouse is over the list). A row's art goes in its **Art**
  column when it has one (YouTube videos), otherwise before the title. Every circle gets the
  placeholder until its art loads or when there is none, so titles never shift. In the classic
  browser the painter draws inside its counter-flip; a rect centred on the row is the same in its skin
  coordinates, and `convertFromSkinCoordinates` maps it back for the preview's screen anchor.
- After the row loop, `rowThumbnails.endPass(visible:count:source:)` loads the rows just drawn, then
  the rows around them.

**`LibraryRowThumbnails`** (the shared cache):
- One load makes both `Renditions`: a 64 px square thumbnail and a preview of at most 400 px in the
  art's own aspect (never upscaled, flattened onto black). Memory holds 2000 thumbnails and 64 MB
  of previews; `RowThumbnailDiskCache` holds both on disk.
- Thumbnails live in `RecentThumbnails`, which drops the least recently drawn tenth when full — **not
  an `NSCache`**. Under system memory pressure `NSCache` emptied between list passes; every pass then
  reloaded the rows on screen, whose arrival redrew the list, which found them evicted again — the
  row icons flickered many times a second at ~130 % CPU. Previews (~600 KB each) stay in `NSCache`:
  nothing redraws when one is evicted.
- Load order: at most 4 at once; rows on screen first, newest request first (a scroll's landing
  rows beat the ones it passed); `preload` queues two screens either side of the visible rows,
  nearest first (`preloadOrder`), behind them. The queue keeps the 300 newest. A key whose load
  fails is not retried this session, unless its source has `retriesOnLibraryChange` (folder rows; `local-library`
  § *Local Artwork*). `didLoadNotification` is coalesced to one post per run-loop
  pass, and both browsers redraw on it.
- The preview resolves memory → disk → the row's own load moved to the front.

**`RowThumbnailDiskCache`** — `~/Library/Caches/NullPlayer/RowThumbnails`, `<sha256(key)>.png`
(thumbnail) and `.jpg` (preview); both must exist for a hit. Entries older than 30 days are misses,
which is how changed server art or retagged files are picked up — until then the cache does not
know the art changed. Pruned at launch to 200 MB once over 300 MB, oldest first. Missing art is
not written, so a server that was briefly down never leaves blank circles behind. To force a
refetch while debugging, delete the folder.

**`RowThumbnailPreview`** — a borderless, non-activating, mouse-transparent panel at
`.popUpMenu` level, 200 pt on its longer side, right of the hovered circle (left when the screen
runs out). It hides itself: a local event monitor installed while it is up catches any click,
scroll or key press, and window close / resign-key / miniaturize notifications cover a browser
that disappears under it. A browser therefore only shows it on hover and hides it on
`mouseExited` — do not add hide calls to other event handlers.

## Window Docking

Complex snapping logic in `WindowManager`:
- Multi-monitor: Screen edge snapping is skipped if it would cause docked windows to end up on different screens
- `Snap to Default` centers main window on its current screen (not always the primary display); measures against `visibleFrame` and top-anchors a stack too tall to fit. One press recovers everything and a second is a no-op — see **Off-Screen Window Recovery**
- Coordinated minimize: uses `addChildWindow`/`removeChildWindow` in `windowWillMiniaturize`/`windowDidDeminiaturize` to temporarily make docked windows children of the main window so they animate into the dock together. Child relationships are removed on restore.
- **Minimize All** (`miniaturizeAllManagedWindows`, Windows menu and the classic minimize button) sends every window *not* docked to the main window first, then the main window, which carries its docked group. The order matters: a `miniaturize` sent while the main window's animation runs is dropped, so an undocked window used to stay on screen. It also inserts `.miniaturizable` first, because AppKit ignores `miniaturize` without it and Sonos Rooms and Original's auxiliary windows are `[.borderless]` only. The windows it sent on their own are recorded, and `restoreMinimizeAllCompanions` brings them back when the main window is restored (called from `detachDockedWindowsAfterDeminiaturize`, and from the `.wal` main controller's `windowDidDeminiaturize`); one restored first from its own Dock tile is skipped. Two traps it guards: while the sequence runs, `bringAllWindowsToFront` is a no-op (`isMinimizingAll`) — each window leaving hands key to another, and its raise `orderFront`s a window still waiting to minimize, which cancels that minimize; and the restore only counts once the main window's `didMiniaturize` has arrived, because the Dock posts a spurious `didDeminiaturize` for it mid-sequence.
- **Center stack collapse**: `slideUpWindowsBelow(closingFrame:)` in `WindowManager` slides docked windows up when a stack window is hidden. Called from `toggleEqualizer/Playlist/Spectrum/Waveform` — capture the frame BEFORE `orderOut`, then call it. Uses BFS over `dockThreshold`-adjacent windows (by vertical gap + horizontal overlap). Must set `isSnappingWindow = true` during moves to prevent the docking feedback loop.

### Hold-Duration Drag Model

Dragging a docked window uses a time-based mode determined at the first `mouseDragged` event:

| Hold duration | Drag mode | Behaviour |
|---|---|---|
| < 400 ms (`holdThreshold`) | `.separate` | Dragged window detaches; peers stay connected to each other |
| ≥ 400 ms | `.group` | All connected windows move together |

Implementation details:
- `DragMode` enum: `.pending` (not yet decided) / `.separate` / `.group`
- Hold timing can be primed at `mouseDown` (`windowWillPrimeDragging`) before actual drag start for lazy-drag views (for example HT-on library browser)
- Mode resolves on first `windowWillMove` via `determineDragMode(holdStart:currentTime:threshold:isWindowLayoutLocked:)` (pure static, unit-tested)
- If `isWindowLayoutLocked == true`, drag mode is forced to `.group` regardless of hold duration
- Separate mode: peers are restored to their pre-drag origins before the dock is broken. A peer
  that is the dragged window's child window is **still carried** by AppKit in this mode, so it stays
  in `dockedWindowsToMove`; only the others leave. `updateDockedChildWindows` makes every window
  docked to the player the player's child, so a quick drag of the player moves the whole group, and
  snapping and the group's screen guards (screen-separation check, top clamp) still count it. When
  separate mode emptied the set, the player snapped to its own docked playlist: it moved only after
  the pointer passed the 15 pt `snapThreshold`, in ~16 pt jumps about every 40 ms. That was measured
  at 38 ms in Classic and 40 ms in `.wal`, and is 8.5–9.5 ms in every mode since (2026-10-02).
  `applySnapping` also skips a `.wal` window's script-glued partner (`gluedPartner(of:)`); see
  `winamp-modern-skin-guide/reference/scripting.md`.
- Group mode: connected windows move using stored offsets from drag start to prevent drift; child windows of the dragging window are skipped (AppKit moves them automatically); group top is clamped so no window goes off-screen
- Mid-drag window close: `NSWindow.willCloseNotification` observer cleans up hold state and clears highlights
- Mid-flight drag (AppKit-initiated, no prior `mouseDown`): always `.group` mode (override)
- Programmatic moves are filtered by `shouldTreatMoveAsDrag(...)` so startup restore/snapping does not arm drag state or post false highlights
- **Connected window highlight**: at `mouseDown`, all peer windows receive a `white @ 15% opacity` overlay via `connectedWindowHighlightDidChange` notification. Cleared when drag ends or `.separate` mode is resolved. All 10 dockable views (5 classic + 5 modern) observe this notification.
- `isMovingDockedWindows` flag prevents re-entrant `windowWillMove` calls while peers are being repositioned

## Off-Screen Window Recovery

`Sources/NullPlayer/App/WindowPlacement.swift` is the **single definition of "on screen"** for the
whole app. Pure statics over `NSRect` (no `NSWindow`, no `NSScreen` lookup), so the rule is
unit-testable and every caller provably applies the same one. Do not re-derive it locally.

The rule it encodes: **overlapping windows are preferable to hidden ones.** A window on top of
another is a nuisance the user fixes with one drag; a window with no title bar on screen is
ungrabbable and the app is unusable for anyone who does not know Snap To Default exists. Every
placement path defers to this ranking.

| Function | Contract |
|---|---|
| `isReachable(_:screens:)` | The window's **top-left corner** is on some screen. Top edge inclusive (`maxY == screen.maxY` is where every oversized rescue lands); bottom edge exclusive |
| `hostScreen(for:screens:)` | Largest intersection → nearest by centre distance → first screen |
| `rescued(_:into:)` | Moves, **never resizes**. Larger than the screen on an axis → that axis aligns to the visible top-left |
| `groupOffset(union:into:)` | One offset for a whole docked cluster, preserving every relative position |

**Reachability is the top-left corner, not the whole frame.** That corner carries the title bar and
drag area in every family, and the definition deliberately leaves the classic habit of parking a
window mostly past the bottom or right edge intact — that window is *placed*, not stranded, and a
sweep that yanked it back would be the bug.

**Never resize to recover.** A classic sub-window's size is pinned by `applyDoubleSize`
(`minSize == maxSize`) and a `.wal` window's size *is* the skin. `WindowManager.recenteredPlayerFrame`
is the one exception and already shrinks correctly.

**Clusters move as a unit.** Per-window clamping is what destroys docking: two windows flush against
each other, clamped independently against the same edge, come back overlapping instead of touching.
Rescue paths compute one `groupOffset` from the cluster's union, then rescue individually only what
that offset could not save (a cluster larger than the display).

### The safety net

`WindowManager.ensureAllWindowsOnScreen()` walks `allWindows()`, moves each stranded window with its
`findDockedWindows(to:)` cluster, guards with `isSnappingWindow = true`, ends with
`postLayoutChangeNotification()`, and skips miniaturized windows and full-screen ProjectM. Call
sites:

- end of the `+0.1s` block in `AppStateManager.applySettingsState` (after `completion?()`,
  so the `.wal` arrangement has already run)
- `NSApplication.didChangeScreenParametersNotification`, **debounced** onto the next runloop pass —
  macOS posts it repeatedly while a display reconfigures and the frames are not settled until it stops
- end of `applyUIScaleLevelChangeIfNeeded`
- after a `.wal` skin load in `ContextMenuBuilder` (three sites)
- after a `.wmz` skin load, at the end of `WMPMainWindowController.reloadSelectedSkin`'s load task —
  **one** site rather than three, because all three WMP menu entry points funnel through that async
  task and a `ContextMenuBuilder` call would fire before the load finished

**This sweep runs in every family** (#431). Until then it was gated to the foreign-skin families
because B56 showed a screen clamp moving Classic's deliberately parked windows. What keeps the sweep
safe in Classic and Original is that it only starts from a window that fails
`WindowPlacement.isReachable` (its top-left corner is off every screen). A window parked mostly
past the bottom or right edge passes that check and is never touched. Any new recovery path must
keep that corner check, and **never** measure the whole rect to decide whether to move. That was
the `force` restore path's defect: a Dock resize was enough to shift a layout in which every window
was reachable.

`appliesWinampModernPlacement` still gates the `.wal` *arrangement* (the generated tiling). It is
not a recovery gate.

**A child glued over its parent is skipped; a child docked beside it is not.** The hosted video
output is glued over a skin's `<VIDEO>` box with `addChildWindow` in both `.wal` and `.wmz`, and
rescuing it alone would displace it off the box. `updateDockedChildWindows` also makes every window
docked to the player a child of it, which in Classic is the whole stack. Skipping those left a
stranded docked playlist where it was (#431). So a child is skipped only when it is not docked to its
parent. And because AppKit carries a child with its parent, the cluster offset is applied only to
members whose parent is not in the cluster: moving both moves the child twice.

The rule itself — reachable means the top-left corner is on some screen — is mode-independent, and
`App/WindowPlacement.swift` is its single definition in every family. Verify a change to it
separately in each.

### Restore

Restore corrects a session only when some saved frame fails `isReachable`. There used to be a
`force` path, keyed on the saved screen's `visibleFrame` no longer matching any current one exactly.
A Dock resize alone tripped it, and it moved sessions whose windows were all reachable. It was
removed in #431: a screen that is genuinely gone already leaves its frames unreachable.

`correctedRestoredFrames` sees the main frame and every sub-frame **together** (they were decoded up
front at the `applySettingsState` seam for exactly this reason) so one offset can bring the
whole docked session back.

The correction runs in every family and the function stays pure and directly testable. **Whatever it returns for `main` is what the player must actually be
restored to** — `restoreWindowFrames` computed the correction, used it for every other window, and
handed the WMP controller the raw saved rect, which measured G2 and then discarded it for the one
window a `.wmz` session always has.

**And nothing downstream may re-derive the rule.** `.wmz` carried a private one —
`WMPWindowRestorePolicy.safeFrame`, an 80pt strip and a 24pt bottom margin, picking its screen by
first intersection — that ran on the corrected frame and clamped it again per window, which is the
clamping `groupOffset` exists to prevent. It was deleted with W217 G1 (2026-09-20). The lesson
generalises past the gate: it validated the *saved* rectangle, and in `.wmz` the size that lands is
the skin's, so it was enforcing a rule on a rectangle that did not survive the next statement. A
restore path's job is to hand on the corrected top-left; the sweep that runs once the window is at
its final size is what checks the result.

### Winamp Modern tiler

`WinampModernTiler.nextSlot` clamps its slot back onto the region on both axes. This **reverses** the
original design, which let columns march right rather than overlap. For a skin wider than half the
display (EPS, Big Bento, cPro-Bento) column 2 began past `region.maxX`, so every window after the
first column was placed entirely off screen. The clamp is the last resort, though (B153): a clamped
slot that would land on a placed window goes to the columns left of the player first, and only
when neither side fits does it take whichever clamp overlaps less. `tiledOrigin` correspondingly never returns `nil` for
want of a free slot — it returns the last slot rescued onto the region, because both call sites read
`nil` as "leave it where it is" and where it is was the problem.

**Regression risk:** Itemskin (B69) overlays a script-positioned *pinned* frame window exactly on each
component window. Pinned moves bypass the clamp by design, so tiler changes can separate the pair —
test Itemskin explicitly. The sweep carries each recorded frame with its window (B156); test Ebonite
too, whose script also carries its frames itself.

## Activity notifications

Background-work progress (a rip, an EQ Cast render or cache delete) shows in `App/ActivityCenter.swift`:
one borderless, non-activating floating panel at the top-right of the visible frame of the screen
holding the main window, 16pt inset — the same for every skin family, because `.wal`, `.wmz`,
Audion and Sonique players are arbitrary shapes a bar inside the player cannot fit. Native look
(`NSVisualEffectView` `.hudWindow`, built by `App/HUDPanel.swift` (shared with the skin loader) and rounded by its mask, never
`layer.cornerRadius`), a faded app icon on the left, a "NullPlayer" header, and one spinner row per job.

- `ActivityCenter.shared.show(id:message:)` adds a row, or updates that id's label in place;
  `hide(id:)` removes it, and the panel orders out when the last row goes. Headless is a no-op here.
- Ids: `rip-<uuid>` (one per rip), `eqcast-render`, `eqcast-delete`.
- The header chevron collapses the rows to "NullPlayer — N running"; the state persists in
  `activityCenterCollapsed`. The panel takes clicks for that, but never activates the app.

NSAlerts (rip complete/failed) are not routed here.

## Related Documentation

- **non-retina-fixes skill** - Fixes for rendering artifacts on 1x displays (blue lines, tile seams, text shimmering)

## External References

- [Winamp Skin Archive](https://skins.webamp.org/) - Community skin downloads
