---
name: non-retina-fixes
description: Non-Retina display artifact fixes, blue line issues, tile seams in Classic window frames on any display, and targeted redraw optimizations. Use when debugging rendering issues on 1x displays or working on skin rendering code.
---

# Non-Retina Display Fixes

This guide details fixes for rendering artifacts on non-Retina (1x) displays.

## Overview

Three main issues were identified on non-Retina displays:
1. **Blue line artifacts** - Blue-tinted pixels became visible as harsh lines
2. **Lines under titles** - Horizontal lines below window titles
3. **Tile seam artifacts** - Visible lines at sprite tile boundaries

## Root Causes

### Blue Line Artifacts

The default Winamp skin contains many subtle blue-tinted pixels. On Retina (2x) displays, these blend smoothly. On non-Retina displays, they become visible due to:
- Lower pixel density (1x vs 2x)
- Less effective anti-aliasing
- Sub-pixel rendering differences

### Lines Under Titles

Caused by code that disabled anti-aliasing on non-Retina displays (`context.setShouldAntialias(false)`), creating hard edges at sprite boundaries.

### Tile Seam Artifacts

Visible lines at tile boundaries occurred because:
- Sprite tiles drawn edge-to-edge meet inside a device pixel at a fractional scale, on 1x and 2x displays alike
- Anti-aliasing blends each edge with what is behind it, not with its neighbour (see § 3)

## Working Solutions

### 1. Rounded Coordinates for Text/Scroll

Round pixel coordinates to integers on non-Retina displays to prevent sub-pixel positioning artifacts.

**Implementation**:
```swift
let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
let roundedScrollOffset = backingScale < 1.5 ? round(scrollOffset) : scrollOffset
```

**Why it works**: Prevents text "shimmering" during scroll.

### 2. NSImage-Based Title Bar Rendering

Use NSImage-based sprite drawing instead of CGImage with `interpolationQuality = .none`.

**Solution**:
```swift
// Before (caused horizontal lines):
drawSprite(from: cgImage, sourceRect: leftCorner,
          destRect: NSRect(...), in: context)

// After (matches working windows - no lines; a frame piece goes through drawFrameSprite, see § 3):
drawFrameSprite(from: pleditImage, sourceRect: leftCorner,
                to: NSRect(...), in: context)
```

**Why it works**: NSImage-based drawing uses default interpolation which blends pixel edges smoothly.

### 3. Tile Seams in Window Frames (every display)

