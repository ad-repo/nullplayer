#### Text width is a layout input, not just a drawing detail

A skin lays *itself* out from `getAutoWidth()`: ClassicPro sizes every SUI tab to
`label.getAutoWidth() + 14` and positions its five menu-bar groups by accumulating theirs. So the
script's measurement and the renderer's drawing must be the same measurement, or the skin builds
boxes that do not fit their own contents. Both go through `WasabiTextMetrics` (fonts, point-size
clamp, content resolution, width incl. `leftpadding`/`rightpadding`); it hangs off the loaded skin
because the runtime must be able to measure before any renderer exists — the dump harness runs the
scripts first.

A negative `rightpadding` moves the text's right edge in by its size, drawn and measured alike
(`WasabiTextMetrics.padding(of:)`). Big Bento's title is settled on a Winamp screenshot. Winamp Modern's
`leftpadding="5" rightpadding="-5"` title is centred in its display on the skin's bundled screenshot (taken in WACUP; the
title font fitted to it at a 386 px window: the string starts at x=15, where centring gives 16 and a 5 px
shift 21). The 10 px its left-aligned shade titles lose is inferred.

Two auto-sizing rules in the renderer, both only when the object declares no `w`: a group with
`autowidthsource="<id>"` takes the width of the descendant it names, and a `<text>` takes its own
content's width. A source that is not text answers its declared `w`, else the bitmap it draws at
rest (B79) — the same order as `getAutoWidth()`.

> **The source's width is not the group's width** (B68). The source then resolves its own geometry
> *inside* the group, so a group sized to the bare measurement leaves the source short by whatever
> room the source keeps beside itself. The rule is that resolve, solved for the group's width, and
> `WasabiGeometrySpec.autoWidthInset(of:)` is the one place it lives — shared by the renderer and by
> `getAutoWidth()` so a script's measurement and the drawn box stay one number:
>
> - a **relative** width (`w="-14" relatw="1"`) makes the source `groupWidth + w` wide, so the group
>   needs `sourceWidth - w`. The negative `w` already states the *total* room on both sides, so `x`
>   is not added on top of it — impulse writes `w="-14"` for `x="13"`, Bio-Nid `w="-13"` for `x="5"`;
> - an **absolute** width does not depend on the group at all, so what matters is how far the source
>   reaches: `x + sourceWidth`;
> - a source that measures **nothing** leaves the group collapsed rather than sizing it to its own
>   padding. S7Reflex's config tabs are `<text default="">` filled in by a script.
>
> An inset of zero is the answer for every declaration this machinery was originally tuned for —
> ClassicPro's and stock Winamp Modern's menu bars are `<layer id="File.txt" x="0" y="0"/>`, and the
> `wasabi.titlebox.center.group` bodies are `x="0" w="0" relatw="1"` — so those are unchanged. Of 53
> declarations in 13 corpus skins, 26 name an offset source and 27 do not.

#### `getTextWidth()` carries the box's own margin: **+4** (B144)

A `<text>` reserves two pixels on each side of its string, and the number a script reads back carries
them. Without it the ClassicPro engine's own arithmetic has no clearance anywhere: `info-text.m` puts
the total time at `trackTime.getTextWidth() - 4 + 21` inside a box that starts at 21 and is
`getTextWidth()` wide — a deliberate 4px tuck — and lays the bitrate row out as `getTextWidth() + 18`
around a right-aligned `w="-5" relatw="1"`. Measured as the ink, the separator lands on the last digit
and the bitrate string backs into the stereo icon, which is exactly what was reported live on the
three cPro2 Styler skins.

Settled against the author's own **1:1** Winamp screenshots of the skin
(`deviantart.com/victhor/art/cPro2-Styler-Skin-project-468424123` — the info panel is 40px there and
its stereo sprite 13px, which is what makes the shot measurable), read pixel by pixel: `2:12` is 35px
of ink with the `/` 2px past it, which puts Winamp's `getTextWidth("2:12")` at 42 against the 37.24 of
Century Gothic advances at that size; the bitrate row clears its icon by 4px and needs the same
margin. Two font sizes, two string lengths, the same +4 — neither per-glyph nor size-scaled.

It is also what B87 met from the other side and worked around. ClassicPro's SUI tab is
`label.getAutoWidth() + 14` inside `w="-15" relatw="1"` and its v2 engine `getTextWidth() + 23` inside
`w="-26"` — boxes that come out 1 and 3 pixels short of the string they were sized for, which is the
margin less the slack a tab wants. B87's clip widening stays: a skin may still declare a box narrower
than its own string.

Two limits worth keeping straight:

- **Measurement only.** The string is still drawn from `resources.textWidth`, flush to its box's
  aligned edge, which is what GDI's `DrawText` does inside the same rect. Insetting the ink by 4 would
  undo the clearance the rule exists to give.
