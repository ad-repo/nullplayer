# Slice: AIMP painting, pictures, pixels and fonts

1. HIGH (memory, hostile picture). AIMPSkinPixels.swift:170-179 decodes the whole picture before budget.admit evicts anything. A picture at the 1 GB decodedPixels cap is allocated on top of up to 2 GiB already resident. For multi-frame pictures, Strip.init (lines 206-222) then makes a second full packed copy, so the transient peak is about 2x the picture. Two windows drawing the same skin can each pay this, since the decode runs unlocked. Fix: reserve the budget (evict, then admit) before decoding, and drop the repack. Frames can be CGImage views at base + frame*frameWidth*4 with bytesPerRow = strip width*4, which removes both the copy and the memcpy loop.

2. HIGH (crash and memory, skin-controlled sizes). AIMPSkinCanvas.swift:45-48 runs Int((rect.width*scale).rounded()) on unclamped layout rects, which traps for values at or above 2^63. Canvas.swift:275-285 (mask(_:frame:size:)) builds a premultiplied CGContext plus a gray copy at the full control size with no cap, unlike sliced's 16M guard at line 132. Layout clamps only scrollViewRoom (AIMPSkinLayout.swift:524), so a control of 20000x20000 gets a 1.6 GB context. Fix: one deviceSize(_:) helper that checks finiteness, clamps to frameSide, and caps area at decodedPixels. Route paint, sliced and mask through it, and do the same in drawWaveform (Controls.swift:251, Int(rect.width)) and drawWaveForm (Displays.swift:242).

3. MEDIUM-HIGH (CPU and allocation, skin-controlled). AIMPSkinSpectrogram.swift:73-105 allocates a [UInt8] of width*height*4 and then copies it again with Data(pixels) on every draw, and runs a per-pixel loop. widest is 4096 per side, so the worst case is 16.7 Mpx, 64 MB twice, 30 times a second. Fix: cap area (decodedPixels or a few Mpx), write straight into the CGContext's data, and cache the row-to-band mapping by height (rows, lines 78-81).

4. MEDIUM (memory). AIMPSkinImage.swift:135 is an AIMPSkinCache with no cost function, so the 32-entry mask cache has no byte bound. Each entry is a full-size grayscale mask, so 4K controls give about 265 MB. Fix: pass a cost closure and a byteLimit, as the sibling caches do (AIMPAlphaMask.swift:51, Image.swift:189).

5. MEDIUM (CPU, skin-controlled). BlurLevel is never clamped. blurSigma (Canvas.swift:323) is glassSigmaAt100 * pow(level/100, 0.57), so a huge level gives a huge Gaussian kernel, rebuilt every frame for glass (Displays.swift:96, default 50, and Canvas.swift:312-317). Fix: clamp level to 0...100 inside blurSigma, or at the Look seam.

6. MEDIUM (cross-file, AIMPSkinBytes.swift:122-133). AIMPSkinZlib.deflated reserves min(expected, limit) bytes before any output is produced. A tiny bitz stream that declares 1 GB allocates 1 GB on the first draw attempt. Fix: reserve one chunk and grow as output arrives, or reserve only after the first chunk inflates.

7. MEDIUM (decode thrash). When the frames drawn in one pass exceed residentPixels (2 GiB), LRU eviction with cyclic access re-decodes every picture on every frame (AIMPSkinPixelBudget.admit, Pixels.swift:45-62). A hostile skin can hold 5 or 6 maximal pictures to force about 1 GB of decode per frame. Fix: detect the over-budget working set and fall back to a cheaper path, or refuse the picture set at load. This is a policy decision, so flag it rather than change it.

8. MEDIUM (structure, code judo). Canvas.swift:58-100 (paint with stretch spans) and Canvas.swift:157-188 (nineSlice) are two separate splitters for "fixed and stretched bands", each with its own overflow clip and device-pixel snapping. Fix: one function per axis returning (srcRange, dstRange) bands. Nine-slice is the 2D product of two bands, and stretch spans are the 1D case. This removes one clip path and roughly 40 lines.