**Problem**: Thin lines where the pieces of a Classic window frame meet (#1305). The playlist and the
compact player are drawn at a scale, `Skin.scaleFactor` (1.25) × UI Size for the playlist, so a 25px tile is 31.25
device pixels wide at 1x and 62.5 at 2x. (The library, visualizations, analyzer and the windows that share its chrome
draw their frame unscaled, but with the same code.) Two pieces that
meet inside a device pixel each cover part of it, and what is behind them shows through. It is not a 1x problem: at
2x only some sizes are free of it, 200% for one.

**Solution**: `SkinRenderer+Frame.swift`. `drawFrameSprite` puts each edge of a piece on the nearest device pixel of
the context it draws into (`pixelAligned`), so pieces that share an edge still share it. `drawFrameRow` does the same
for a row of tiles. Draw every piece of a frame that touches another piece with these, corners and title included, and pass
a plain fill through `pixelAligned`.

- Align to **device** pixels, not to whole skin pixels: a whole skin pixel is still a fraction of a device pixel.
- Don't branch on `NSScreen.main?.backingScaleFactor`. That is the main screen, not the one the window is on, and the
  context already knows its own scale.
- Don't cover a seam with a fill behind it, a 1px overlap or a wider corner. Those were the earlier fix, for 1x only;
  they left the seams at 2x and cut a column off every tile.

- The frame is laid out on one display's pixels. A view with `layerContentsRedrawPolicy = .onSetNeedsDisplay`, as the
  playlist, sets `needsDisplay` itself when the window's backing changes.

Covered by `ClassicFrameSeamTests`: a skin of one colour, so any other colour in the frame is a seam, at every UI Size
at 1x and 2x.

### 4. Targeted Redraw for Visualizer Animation

**Problem**: Album Art Visualizer running at 60fps caused title bar/menu items to shimmer on non-Retina displays when marking entire view for redraw.

**Solution**: Use `setNeedsDisplay(rect)` to only redraw the visualization content area.

**Implementation** in `ClassicLibraryBrowserView.swift`:

```swift
// In the visualizer timer callback:

// Only redraw the visualization content area, not the entire view
let contentY = self.Layout.titleBarHeight + self.Layout.serverBarHeight
let contentHeight = self.bounds.height - contentY - self.Layout.statusBarHeight
// Convert from Winamp top-down coordinates to macOS bottom-up coordinates
let nativeY = self.Layout.statusBarHeight
let contentRect = NSRect(x: 0, y: nativeY, width: self.bounds.width, height: contentHeight)
self.setNeedsDisplay(contentRect)
```

**Why it works**: Only the animated area gets redrawn, menu items remain stable.

### 5. Targeted Redraw for Loading Animation

**Solution**: Apply the same targeted redraw approach to the loading spinner animation.

The spinner's tick is `LibraryBrowserCoordinator.spinnerTick`, which asks its view for
`host.redraw(.list)` while the rows are busy and `.serverBar` while only the library scan runs. The
classic view answers `.list` with the list area alone:

```swift
case .list:
    // Only the list area, so menu items don't shimmer on non-Retina displays.
    let area = listLayout().area
    setNeedsDisplay(convertFromSkinCoordinates(NSRect(x: 0, y: area.minY, width: bounds.width, height: area.height)))
```

### 6. Main Window Marquee at Scaled Sizes

**Problem**: At UI sizes above 100% the song title was rendered for base skin size and stretched
with linear filtering, so the `TEXT.BMP` glyphs blurred into grey halos — mild on Retina, obvious
at 1x (#611).

**Solution**: Render the marquee at backing scale × window scale and use `.nearest` filtering on its
content layer. See `ui-guide` § *Main Window Marquee → Scaling*.

### 7. Neighbouring Sprite Bleed at Scaled Sizes

**Problem**: At fractional device scales (125% at 1x, 200%/300% at 2x), `NSImage.draw(in:from:)` samples
just outside its source rect, so a sprite edge picks up the next sprite on the sheet. Militarized
showed it as a pink line above the volume/pan sliders (the `#FBB0FF` divider row between states) and
beside the pan thumb (the divider column between thumbs) (#612).

**Solution**: `SkinRenderer.drawSprite(from: NSImage, …)` crops the sheet's `CGImage` to the sprite
first, then draws the cropped piece through the same NSImage call, so the drawing behaviour that §2 relies
on is unchanged. Don't fix it by switching to the CGImage `drawSprite` overload. A sprite reaching past an
undersized bitmap stays uncropped so its in-bounds part draws unstretched. Covered by
`SkinSpriteBleedTests`.

Not part of this: Militarized's opaque olive thumb rows, which differ slightly from the track behind
them, and the thumb covering the track's end cap near max volume. Both are the skin's art drawn as-is.

## Files Changed

1. **`Skin/SkinRenderer.swift`**, **`Skin/SkinRenderer+Frame.swift`** - NSImage rendering for title bars, frame pieces on device pixels
2. **`Windows/ClassicLibraryBrowser/ClassicLibraryBrowserView.swift`** - Rounded coordinates, targeted redraws
3. **`Windows/Playlist/PlaylistView.swift`** - Rounded scroll offset

## Key Learnings

1. **Don't disable anti-aliasing** - It actually helps blend problematic pixels
2. **Avoid modifying BMP files** - Format differences cause rendering issues
3. **Blanket color conversion is risky** - The blue-to-grayscale conversion (issue #256) was removed because it discolored legitimate blue tones across all classic skins on 1× displays. If blue-line artifacts resurface, address them via the anti-aliasing and rounded-coordinate strategies documented in sections 1–5 above, not by mangling pixel colors.
4. **NSImage vs CGImage matters** - CGImage with `.none` makes edges harsh
5. **Tile seams need one strategy** - Every piece of a frame on whole device pixels (§ 3)
6. **Non-Retina fixes must be conditional** - Always check `backingScaleFactor < 1.5`; tile seams are not one, they show at 2x too
7. **Use targeted redraws for animations** - Use `setNeedsDisplay(rect)` instead of `needsDisplay = true`

## Known Issues (Future Fixes)

### Multi-Monitor Window Rendering

When dragging windows across monitors, the window cannot render across both screens simultaneously. At ~60% dragged onto the new monitor, the window "transitions" - it suddenly appears on the new monitor while the portion on the old monitor goes blank.

**Likely Causes**:
1. Backing scale factor changes when crossing between Retina/non-Retina displays
2. Custom drawing context may assume single-screen context
3. Window's layer may be bound to one display's GPU at a time

**Investigation Areas**:
- `viewDidChangeBackingProperties()` notifications
- How `SkinRenderer` handles drawing context when backing scale changes
- Whether CALayer-based rendering would help