- **A string measured as a string.** A run laid out in *cells* — a bitmap atlas, a `forcefixed`
  counter, a `display="time"` clock — is not one. Each was measured against its own drawn result and
  carries its own clearance already (`ClockRun.edgeInset`, `timecolonwidth`'s cell), and ClassicPro's
  live report about the bitmap clock was that its measurement has to agree with what is drawn to the
  pixel. Nothing is added there. An empty string still measures 0, so `autowidthsource` keeps
  collapsing a group whose source a script has not filled in yet.

#### A `<text>`'s box bounds it vertically; horizontally its **group** does (B87)

A skin sizes its own boxes from the very measurement this renderer draws with, and then routinely
declares one *narrower* than the string it just measured. ClassicPro's SUI tab is the measured case
and it does it twice, in two independent engine versions: v1's `updateTabWidth` is
`label.getAutoWidth() + 14` around a `<text x="6" w="-15" relatw="1">`, so the label's box is always
`measurement - 1`, and v2's is `getTextWidth() + 23` around `w="-26"`, three short. Scissor the string
at its own rect and the last glyph is cut through the middle: the five cPro skins' tab strip read
`LIE PLE VII VIS BRO BPF NOV` for `LIB PLE VID VIS BRO BPR NOW`.

The group is what actually bounds it — the tab is 32 wide and hands its label only 17 of them — so a
**non-scrolling** string is clipped to the ambient clip horizontally and to its own rect vertically.
The vertical half is unchanged and load-bearing: BB27's auto-height still decides whether a line draws
at all, and a skin that stacks readouts one box apart and shows one at a time by moving their alphas
(Defix's Kbps / KHz / Channels) must not have them bleed onto each other. A **scrolling** ticker keeps
its own box on both axes, because the motion is defined against that box and a marquee let loose in
its parent would smear across the whole panel.

The release needs a **group** to hand the overflow to. A text placed straight on a `<layout>` has only
the window around it, so it keeps its own box like Winamp's `DrawText`. JRS's remote is the case: its
script sets the 54px song ticker to `ticker="0"` when "Scroll Basic Songticker" is unchecked, and
bounded by the layout the title ran across the remote and off both sides. The same rule cleaned up
Enkera's, NEO_CLASSIC's and Symplicipod's shade titles in the sweep and left every cPro tab strip
byte-identical.

**How far the release reaches depends on whose string it is (B242).** The skin's own words — a
literal, a resolved `:componentname`, a message a script writes (Big Bento's `CROSSFADE OFF`) — were
fitted to their box against Winamp's face, so any overrun is ours (a substituted font: JRS's
`Playlist Editor` is 15px over its 45px box; or a box the skin squeezed: cPro's `alignByResize`
shrinks every tab when the strip is narrow) and they are released to the group however far over.
**Track data** — `WasabiTextMetrics.showsTrackData`: an un-overridden binding or songticker, or any
string carrying the playing track's title, artist or album — has no length an author could size for,
and Winamp cuts it at its box; it gets only `boxMargin` of slack, B87's measurement disagreement.
Anunaki's "Classic No Scroll" songticker is why: released to an LCD group as wide as the player, a
long title ran across the chrome. Neither a ratio nor a pixel count separates the two over the corpus
(wTunes' About line is 63px over and wants releasing, JRS's artist ticker 55px and wants cutting), and
neither does content origin alone: JRS's and Defix's tickers are a script's `setText` of the metadata.

> **Gotcha, now historical: there were two scissors, and moving one alone did nothing.**
> `NSString.draw(in:)` lays the string out *inside* the rect it is given and cuts it there, so
> widening the context clip and leaving `drawFrame` alone produced a byte-identical render. The draw
> rect had to be widened to `max(drawFrame.width, measured)` purely to defeat that second scissor.
>
> Since the CoreText conversion (2026-09-02) a non-wrapping string is drawn as a `CTLine` from an
> origin, which has no rect and therefore no second scissor — **the widened context clip is the only
> horizontal bound, which is what this rule always meant.** The widening is gone. The rect's
> *vertical* scissor was real and is kept as an explicit clip at `drawFrame`; a 24pt line in a 16px
> box differs by ~350 pixels without it. The object's alignment is applied to the string's **origin**,
> as it already was.

This does not make text unclippable, and the difference matters for BB29 below: an `offsetx` that
pushes a caption out of its *group* still swallows it, and the early return for a string starting in
the clip's last pixel column reads `context.boundingBoxOfClipPath ∩ frame` before any of this.

Reach, measured on the corpus render sweep (441 renders, 53 skins): 433 pixel-identical, four
differing by a single antialiasing row, and Big Bento Modern's `query.pathurl` overflow caption
showing one more glyph before stopping at its group's edge.

#### Where the glyphs come from (2026-09-02)

A non-wrapping string is a **cached `CTLine`**, held by `WasabiTextMetrics.line(for:font:)` beside
the B106 width memo and built colourless so a playlist row does not need one per selection state. It
is drawn inside the local flip `drawText` already establishes — that mirror is what makes the space
y-up, because the scene's own transform is top-origin — at

```swift
baseline = drawFrame.maxY - NSLayoutManager().defaultBaselineOffset(for: font)   // cached per font
```

That offset is **TextKit's, not the font's**: at 8pt four different faces all want 8 while their
ascenders run 6.03…7.73. Two branches still use `NSString.draw` on purpose and say so in the code —
a wrapping object, whose rect *is* the line-breaking width, and a `drawFlippedText` row too long for
its column, because `.byTruncatingTail` tightens inter-character spacing before it cuts and a
`CTLine` reproduces the cut and not the tightening. See
[../performance.md](../performance.md) → *The drawing half of `drawText`* for the measurements and the
full before/after.

#### Two strings in one box is two columns, not one string

Both text paths stop at the rect they are handed — `drawFlippedText` truncates with an ellipsis,
`drawBitmapText` clips — and **neither knows what else is drawn into the same rect.** So a caller that
draws one string left-aligned and another right-aligned into the *same* box gets an overlap the moment
the first one is long: it runs to the box's right edge, and the second paints on top of its last few
characters.

That is what put ClassicPro's long playlist titles under their own running times. The playlist row is
the measured case, and `WasabiSceneRenderer.playlistRowColumns(text:duration:pointSize:)` is the
shape of the fix: measure the right-hand string with **`surfaceTextWidth`** — which resolves the font
by the same two branches `drawSurfaceText` does, so a string measured in one font and drawn in another
cannot reopen the gap — subtract it plus a two-space separator, and hand the left-hand string the
remainder. A row with nothing to show on the right keeps the whole width; reserving a column for a
time that is never drawn would cut titles for no reason.

If you add a second string to any existing box, split the rect. Do not rely on the two happening to
fit.

#### How big the font is, and which one

Three rules, all measured against Love is War Miku's shipped `screenshot.png` (a skin's own reference
render is the ground truth for this kind of thing):

- **`fontsize` is a pixel height, not a point size.** Winamp hands it to GDI as a font height and the
  em it draws is measurably smaller: `fontsize="30"` draws digits 17px tall, Arial's cap height at a
  **24pt** em, and `fontsize="10"` matches an 8pt em — the same 0.8 ratio
  (`WasabiTextMetrics.pixelHeightToPointSize`). Taken at face value every string is a quarter too big
  and overflows the box the skin drew for it: this skin's song ticker spilled its descenders onto the
  seek bar below and its `0:00` collided with the title.
  **The em is a whole pixel, rounded down** (2026-10-24): GDI takes an integer height, and both
  calibration points above are whole either way. Winamp Portrait spaces its four tab labels inside
  one `fontsize="16"` string with blanks; at 12.8px each run of spaces pushed the next label further
  right until "Collapse" ran off the window, and only a 12px em lands all four in their 64px tabs
  (within 3px). `WasabiGuiList.rowHeight` already floored the same em for Big Bento's search popup.
  The rule moved 126 gold+silver skins' text by under a pixel; no shipped screenshot was large
  enough to tell the two apart.
- **`font=` is an id *or* a plain family name.** A skin that ships no `<truetypefont>` simply names one
  it expects the system to have (`font="Arial"`), exactly as it asks GDI. Resolving only declared
  resources drew every such string in the monospaced fallback. `bold="1"`/`italic="1"` are their own
  attributes, not part of the name.
- **…or a Windows font *filename*, and that is worth catching** (B132). An author names the font they
  have, and what they have is a file: `ariblk`, `micross`, `trebuc`, `tahoma.ttf`, `UNVR67X.ttf`,
  `SUPERGLU.ttf` all appear where a family belongs, across 9 corpus skins. GDI cannot match those
  either, so this is not Winamp behaviour being reproduced — it is the *intent* being honoured, and
  the three whose faces ship here (Arial Black, Trebuchet MS, and MS Sans Serif's stand-in Helvetica)
  are the whole return. `WasabiTextMetrics.systemFont(namedBySkin:)` tries three things in the order
  that lets a real name always win: the name as written, the name with a `.ttf`/`.ttc`/`.otf`/`.fon`
  extension removed (so EPS's `tahoma.ttf` reaches the same face as the bare `tahoma` in five other
  skins), then `windowsFontFileFamilies`. A filename's own weight is **not** a trait — `arialbd` maps
  to plain Arial, because the object's `bold="1"` is what decides that. The map only helps a name
  whose face exists on this system: `UNVR67X`, `SUPERGLU`, Calibri and Segoe UI stay substituted and,
  more usefully, stay reported as `.unresolvedFont`.
- **…and a filename the skin ships is that file** (intake #8, 2026-11-09). When a filename-shaped name
  (`windowsFontFileStem` strips something) matches no system face, `WasabiTextMetrics.shippedFont`
  looks for a file of that exact name anywhere in the skin and loads it, as a declared
  `<truetypefont>` would be. EI_V2 names `font="digital-7 (mono).ttf"` with no declaration and ships
  the file; drawn in the substitute, its clock overran the display. Nine skins draw differently
  (Ar-Za-Jo, the DewyTears family, EI_V2, MoonLight, GlassAMP2, Yuki Morikawa).
- **Text is centred in its box**, not drawn from the top edge that string drawing starts at. On a
  30px-tall readout that is a whole line's leading; on a tight one it is the difference between a
  ticker inside its slot and one sitting on whatever is under it.
- **`valign` moves it** (Phase 38) — `top`, `center` (the default) or `bottom`, decoded by
  `WasabiTextMetrics.verticalAlignment` and applied as one
  offset down from the box's top edge (`VerticalAlignment.offset(cell:in:)`). 63 declarations across
  9 of the 17 skins, 54 of them `top`: Defix's songticker and Infoticker, every readout in Nokia
  5220's screen, multipass's whole display. A **named** alignment keeps the clamp at zero, so an
  oversized `valign="bottom"` readout starts at its box's top rather than above it — a skin that
  names an edge is asking for the string to sit against it, not to leave the box. **A single TrueType
  line at `bottom` is drawn at the top**, as a Winamp screenshot shows Big Bento's song info; a wrapped
  paragraph keeps the bottom edge. A bitmap font keeps it too, untested rather than on evidence: no
  screenshot shows one at `bottom` (Winamp3 Default's `PLTime`). **Centring is not
  clamped** (B144): a line taller than its box is centred in it, half the overflow above and half
  below. See *A line is centred in the cell the skin declared* below.
  **The bitmap-font sheet path shares this**, and used to be pinned to `frame.minY` — that is
  `valign="top"` and nothing else, so every sheet-drawn readout with no `valign` (and every playlist
  row NullPlayer draws into a skin's own list) sat half a box too high. `valign` on a `<layer>` is
  inert, here and in Wasabi.
- **A spelling Wasabi does not know is not the default — it reads as `top`** (BB29). Only the
  *absent* attribute centres; `center`, `bottom` and `top` are the whole vocabulary, and anything
  else (including the empty string) falls to the top edge. This is not pedantry about one typo: a
  skin author who hit it corrected for it, so reading the value charitably breaks the skin *twice*.
  Big Bento Modern's two small clock readouts declare `valign="middle"` and `songticker.maki` then
  pushes each of them down by `y=4` — exactly `(30 - 21) / 2`, a 21px line inside a 30px box. Read as
  `center`, that nudge lands on top of a centring already done and both times sit 4px below the `/`
  between them, which declares no `valign` at all. Nine declarations corpus-wide, eight of them
  Bento's; the arithmetic is what identifies them, not the spelling.

#### A font id and a colour id may be one name; the cap is 512 px (B470)

Fonts, like colours and bitmaps, live in their own table in Wasabi. Tattoo_Amp declares `font.title`
as a `<truetypefont>` (`main/college.ttf`) and, in a file included after it, as a `<color>`; the flat
table kept the colour, so its title drew in the fallback sans. `WalResourceRegistry.resolvedFontDefinition`
(a third index beside `colorsByIdentifier`) answers every `font=` lookup, falling back to the general
table for an installed family name. The same title is `fontsize="450"` in a 700x651 window: the pixel
height is clamped to 512 (it was 256, which drew the glyph at 57% of its size).

#### `alpha=` dims a `<text>`, and `bold="1"` does not invent a weight (B285)

Text alpha applies to the glyphs whatever the font source is. Love is War Miku (system Arial) and
shark5's 04B_08 TTF labels draw translucent in their screenshots, and Defix Hi-END 200 tells its
labels from its values only by `alpha="145"`/`"215"`. `bold="1"` on a single-weight face draws the
face as it is: TAL_96's visitor2 title is crisp in its screenshot. The Music and Moonkore show
opaque, heavier TTF text, but both are `WinampAbstractionLayer version="0.8"` (Winamp 3-era)
skins, and so is TAL_96, which disagrees with them on bold. A v0.8 skin's screenshot is weak
evidence for a text rule. Weigh it against the Winamp 5-era references before changing one.

#### A line is centred in the cell the **skin** declared, even when it does not fit (B144)

Two numbers decide where a string sits in its box, and both were wrong in the same direction.

- **The cell is `fontsize`, not the face's `ascender - descender`.** Winamp hands `fontsize` to GDI as
  the font's height and lays the string out inside it, which is why `WasabiTextMetrics.lineHeight(of:)`
  — what `getAutoHeight()` answers, and what Big Bento Modern's tab strip is built from — is exactly
  that number. The renderer centred on the *face's* metrics instead, so the two disagreed by whatever
  the font happened to report, and the gap is worst on a face with a tall ascender and short digits.
- **Centring is not clamped at zero.** A line taller than its box became `valign="top"`, which drops it
  as low as the box allows.
- **A line taller than its box is centred whatever `valign` names — in a face the skin ships only**
  (`verticalInset`, 2026-11-19). Anunaki's `lcd.ttf` clock (`fontsize="60"` in a 40px `valign="top"`
  box) matches its preview and its `AM` only centred. A **system** face keeps the named edge, GDI's
  `DT_TOP`: ClassicPro's Now Playing rating (`widgets/Data/NowPlaying/NowPlaying.xml`) is default-font
  `*****` at `fontsize="40"` in `h="20" valign="top"` at `y="-5"` of a 14px group, and the stars fit
  that group only top-aligned; centred, the clip took their tops. The two skins are the whole
  evidence, and the split is by font source (a face built from a skin file has no
  `kCTFontURLAttribute`). Gold+silver+bronze render sweep: nothing else moved.
- **A top-aligned TrueType line that fits its box sits 1 to 3 px below its bare cell** (`topBaseline`, #1266,
  B493, 2026-12-27): the baseline is the win ascent at the declared `fontsize`'s em, before the face is
  fitted to GDI's cell, rounded, plus 1. It is 2 where a declared `<truetypefont>`'s file is missing and we
  draw Arial for Winamp's fallback. Never so low that the line leaves its box: Cyclop_VX1's bitrate lost
  its last rows, and the same limit puts MultiButtons' title on its row. Evidence: 19 cPro skins ship a full-size
  `screenshot.png` (317x168) with a title in it; 15 land on the row (5 before), the rest are 1 to 2 px off
  and nearer than they were. Bitmap fonts and centred lines already agreed and are not moved.

Century Gothic reports 23.5 for a 24px cell and puts 19.3 of it above the baseline against digits only
14 tall, so cPro2 Styler's elapsed clock sat a pixel low in its 22px box — and ClassicPro's
`two.info.text.time` group is exactly 20px (`h="50" relath="2"`, half the 40px info panel), so that
pixel went through the group's clip and took the bottom off every `0`, `3` and `9`. Reported live as
*"the elapsed timer is getting chopped at the bottom of the numbers… it looks a bit too low adjusted"*,
and the reporter was right about which of the two it was: an earlier attempt at the same screenshot
shrank the glyphs instead and was rejected.

**The cell and the baseline are GDI's: OS/2 `usWinAscent`/`usWinDescent`, not hhea**
(`WasabiTextMetrics.gdiLine`, 2026-10-21). CoreText lays a line out by the hhea ascender; GDI by the
win ascent. Most faces make the two agree and nothing moves. A skin-shipped face that does not is drawn
high: CPro Winamp for Mac's `Helvetica_n.ttf` (Helvetica Neue LT Com) has an hhea ascender of 0.714 em
— its cap height, with a 0.2 line gap — against a win ascent of 0.952, so its `fontsize="44"` clock in
a 28px box rose 4px and lost the top of every digit to the box's clip. Reported live as *"the time
display is clipped on top"*. The correction is applied as a delta (`win ascent − ascender`) on top of
the TextKit baseline, so every face whose cells agree — Arial, Impact (TOX Milla's calibration),
Tahoma, Trebuchet — draws byte-identically. Helvetica is exempt, as in `gdiSized`: Windows draws it as
Arial. Sweep: 83 of 970 renders across 20 skins moved, nearly all 1–2px; Winamp 2000's clock moved
toward its own `screenshot.png`; nothing newly clipped. Wrapping text keeps its measured block.

**A win field with its sign bit set is not a cell** (B335, 2026-10-31). The fields are unsigned, and
Xenon's `square.TTF` (`usWinDescent` 65400) and Hoop_Life's `srgt6pack.ttf` (65480) hold a negative
there: a 64 em cell that centred the line 376px outside its box, so the box's scissor cut the whole
clock and `RENDER_PROBE` still listed the text. `winMetricsPerEm` answers nil for such a face, which
falls back to its `hhea` line. Reach: those two of 995 archives' fonts. A text that is in the probe but
paints nothing: log `verticalInset` before suspecting the font load.

**A missing face stands in at the size GDI would draw *it* at** (`substituteScale(forMissing:)`,
2026-10-21). `gdiSized` reads a face's cell from its OS/2 table, and a face that is not installed has
none to read, so the Arial stand-in took Arial's em. A table carries the cells of missing Windows faces
that a skin's own screenshot has confirmed — Segoe UI's 1.33 em, the only entry. cPro2 minimal's
`font="Segoe UI" fontsize="40"` clock drew 3px too tall and low and sat on the track length below it.
Sweep: Formamp's Segoe UI title shrank. Nothing else moved.

The **vertical scissor moved to the object's own box** in B144's change. It used to follow the
*shifted* rect, which is the same rect while the line fits and is dragged out of the box the moment a
negative offset exists — carrying the cut above the box with it, where BB27 and B87 both say the box
bounds the string.

#### A paragraph is not a line — `wrap="1"` (B91)

`wrap="1"` on a `<text>` is the Text class's **multi-line** mode: the string is broken at word
boundaries inside the object's own width, stacked downward, and it never scrolls. Until B91 the
attribute was not implemented at all, so any object carrying it drew as one line cut at its own box.
Four things follow from that and each of them was a separate way to lose the text:

- **The box is the line-breaking width.** The wrapped rect is neither widened to the measurement (the
  B87 rule above) nor shifted by the object's own alignment — the paragraph style already aligns each
  broken line inside it, and moving the rect would align the block a second time. A wrapping object
  therefore keeps its box on **both** axes, like a ticker and unlike an ordinary label: a line that
  still overruns is one unbreakable word, and Winamp cuts it there.
- **A paragraph has no ticker.** The overflow that would start a marquee is absorbed into extra lines,
  so `tickerMotion` is never consulted. A marquee running a wrapped block sideways is not a thing any
  skin asks for.
- **Its vertical `cell` is the whole block**, not one line. `valign` is applied to the measured height
  of the broken text (`boundingRect(with:options:)`), because aligning a nine-line block by a single
  line's leading centres its *first* line in the box and runs the other eight out of the bottom. That
  is exactly what Hal's Eye's credits looked like: one sentence floating in the middle of an empty
  panel.
- **`\n` in a markup literal is a line break.** XML cannot carry one inside an attribute value, so a
  skin spells it the way the MAKI compiler takes it, and `WasabiTextMetrics.unescaped` turns the pair
  back into the character (`\t` likewise). Deliberately **only** the markup literal: a string a script
  assigned already carries real newlines, since MAKI resolves its own escapes at compile time, so
  translating there would eat a backslash the script meant to keep (a Windows path in a `setText`).

**And `<Wasabi:Text>` is a wrapping, top-aligned label** — the attribute matters far beyond the skins
that spell it, because the standard widget carries it. `WasabiFormWidgets` seeds `wrap="1"` and
`valign="top"` on the substitution, which is Winamp's own definition measured from the six corpus
skins that ship a *replacement* for the tag: all six say `valign="top"` and four (Lobe, ZDL,
dreliction, and Hal's Eye by relying on it) also say `wrap="1"`. Seeded, not forced — an instance
that states either keeps its own.

Reach: 11 skins declare `wrap="1"` and 15 declare `<Wasabi:Text>`. Corpus sweep after the change:
16 of 441 renders differ, all of them config/preferences/about/message windows, and every difference
is either a paragraph that was being cut and now is not (BLAKK's About, Core-X5's Message) or a
group title moving a pixel or two up to its box's top edge.

#### A clock is a run of fields, not a string (BB29)

A time readout — `display="time"`, `timeelapsed` or `songlength`, with a colon in the value — is laid
out by `WasabiTextMetrics.clockRun`, and it is a third layout beside the plain string and the
fixed-pitch run. Three things distinguish it, and Big Bento Modern's elapsed/total line needs all
three (it is right-aligned in a box the `/` separator's own box overlaps by four pixels — flush
against the edge, the digits land on the slash):

- **The colon has a cell**, sized by `timecolonwidth` and centred in it. A skin declaring a cell
  *wider* than the glyph is moving the digits apart, not pushing the colon against the ones on its
  left — Sony Walkman, Styx, T800 and the Nokia 5220 all do, and drawing the colon at the cell's left
  edge renders them `1: 13`.
- **The leading field holds room for two digits** whether or not the value needs them, so the run is
  aligned by the widest thing it can become. A single-digit minute leaves the second digit's room
  empty rather than sitting a column further along and jumping sideways at `10:00`. `ClockRun.width`
  is what is on screen now; `ClockRun.layoutWidth` is the room, and alignment uses the second.
  **Except a signed field**: a remaining time (`-1:16`) reserves only its own width, the minus
  taking the second slot. EI_V2's screenshot draws it flush right in its slot; reserving two digits
  pushed the `-` over the display's left border.
- **The run keeps `ClockRun.edgeInset` clear** of the edge it aligns against. Centring needs none —
  both edges are already free.
- **A run the clip would cut shrinks to fit** (intake #8, 2026-11-09). `drawTrueTypeText` refits the
  font (`floor(size * room / layoutWidth)`, two passes) only when the aligned run would actually
  start or end outside `horizontalClip`; a run whose `layoutWidth` merely exceeds the box but draws
  inside the clip is left alone (cPro2 minimal, Winamp 3.0 Default, Hives, Echo, Sony Walkman all
  have such clocks). EI_V2's `10:23` in `digital-7` cut both its hours and minutes off before.

`getTextWidth()` goes through the same call, because a skin lays out everything beside a readout from
what it measures. `forcefixed="1"` still gives every glyph the same advance (the widest digit's) via
`WasabiTextMetrics.fixedPitch`, which the clock run uses per glyph when both are declared; a
`forcefixed` counter that is *not* a time display keeps the plain fixed-pitch path.

#### A bitmap font's `file=` is an id **or** a path

`<bitmapfont file="…">` is written both ways and a skin picks one freely: the stock Winamp Modern skin
names a previously declared `<bitmap>`, MMD3 names a path inside the archive
(`file="player/tickerfont2.png"`). The loader resolves the path form into `logicalFile` and simply
registers without one when that fails, so the identifier form still resolves through the registry;
`WasabiResourceCache.fontSheet(for:)` tries both, in that order. Only the named `<bitmap>`'s own
`gammagroup` tints the font; one on the `<bitmapfont>` does nothing (`colour.md`).

> **Gotcha:** a font with no sheet draws *nothing at all* and records no diagnostic, so the failure
> looks like "this skin has no text" rather than a missing resource. Supporting only the identifier
> form silently removed every string MMD3 draws — song title, time, KBPS, KHZ, crossfade — while the
> compatibility report stayed clean.

The glyph map is Winamp's fixed three-row sheet layout; row 2 starts `Å Ö Ä`. The space is the
sheet's first blank cell from column 28 (`spaceCell`, B416). A character with no cell draws from its
stand-in's (`’` is `'`, `–` is `-`), or from its letter without the accent (NFKD, marks dropped), so
`é` is `E` (`WasabiTextMetrics.glyphCell`). The rule is Classic's TEXT.BMP's too, in
`BitmapFontSpelling`; here a stand-in of two letters (`æ`) doesn't count, as a cell is one character
wide. Anything else draws as the space. `å` draws the sheet's own Å cell, so `â` (which has no cell)
folds to `a`. XENERGY1's "THE POK MON LEAGUE" (#983).

#### And a bitmap-font clock's colon has a cell of its own

`timecolonwidth` is not only the Core Text path's business (BB29 above). A bitmap font is a
**fixed-pitch atlas**, and its colon is the one glyph a sheet routinely inks into only part of its
cell — so advancing the whole cell leaves the remainder as a gap *before the seconds*, which is what
`WasabiSceneRenderer.drawBitmapText` did until this was fixed. ClassicPro's `numfont.png` is 15px per
glyph with its colon in the leftmost **6**, and the engine says so on the object:

```xml
<bitmapfont id="player.bitmapfont.nums" file="player.bitmapfont.nums.source"
            charwidth="15" charheight="31" hspacing="0" vspacing="-2"/>
<text id="SongTime" font="player.bitmapfont.nums" timecolonwidth="6" display="time" .../>
```

Reported live 2026-09-03 across the cPro family — *"there is a space between the : and the seconds"* —
and the readout drew `1:03: 16`, nine pixels of empty cell per colon.

- **The colon advances by its declared cell; every other glyph keeps `charwidth + hspacing`.** The
  colon's **whole atlas cell is drawn** and only the advance narrows — the next glyph draws over
  the rest. Cropping it to the declared width worked for cPro, whose colon is inked at the cell's
  left edge, and erased 1010 Fullscreen's, which is inked mid-cell in a 60px atlas against
  `timecolonwidth="29"` (every colon drew as a gap). An alpha-scan for the ink is not an option:
  cPro's cells are opaque, so the scan reads the whole cell as ink and the colons vanish.
- **Only a clock reads it** (`WasabiTextMetrics.bitmapColonWidth`, gated on the same
  `display=` set as `clockRun`), so a label carrying a stray `timecolonwidth` is still one
  fixed-pitch run.
- **`width(of:)`'s bitmap branch sums per-glyph advances** for the same reason `getTextWidth()` goes
  through `clockRun` on the other path: a skin lays out the total time from what it measures, and a
  measurement that kept the full-cell advance would put the separator nine pixels off the readout.
- **Whether a bitmap run overflows is decided by advances alone** (`BitmapRun.advanceLength(of:)`,
  B320, 2026-10-31, GitHub #643). `width(of:)` adds the last cell's overhang, which centring needs
  (#581) and the ticker's overflow test does not. iPlay's `marqueeUpdate` cuts its title to 14 cells
  of 12px (`charwidth="16" hspacing="-4"`) for a 170px box, the author's arithmetic; measured as 172,
  it overflowed, and the host ticker that `global.m` switches on slid it at 30 px/s on top of the
  skin's own per-cell step. 12 gold+silver skins have a negative-`hspacing` bitmap font
  (`testABitmapRunThatFitsByAdvanceIsNotAnOverflow`).

Reach: the **whole cPro family**, through the engine, plus Enkera, TRON Legacy and impulse — the
corpus's other bitmap-font clocks that declare a colon cell (9 or 11px atlas advance against a 5, 6
or 7px colon). Everything else declares its `timecolonwidth` on a TrueType font and was already
right. Pinned by `WinampModernBitmapClockTests`, which draws a synthetic atlas of the engine's own
geometry and reads the run back column by column — an *extent* cannot see a gap inside a run.

#### What a `<text>` shows

Resolution order in `WasabiTextMetrics.content` — and `getText()` answers with the same string,
because `songinfo.maki` reads a text object back out and tokenises it:

1. a script's `setAlternateText`, while it is non-empty — an **override** (MMD3 puts its SEEK, VOLUME,
   BASS and TREBLE readouts on the song ticker this way). `setText` clears it, which is how a skin
   takes it back down a second later. It also expires on its own 2 s after the last write
   (`expireAlternateText`), because Moon Groove puts "Volume: 20%" and "Shuffle: On" there and never
   clears them, so the song title never came back (B258). The 2 s is a guess, not a measurement;
   each write restarts it, so a held volume drag keeps its readout up.
2. the `display=` binding (below), else a `songticker`'s implicit track title, else `text`/`default`.
3. the XML `alternatetext` attribute, when everything above is empty — a **placeholder**, not an
   override. These are stored apart (`WasabiTextMetrics.scriptAlternateTextKey`) precisely because
   they are different things: promoting the declared one to an override pinned MMD3's whole display
   to its shipped placeholder, "updating songticker", for the entire session.

A placeholder (`:componentname` and the rest, `resolvePlaceholder`) resolves wherever the string came
from: the `default` attribute **or a script's `setText`** (B336, 2026-10-31). QL2's `upper.m` does
`setText(":componentname")` and uppercases whatever `onTextChanged` hands it; the script-set text used
to be stored raw, so every frame's title bar read `:COMPONENTNAME`. Of the six gold+silver skins whose
scripts name `:componentname`, only QL2 moved.

A script measures the same strings two ways, and the difference matters: **`getAutoWidth()`** is how
wide the object *wants to be* (a named `autowidthsource` plus that source's inset, else a declared
`w`, else its artwork, else its text), while **`getTextWidth()`** is how wide the string it currently shows actually draws. Skins
compare them — `if (t.getWidth() < t.getTextWidth()) t.hide(); else t.show();` — to decide whether a
caption fits. `getAutoHeight()` is `getAutoWidth`'s vertical twin, resolved from the same three
sources plus a one-line font height for text.

`display=` values, all of them measured demand from the installed corpus:

| Binding | Answers | Note |
|---|---|---|
| `time`, `timeelapsed` | `currentTime` as `m:ss` | the same value under two spellings; both ship |
| `songlength` | `duration` as `m:ss` | |
| `songname` | `trackDisplayTitle` | "Artist - Title" — what Winamp calls the song *name* |
| `songtitle` | `trackTitle` | the title **alone**, a different field from `songname` |
| `songartist`, `artistname` | `trackArtist` | |
| `songalbum` | `trackAlbum` | |
| `songbitrate` | `bitrateKbps` | a bare number; the skin draws its own `KBPS` label |
| `songsamplerate` | `sampleRateHz` in **kHz** | Big Bento gives the field 35px — "44", never "44100" |
| `songinfo` | `songInfoText` | the **stream info** line, not the artist/album |
| `PE_Info` | the playlist status line | matched by `display=` *or* `id=` — see above |

`timerhours="1"` on a clock readout widens it to `h:mm:ss` past the hour; without it a 93-minute set
reads `93:20` in a box the skin sized for `1:33:20`.

Everything else falls through to `text`/`default`, which is what makes an unmapped binding degrade to
the placeholder the skin ships rather than to a blank. See
[Track metadata](#track-metadata-the-skins-actually-read) for why the shape of `songinfo` matters.

#### A `<text>` with no `h` is one line tall (BB27, 2026-08-25)

A `<text>` that declares no height at all sizes to the height of the font it draws in. It is not a
degenerate case: Big Bento's notifier declares all three of its readouts that way
(`<text id="title" w="0" relatw="1" fontsize="46">`), and so do skins across the corpus.

The geometry resolver defaults a missing dimension to the object's **intrinsic size** — artwork for a
layer, a frame for an animated layer, `autowidthsource` or its own text for a width. A `<text>` had
no intrinsic *height*, so it fell through to 0 and the renderer's `context.clip(to: frame)` erased it.
The height it takes now is `WasabiTextMetrics.lineHeight(of:)`, which is the same number
`getAutoHeight()` answers — so the box a script measures and the box we draw cannot drift apart.

> **Gotcha:** this is the fix for text that *overlaps the row beneath it*, not only for text that
> does not appear. Before it, `setNotifierText` pasted `ceil(fontSize * 1.4)` onto the notifier's
> text objects so that something would draw; 1.4 × 46 is 65 where the skin spaced its rows 42 apart,
> so the title ran down through the artist. A per-surface height guess anywhere else in the engine is
> the same bug waiting to happen — auto-sizing belongs here, in the intrinsic-size rules.

**A TrueType text with no `fontsize` is a 14 px cell** (`WasabiTextMetrics.undeclaredPixelHeight`, #1266
and B290, 2026-12-27; it was 11). Four references: XPlod's timer digits are 8 px tall on rows 64-71 in
its `xplod-preview.png` and in our render, cPro Satin Carbon's preview draws its artist as tall as the
`fontsize="14"` title under it, and MultiButtons' `screenshot.png` draws its title about 14 px high. cPro_WinampVista's screenshot draws `Search` 35 px wide, as we do.
`fontsize=""` counts as none. **`<Wasabi:Text>` is 13**, the size in the copy of Winamp's definition 75
skins ship (`wasabiTextPixelHeight`), unless a wrapper states one. Host-drawn lists keep `defaultPixelHeight` (11).

**A bitmap-font text with no `fontsize` is at least 13 px tall** (intake #8, 2026-11-09). Its line is
the sheet's `charheight`, and a 5-px font in a 5-px box sits against the control above it. Lara's
labels did; 13 was judged live, and Core-X5's shipped `Screenshot.png` confirms it independently
(playlist title ink rows 9–15, ours 7–13 before, 9–15 after). A `fontsize` is the skin sizing the
box itself, so LogicallityV1_0's `fontsize="10"` titles keep their line (`WasabiRendererIntrinsicSize`,
`bitmapFont(of:)`).

Only `<text>` and `<SongTicker>` (a Wasabi text subclass) auto-sizes vertically — CopperdeckII's
song title is a heightless `<SongTicker>` and drew nothing until it was included. Everything else with no `h` keeps taking its height from its
artwork or from nothing, which is what the corpus is laid out against.

#### A container's `x`/`y`/`w`/`h` are its window's (BB27, 2026-08-25)

Every other object's geometry is read back out of the graph when the scene is next drawn, so writing
the attribute is the whole job. **A container is not drawn.** Its size lives in the window and its
position on the desktop, and both are the host's to set, so the two ways a script asks for either
have to be forwarded rather than stored:

- `container.resize(x, y, w, h)`
- `setTargetX/Y/W/H` + `gotoTarget()`, per animation tick and at the instant path

`WinampModernScriptRuntime.applyContainerGeometry` is called from both and splits the request in
two: the size through `layoutResizeRequested` (the same callback a layout resize uses, keyed by the
container's id), the origin through `containerMoveRequested`. The controller answers the second by
setting that window's frame origin — **Winamp's screen space is top-left origin**, the space
`getViewportWidth`/`getViewportHeight` answer in, so the y flips into AppKit's. It is in screen
points, not skin pixels: the script derived it from the viewport rather than from the scene, so UI
Size does not enter into it. Clamped to `visibleFrame`, because Winamp's viewport excludes the
taskbar and ours does not — a toast that puts itself two pixels above the bottom of the screen would
otherwise land under the Dock.

Dropping these is a silent failure with a very misleading shape: the skin's script runs clean, every
handler counts, `RENDER_PROBE` shows the layout it addressed laid out perfectly, and the window on
screen is untouched.

#### `offsetx` / `offsety` move the string, not the box

A `<text>` can shift its own drawing without moving its rect. The box still measures, hit-tests and
**clips** where it was declared, so a large enough offset pushes the string entirely out of view —
which is not a degenerate case but the mechanism a skin uses. Big Bento Modern's SUI tab captions are
`offsetx="35"`: in the icons+text tab mode that clears the 40px icon, and in the icons-only mode
(a 40px-wide strip) the same 35 puts the caption outside the clip. Ignoring the attribute drew every
tab's caption straight over its own icon.

**A string whose origin lands in the clip's last pixel column is not drawn at all** (BB29). Bento's
caption starts on column 39 of that 40px strip, so the clip leaves exactly one column: a glyph with no
left side bearing (`V`, `W`) painted one bright column beside its icon plus one of antialiasing, and
because the amount depends on each caption's first letter the strip looked *notched*, differently on
every tab. One column of a 24px letter is never information — it is the fringe of a string the clip
was meant to swallow — so a left-aligned, non-scrolling string with `drawFrame.minX >= visible.maxX-1`
returns early (`visible` is `context.boundingBoxOfClipPath ∩ frame`, read before the flip). Measured
on the corpus: 310 images, 305 identical, the 4 Bento `main-normal`s the fix, Anexa's nondeterministic
`main-shade` discounted.


## `forcefixed` reserves a width; it does not monospace the glyphs

The reservation is the point: it stops a readout's box jittering as the digits change. The string
itself is drawn with the font's own advances, from the reserved room's aligned edge —
`WasabiTextMetrics.fixedPitch` still supplies the *measurement*, so `getTextWidth()` and any box a
skin sizes from it are unchanged.

**Centred text is the exception: it centres on the width actually drawn**, not on the reservation
(2026-10-21). wTunes' About sentence is a `forcefixed` `align="center"` text, and a 47-character
reservation centred in the box with the proportional string drawn from its left edge put the line
well left of centre and clipped. Left and right alignment still anchor at the reservation's edge, so
cPro2's 4px tuck is unchanged. Corpus sweep: Vortex's and 1010 Fullscreen's `POSITION` labels and
Shield_Amp's window titles moved to their true centres, and nothing else changed.

Drawing each glyph centred in a widest-digit cell was the earlier reading, and cPro2 Dark Aluminum
rules it out on evidence rather than taste. `info-text.m` places the total time at
`trackTime.getTextWidth() - 4 + 21` while the elapsed time sits at `x = 21` — a deliberate 4px tuck
into the elapsed time's *reserved* box, so the two boxes overlap by 4px **whatever** the measurement
returns. (Widening the cell only slides the whole group left; it cannot open the gap. That was tried,
and reverted.) Under cell drawing the final digit fills its cell, the ink runs to the box edge, and
the `/` lands on top of it for *every* value and *every* cell width — clearing a 4px tuck by centring
would need a cell 8px wider than the glyph on each side. The archive's own `screenshot.png` shows
`2:16 / 3:56` with a clear gap. Only a proportionally drawn string inside a fixed reservation
produces it.

**Nor does it stop a ticker** (2026-10-26). A `forcefixed` string that overflows scrolls when its
`ticker` says so; only a clock run is kept out. Circlo_T_roniC's song title is `forcefixed="1"
ticker="1"` in a 93px box and sat still, cut at both ends. Gold+silver moved Circlo alone.

**A clock run is unaffected and must stay that way.** `display="time"` / `timeelapsed"` / `songlength`
goes through `clockRun`, which keeps its per-field cells — that is what holds Big Bento Modern's
digits in their columns across 9:59 → 10:00, and it is a separately measured case. The corpus check
is Ebonite_2_1, whose `1 : 13` clock is byte-identical across this change while its `khz :44` label
became `khz:44`: the colon had been forced into a digit-width cell and floated off the word it
belongs to. Shield_Amp's `kbps :320` → `kbps: 320` is the same correction.

**Beware `display=` that is not a display binding.** ClassicPro's `<TextSettings>` uses `display` as a
right-margin *number* (`display="4"` = "move the text 4px away from the right side") and reads it back
with `getXmlParam("display")`. So a ClassicPro time readout is `forcefixed` but is **not** a clock
run, and anything keyed on `isClockDisplay` will not see it.


## `shadowx`/`shadowy` draw the string again beneath it (B363)

A `<text>` declaring `shadowx` or `shadowy` is drawn twice: first in `shadowcolor` (black when it
names none) at that offset, then in its own colour where it belongs (`WasabiTextMetrics.shadowOffset`,
`drawText`). The offset alone is the switch: The_Official_Lex_Luthor_Winamp5_Skin outlines its white
frame titles with eight copies of one `<text>`, every ±2 offset in purple, and no `shadow="1"`;
without the shadow the titles sat nearly invisible on the light band. A (0, 0) offset, or a colour
with no offset, is no shadow. Not read: `shadow="1"` alone (Vortex, Bio-Nid, T800) and `shadowalpha`
(GrayZ 90, WooHoo 95), which no corpus reference settles. A bitmap-font text draws no shadow. Corpus
sweep, 2026-11-05: 235 images over 63 skins changed, every one a skin declaring a non-zero offset,
apart from B362's two and the run-to-run noise (Clock V2.76's face, measured solo).


## Host-drawn text is not skin-declared text (B130)

The playlist rows, the library rows, the tab-sheet labels and the status lines are **NullPlayer's**
surfaces inside the skin's frame. They go through `WasabiSceneRenderer.drawSurfaceText` /
`surfaceTextWidth`, and neither the face nor the size comes from anywhere the skin stated. Both were
wrong in the same direction, and the second was hidden by the first.

**The playing playlist row scrolls.** A row's text comes from `PlaylistRowFields` (Show Artist /
Show Album, shared with every skin family). When the current row overflows its title column,
`drawPlaylistComponent` passes `drawSurfaceText(marquee: true)`, which scrolls it with the skin
tickers' `wrappingMotion` (bitmap and Core Text alike, trailing copy included) instead of
truncating, and records the column in `playlistMarqueeRects[holder]`. `WinampModernMainView`'s
animation clock repaints exactly that rect (`AnimatingRect.playlist`) and nothing while no row
scrolls.

#### No skin declares a list font. Not one.

`surfaceFont` looks up `pledit.font`, `wasabi.list.font` and `studio.list.font`. Swept across the
**73 `.wal` files on hand — zero declare any of the three**, and the sweep is worth repeating rather
than trusting, because the negative is the whole finding:

```bash
for f in ~/Downloads/*.wal; do
  unzip -p "$f" '*.xml' 2>/dev/null |
    grep -oiE '<(bitmapfont|truetypefont|elementalias|alias)[^>]*id="(pledit|wasabi\.list|studio\.list)\.font"'
done
```

That is not a corpus of small skins ducking the question: it includes Winamp's own
`winampmodern566.wal`, Big Bento, the whole cPro family, Anaheim. They all declare the matching
**colours** (`wasabi.list.text`, `wasabi.list.background`, `studio.list.text`) and no font
whatsoever.

**The bundled iTunes Miniplayer is the one skin that tries, and it does not count.** It writes
`<alias id="pledit.font" target="Lucida Grande"/>` (and the same for the other two ids), but `<alias>`
is not a Wasabi element — every other skin in the corpus aliases with `<elementalias>`, the only tag
`WasabiSkinInitializer` registers — so the three lines register nothing and its lists take the Arial
default below. No other skin in the corpus uses `<alias>`, so honouring it would be inventing a tag to rescue one skin; the fix belongs upstream, as
`<elementalias>`. As `<elementalias>` they would resolve through the skin's file-less
`<truetypefont id="Lucida Grande"/>` to the installed face (traced through `resolved` and
`resolvedFont`, not rendered). Two consequences:

- **An absent declaration is not a failed one.** The `nil` identifier fell through to the same
  monospaced fallback `resolvedFont` keeps for a name that resolved to nothing, so every host surface
  in every skin drew in a console face. That fallback is the right *diagnostic* for a stated name
  that could not be found (a cPro skin naming the `font.ttf` it forgot to ship, above) and the wrong
  *default* for silence: Winamp's Modern framework supplies a proportional default there, and these
  skins ask for one themselves everywhere they do name a face — Anaheim's `xml/pledit.xml` says
  `font="Arial"` on all four of its own `<text>` objects while the list underneath them was
  monospaced. `surfaceTextFont` resolves the undeclared case as **Arial**, through the same
  installed-family branch a skin naming it gets, and only a system without Arial falls to the
  proportional system font. A *declared* font keeps whatever it resolves to.
- **The bitmapfont branch of `drawSurfaceText` has never fired.** No skin reaches it, so the
  sheet-drawn path for host rows — and the `charwidth * count` estimate in `surfaceTextWidth` — is
  unexercised by the corpus. Do not read a claim about how a host row draws in a skin's bitmap sheet
  as something that has been observed.

Reach: everything host-drawn, in every installed skin. Arial is 18–36% narrower than the monospaced system
font at the same point size (`Playlist` −36%, a long `Artist - Title` −31%, `3:45` −21%), and
`surfaceTextWidth` feeds both the SUI tab-strip fit pass and the playlist title/time column split, so
the change moves measured geometry corpus-wide — in the benign direction (less truncation, more tabs
fitting), but it moves it.

#### And its point size was converted twice

`pixelHeightToPointSize` (0.8) is a **GDI compatibility rule**: it exists because a skin's `fontsize=`
is a Windows pixel height whose em draws a quarter smaller, and it is calibrated against Love is War
Miku's shipped `screenshot.png`. A host-drawn list has no `fontsize` — there is nothing on a
`<windowholder>` to read — so `WinampModernTextScale` decides a **cell height**, and
`defaultPixelHeight` (11) is a number *we* chose. Running our own number through someone else's unit
conversion made an 11px cell draw at **8.8pt**.

`WasabiSceneRenderer.playlistTextPointSize` uses its own `playlistCellToPointSize` (0.9) instead, so
`auto` on a small skin draws 9.9pt where it drew 8.8, and Big Bento's 18px cap draws 16.2 where it
drew 14.4. Two things fix the constants in place:

- **0.9, not 1.0**, because `playlistRowHeight` is the same cell plus 10%: at 1.0 an 11px cell draws
  an ~12.7px line into a 12px row and the descenders meet the row beneath. `WinampModernB130Tests`
  checks the line against the row across the whole range `auto` can reach.
- **A playlist row's text rect has no vertical inset** (`playlistTextRect`, PR 654, 2026-11-01).
  `drawSurfaceText` hangs the line from the rect's top and clips to it, and the line above is sized to
  the whole row, so the 1px inset the rows used to take cut the descenders off at every Text Size.
  `WinampModernB130Tests` measures where the descenders end inside that same rect at every
  `WinampModernTextScale` case; it used to check a copy of the row height and passed over the cut.
  (The colour-theme list draws at a fixed 9pt and keeps its inset.)
- **The 0.8 does not move.** It is measured against a skin's own reference render and governs every
  `<text>` the skin declares. Fixing a host surface by retuning it would break the corpus to fix the
  playlist.

The order matters for anyone re-deriving this: the double conversion had been there all along and was
invisible, because the monospaced system font's x-height at a given point size is far larger than
Arial's. Fixing the face is what made the size look wrong.

#### The unresolvable case is not monospaced either (B131)

The same substitution now answers a name the skin **stated** that could not be produced, and the
monospaced fallback is gone from `resolvedFont` entirely. It had been defended as a diagnostic; it was
not one, on three counts:

- **Nothing recorded it.** `WalDiagnostics` had exactly one font code, `fontSizeExceeded`. The only
  reader of the "diagnostic" was a person looking at the skin, and what they saw is indistinguishable
  from a skin that asked for a fixed-pitch face on purpose (Monaco resolves, and must keep resolving).
- **It is not what Winamp does.** GDI substitutes for a name it cannot match and returns a
  proportional face. It never hands back fixed-pitch.
- **It is not rare.** Measured 2026-09-05 across the 73 `.wal` files: **25 declare a `<truetypefont>`
  whose file is absent** (38 distinct targets — the whole cPro family's `font.ttf`, `SUPERGLU.ttf`,
  `micross.TTF`), and **34 distinct `font=` names do not resolve on macOS**, among them plain Windows
  families (Calibri ×4 skins, Segoe UI, Century Gothic, Lucida Sans Unicode) and Windows font
  *filenames* written where a family belongs (`ariblk`, `micross`, `trebuc`, `UNVR67X.ttf` ×5). A
  third of the corpus was drawing its display text in a console face to raise an alarm nobody
  received.

So the alarm moved to `.unresolvedFont`, a `warning` (the string still draws), and the face became
`WasabiTextMetrics.substituteFamily` — the same Arial the undeclared list font takes, asked for by
that name so the two defaults cannot drift apart.

**Two failures land in one branch, and they are different reports.** A skin that declared a
`<truetypefont>` whose file never made it into the archive resolves a definition with **no
`logicalFile`**, so it falls *past* the guard into the plain-family branch. Reported naively that
reads "you named a font nobody has", which is the opposite of what happened and is the commonest case
in the corpus. `resolvedFont` re-checks the definition's kind to tell them apart.

> **A caveat on those counts, and it cashed in.** The sweep matched declared ids by literal string
> over `*.xml` only, so some id-shaped names in it may resolve at runtime by a path the sweep did not
> walk — several look like Wasabi *standard-framework* ids we do not ship (`wasabi.font.default` ×5
> skins, `wasabi.button.font` ×3, `component.title`, `studio.component.statusbar`), which would be
> our gap and not the skin's. The Windows-family and filename cases are certain, and became **B132**
> (filename→family map, fixed). The `@SKINSPATH@` cases were filed as **B133** and were the caveat
> coming true: they *do* resolve, and closing B133 cost a load of the whole corpus to find that out.
> See below.

#### A declared font path is resolved like any other resource (B133, not a defect)

`<truetypefont file=>` goes through `WasabiSkinInitializer.resolveSkinResource` →
`WalVirtualFileSystem.resolve`, the same expansion a `<bitmap>` or an `<include>` takes, lazy sibling
mount included. So an **overlay** skin's `file="@SKINSPATH@/<Base Skin>/fonts/…"` resolves through the
base archive whenever the base is installed — which it must be anyway, or the skin's includes fail
first with `missingRequiredMount`. Measured 2026-09-05 by loading all 73 installed `.wal` files and
asking `WasabiTextMetrics.font(identifier:size:)` for a face: both Big Bento Modern Light editions
produce `Oxygen-Regular`, `Swiss721BT-BoldCondensed` and `Swiss721BT-LightCondensed` from the base
skin's `fonts/` directory.

The three macro references in that family that *don't* resolve are the skins' own errors, and the
**base skin has the same ones** — the tell that it was never an overlay problem. All four archives
declare `swis721ltcn_bt.ttf` and none ships it; the W10 Light edition alone transposes its own
directory (`Big Bento Modern/fonts Windows 10 edition` for `Big Bento Modern Windows 10
edition/fonts`) while its non-Light sibling writes it correctly. Both draw in the B131 substitute,
which is what Winamp does with them too.

**Do not extend B132's filename→family map to a missing `file=`.** Tried against all 14 such
declarations in the corpus (`SUPERGLU.ttf`, `player/Beware.ttf`, `font/calibrib.ttf` ×4, `VGA.ttf`,
`HATTEN.TTF`, …) it recovers **zero** installed faces, and the one family-shaped `file=`
(Itemskin's `<truetypefont id="digiface" file="Arial">`) already lands on Arial because Arial is the
substitute.

The sweep, which prints the produced face rather than the resolved path:

```swift
let loaded = try WinampModernSkinLoader(engineStore: .shared).load(from: wal)
let metrics = WasabiTextMetrics(loadedSkin: loaded)
for def in loaded.runtime.resources.definitions where def.kind == "truetypefont" {
    print(def.identifier ?? "-", def.attributes["file"] ?? "-",
          def.logicalFile == nil ? "UNRESOLVED" : "resolved",
          metrics.font(identifier: def.identifier, size: 12)?.fontName ?? "nil")
}
```

Two things not to undo: **a skin that genuinely names a monospaced face still gets one** — the
substitution only fires when nothing resolves — and the host's own request for the substitute family
is **not** filed against the skin, since a system without Arial is our problem.