9. MEDIUM (structure, spaghetti). AIMPSkinPainter.swift:165-243 (draw) is a 20-case dispatcher with inline logic in several cases: spectrogram (177-182), search (194-201), trackWaveform (213-220), and visualization (224-241). Visualization checks mode twice (230 and 231) and then runs a nested switch. Fix: move each case body into a named method, and collapse visualization into one switch over mode (off paints the picture; the others draw the content).

10. MEDIUM (legibility). drawWaveForm (Displays.swift:231, oscilloscope) and drawWaveform (Controls.swift:249, track waveform) differ only by case. Both are called from Painter.swift:216, 223 and 236. Fix: rename the oscilloscope to drawOscilloscope.

11. MEDIUM (file concerns). Canvas.swift is 437 lines with three concerns: picture slicing and masks (1-300), blur (294-329), and text (331-436). Split text into AIMPSkinCanvas+Text.swift. AIMPSkinFonts.swift mixes the shelf registry (16-62) with the AIMPSkinFont value type and its CTFont face cache (64-219 and the extension at 221-276). Move AIMPSkinFont to its own file. AIMPSkinImage.swift keeps the format parsers (303-425) with pixel budget, tint, masks and stacking. Move the parsers to AIMPSkinImageFormats.swift. The VU meter block (Displays.swift:115-228) is a separate concern. Move it to AIMPSkinPainter+VU.swift.

12. LOW-MEDIUM (fonts). AIMPSkinFonts.swift:138-148. A windowsLine of about 1/65535 scales the size by 65535x (line 139), with no upper clamp, so a hostile font or Height gives a giant CTFont. Fix: clamp size to a sane maximum. The bespoke eviction (141-148) duplicates AIMPSkinCache's limit logic. Use AIMPSkinCache with the shelf-first policy as a cost-ordered variant, or keep it and say why.

13. LOW-MEDIUM (near-duplicates). Controls.swift: drawDigits (79-98), drawTime (108-121), drawPageSelector (124-131) and drawRating (134-139) all paint glyph cell i at minX + i*step with a frame chosen per cell. Extract one paintCells helper. The "lit frame is 1 if there is one" pattern appears at Controls.swift:229 and 241, Lists.swift:131-132, and Painter.swift:56. Add AIMPSkinImage.litFrame. drawTabControl (215-232) and drawPlaylistTabs (236-246) share the same tab-plus-caption shape.

14. LOW-MEDIUM (spaghetti in a hot path). Painter.swift:105-113 repeats the test opacity != nil || blend != nil, and the trace block (118-124) builds link strings inline in the draw path. Compute the flag once and move trace into a helper.

15. LOW (legibility). Controls.swift:173-175 duplicates the vertical and horizontal lane ternaries. Extract a trackLane(...) helper. drawSlider (153-199) mixes lane, fill and thumb.

16. LOW (per-frame allocation). Displays.swift:156-158 creates a CGGradient and CGColorSpace per VU face per frame, and Displays.swift:194 builds an AIMPSkinFont per face. Hoist these to statics.

17. LOW (force casts). Canvas.swift:408 (as! CTFont) and 414 (as! CGColor) in strike. The values are set by this code, but use conditional casts with a guard.

18. LOW (docs). AIMPSkinImage.swift:380-383 has two stacked doc comments, one meant for chunks and one for chunkTags. AIMPSkinText.swift:109 has a doc comment with no blank line after the closing brace of styled.

19. LOW (allocation). AIMPSkinBitmap.swift:84 copies the whole file into [UInt8]. Lines 88-91 make a full extra pass for the Delphi opacity check. Fold that into the decode pass, or scan only when the first pass finds it needed.

20. LOW (naming). AIMPSkinWorker.swift:55 (private instance run()) and :66 (static run(qos:_:)) overload the same name. Rename the static to runOnDeepStack. Thread { self.run() } (line 25) retains the worker for life by design, which is documented.

21. LOW (perf, not correctness). Canvas.swift:298-306 (drawnSoFar) copies the backdrop rows per glass per frame, and Text.swift:10-32 re-typesets wrapping displays every frame (Controls.swift:59). Cache by content if these show in a profile.
