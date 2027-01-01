# MAKI scripting

Reference for the `winamp-modern-skin-guide` skill: the bytecode VM, script-built UI, rotary maps, and the host data scripts read.

### MAKI

`MakiBytecodeParser` reads the `FG` compiled-script format (classes, methods, typed
variables/constants, bindings, instructions); `MakiInterpreter` executes it. The opcode surface is
**demand-driven** — opcodes were added because a measured target skin needed them, and unsupported
opcodes **fail closed** rather than becoming silent no-ops.

A missing method aborts only the script event that hit it — the rest of the skin's scripts still run
and the failure is collected into the compatibility report. It cannot be finer-grained than that:
call sites carry no argument count, so without a signature the stack cannot be unwound.

**"Only the event that hit it" is not a small blast radius when the event is `onScriptLoaded`.** A
skin does its wiring there: a script that aborts on its third line never places the widgets its last
forty lines position. Big Bento Modern (B36/B37) is the worst measured case — one unimplemented
method, `System.getSettingsPath()`, appeared near the top of 23 of its `onScriptLoaded` handlers
(the skin probes `<settings>/WACUP_Tools/koopa.ini` to see whether it is running under WACUP), and
those 23 aborts were the single cause of *five separately reported rendering defects*: a menu bar
whose five items drew on top of each other, an album-art panel that stayed black, empty time
readouts, a WACUP logo drawn over the Winamp one, and a search panel that never hid itself.

The lesson for triage: when several unrelated-looking surfaces in one skin are all wrong,
`RENDER_SCRIPTS=1` and read the `failed=` column **before** measuring any of them. Five symptoms with
one cause is the normal shape here, not the exception — and each of the five would otherwise have
been chased as a widget-layout bug. Implementing `getSettingsPath` then surfaced three more methods
that had been masked behind it (`getAutoHeight`, `getGuid`, `scrollToPercent`); expect to iterate.

A program the parser cannot read at all is dropped the same way (Phase 35): `WinampModernScriptRuntime`
records its diagnostic and keeps the programs it *could* read, rather than failing the skin. One
unreadable script used to cost the whole skin — which is how `Overdrive_2` stayed invisible after its
include defect was fixed.

**Two MAKI layouts share one version word.** A pre-5.0 `mc.exe` wrote `0x0403` files that differ from
the modern form in two ways, and nothing in the header distinguishes them — `Overdrive_2` ships four
ordinary programs and one of these (`scripts/seek.maki`, 2001) side by side:

| | modern | pre-5.0 |
|---|---|---|
| class GUID table | `count`, then `count`×16 bytes | **absent** — the count is not written either; the method table follows the header word directly |
| variable record | 14 bytes, trailing `global` + `system` | **13 bytes**, that pair replaced by one `object` flag |
| the System object | the variable with `system=1` | variable **0** (the first one a MAKI program declares) |

`MakiBytecodeParser` tries the modern reading and **retries** in the legacy one when it fails, so a
genuinely corrupt file still reports its own error. With no class GUIDs, a call dispatches on its
*name* (which the interpreter already does for an out-of-range class index) and `MakiProgram
.classGUID(atIndex:)` tells a `PopupMenu` from everything else by the method names declared against
the class — everything else becomes a generic dynamic object, which is what a `Map` needs anyway.

> **Gotcha:** `MakiInterpreter.dispatcher` is `weak` (the runtime owns the dispatcher). If you
> construct an interpreter in a test with a temporary dispatcher, it deallocates immediately and
> `execute` silently returns at its `guard let dispatcher` without running an instruction — the test
> then passes for the wrong reason. Bind the dispatcher to a local first.

Extending the API: one `table.add("name", arity) { runtime, call in … }` in the receiver's
method table (`systemMethods`, `guiStateMethods`, `dynamicMethods`, … — a `static let` beside the code
it calls). The arity is declared beside the body, and `signature(for:)` is derived from the tables, so
the two cannot drift (B243). Names are lowercased. A name another table already declares takes the
**same** arity there — the interpreter unwinds by one arity whichever body answers, and
`WinampModernB243Tests` fails on a mismatch; a verb that means something else on one class is gated
with `on: MakiClassGUID.<class>` — which gates the **arity** only; the body runs for whatever
reaches its table, so a table a kind of object owns is asked only for that kind (`guiKindTables`). A
new table joins a dispatch list (`systemFamilies`, `guiKindTables`, `guiFamilies`,
`dynamicFamiliesBeforeInit`, `dynamicFamilies`), and `tables` reads the arities off those lists; a
table written for another receiver joins one with `pulledBack(_:)` (`classicProFileMethods` answers a
script-made object as it answers `System`). Only the four whole-receiver tables `invokeTraced` names
(ColorMgr, PlEdit, MLPlaylists, PopupMenu) are listed in `tables` by hand. A body answers nil to pass the call to the next table that declares
the name (the `GuiObject` families run in `guiFamilies` order). Bodies are static closures: reach the
runtime through `runtime.`, the call through `call.arguments`, `call.object`, `call.program`, and
spell the type out (`WinampModernScriptRuntime.x`) — `Self` is not available in a stored property's
initializer. Add a regression test with each method.
Use the measured-demand signal rather than porting reference stubs blindly — see
[Debugging](#debugging-a-skin) below.

> **Gotcha:** a method with a table entry but a stubbed body is **invisible to
> the compatibility report** — it looks implemented and returns a plausible value. `newgroup`
> returned `.null` this way, and the report showed zero script findings while the entire Winamp
> Modern window body was missing. If you cannot implement a method, leave it out of the tables
> so the demand tally records it.

> **Gotcha:** the blocking list is a **queue, not a set**. Each method you add lets its script run
> further and reach the next thing it needs, so the report after a fix names methods the report
> before it could not have known about. cPro-Bento took three full rounds (9 methods → 4 → 0).
> Re-measure after every change; never work down a static list.

> **Gotcha: a float constant is two 16-bit halves, and the high half must be widened before it is
> shifted.** `(0x80 | (initial2 & 0x7f)) << 16` on a `UInt16` shifts the implicit leading one and every
> stored bit clean out of the word and leaves only `initial1`, so **every** float and double in every
> script decoded to a fraction of its value. Nothing failed and nothing was reported: Love is War
> Miku's volume step (2.55 of 255) arrived as 0.003, so the buttons ran their whole handler, called
> `setVolume`, and moved the level by nothing. Scripts reach for floats rarely enough that this
> survived every phase — assume any *arithmetic* result is untested until a skin has been watched
> doing the arithmetic.

> **Gotcha: an integer constant is the same two halves, low half first.** It read only `initial1`
> until 2026-10-17, so any constant above 65535 lost its high half: ONYX V2's one-hour test
> `getPlayItemLength() < 3600000` compared against **61056**, every track over a minute took the
> skin's long-time branch, and that branch called the then-missing `integerToLongTime` and aborted the
> seek handler. A corpus scan of every integer constant with a non-zero high half found only real
> values (600000, 3600000, 36000000, 43200000, 99999, 1000000), so the high half is never junk.
> Pinned by `WinampModernOnyxV2Tests`.

MAKI's casts are System methods (`System.Integer(v)`, `Float`, `String`, `Boolean`), and a script
reaches for them wherever it mixes a float with an int-typed API — which is exactly where the volume
path runs.

**Division is IEEE and never aborts (B65).** Opcode 67 is always a real divide, so a zero divisor
answers ±infinity (NaN for 0/0), reports a `[warning] invalidScript MAKI division by zero.` through
`MakiMethodDispatching.report`, and the handler runs on. Before this it threw and took the handler with
it: 6 corpus skins lost a handler that way (Shield_Amp and Ebonite's `OneDirectionText`, Ebonite's
`SC-Cover`, four cPro2 skins' InfoViewer). A store into an Int clamps through `integerValue`, so an
infinite `Delay` becomes `Int32.max`: a timer armed with it is a timer that never fires. That is
the *script's* arithmetic, not a defect of the divide. Integer modulo (68) has no IEEE answer and
still fails closed.

**Opcodes are exercised at the same rate as methods** — that is, barely, until a script gets far
enough to use one. `delete` (opcode 97) consumed its operand for eight phases before anything reached
it. `delete obj` is an **expression**: the compiler emits `push; delete; pop`, so the opcode must
leave the value for the statement's own discard pop. When you first unblock a batch of scripts,
expect the *next* failure to be an interpreter bug rather than a missing method.

**A parse failure is worse than a runtime one** — it kills the whole skin, not one event. Opcode 104
(dynamic `Member` access) carries an immediate shaped like a variable record's first two bytes: a
type offset, then an "is object" flag. `Member GuiObject Tab.left;` therefore compiles to
`0x0100 | classIndex` (265 in ClassicPro's `CproTabs.maki`), which read as a plain value kind is an
"unknown value type" and fails the parse. Object members carry their class GUID through to the
member's storage.

#### Script-built UI: `onSetXuiParam` and `System.newGroup`

Winamp Modern's window frames are **hollow XML**. `Wasabi:MainFrame:NoStatus` ships only titlebar and
menubar chrome; the entire client area comes from its `content=` param at runtime:

1. The object is created from the groupdef, and its script (`standardframe.maki`) is bound to it.
2. `onScriptLoaded` fires (a **System** event) and the script caches `getScriptGroup()`.
3. Each XML attribute the **object itself does not answer** is delivered as
   `onSetXuiParam(name, value)`.
4. The handler for `content` calls `System.newGroup(id)`, which expands that groupdef as a child of
   the calling script's own group; the script then positions it with `setXmlParam`.

Three ordering rules make or break this:

- `onSetXuiParam` is a **System** event, not a GUI-object event, and each XUI instance has its own
  program instance. Dispatch it only to programs whose `ownerID` is that object, or one frame's
  `content` reaches all of them.
- It must run **after** `onScriptLoaded`. The handler binds to the script-group variable that
  `getScriptGroup()` populates during `onScriptLoaded`; dispatched earlier, no binding matches and
  every param is silently dropped.
- **Each owner is configured before the next one starts** (B71). Wasabi builds an object completely —
  script loaded, then params — before it creates the next one in the document, so a layout's own
  `<script>` declared after a `<Wasabi:StandardFrame:* content="…">` finds the frame's content
  already built. `start()` walks the object-owned programs grouped by owner, in program order, and for
  each owner runs `onScriptLoaded` and then that owner's `deliverXUIParams(for:)`. Deferring every
  param to one pass after every `onScriptLoaded` (the old order) is wrong: Defix's detached visualizer
  declares `visrb2.maki` after its standard frame, and all eleven of its `findObject` lookups into
  `VISCON.component.gp` answered null, so Reattach and Random were dead. The corpus sweep of that
  change moved two other skins, both toward their own scripts: S7Reflex stopped drawing its `ST` and
  `MO` readouts on top of each other, and winampmodern566's titlebar streaks landed at the
  `padtitleleft`/`padtitleright` its frame hands `titlebar.maki`.
- A **skin-level `<scripts>` block loads last** — after every object's `onScriptLoaded` *and* after the
  params. It sits at the end of `skin.xml`, which is where Winamp reads it, and it is the one script
  that may assume the rest of the skin is configured. Defix's lays out its whole SUI tab strip as
  `label.getAutoWidth() + 20` per tab; run before the labels arrived as params, all five tabs came out
  at that bare 20px, stacked at the left edge.
- **A bracket is not a script group.** A `<scripts>` block *inside* a layout or group, and a `<group>`
  naming no `<groupdef>`, instantiate nothing of their own; a script declared in one belongs to the
  object the bracket sits in, and that is what `getScriptGroup()` answers (`WasabiSkinInitializer`,
  where scripts are owned). METASKINS-WooHoo-FER's playlist centred its logo on the zero-width
  wrapper's `getWidth()` and pushed it off the left edge, and its main layout's antennas never showed;
  WoopieAMP3's `title.maki` sits in `<group id="songtitle">` and `getObject`s the layout's transport
  and Thinger drawer, all null from the bracket. Only a top-level `<scripts>` block is skin-level.
  `getObject` itself stays subtree-only — widening it to the window (the `findObject` rule) was
  measured and rejected: cPro's `widgetsManager.m` asks each widget's group for `@uninstaller` and
  relies on the null, and wide it lit BrowserPro's uninstall button with Now Playing's.
- **Geometry never reaches the script.** Wasabi hands a tag's attributes to `GuiObject::setXmlParam`
  first and only scripts what that leaves unclaimed, which is why a XUI wrapper can afford to forward
  everything it is given straight to the control it wraps. ClassicPro's `ModernSongticker.maki` is
  exactly that shape: it names eight `id_*` params it uses itself and pushes every *other* one onto
  the `<SongTicker fitparent="1"/>` inside its group. Handed the group's own `x="25" y="78" w="-53"`
  as well — cPro Venus writes them on the `<ModernSongticker>` tag — it applied that box a second
  time inside the box it had already placed, and the song title left the display and landed over the
  playback buttons (B142). `WinampModernScriptRuntime.isConsumedBeforeXUIParams` holds the list, and
  it is geometry only: `font`, `align` and `color` reach the wrapper on purpose, because a `<group>`
  has no use for them and forwarding them to the text inside is the whole point of the tag. The same
  filter applies to a param a *script* writes (`deliverRuntimeXUIParam`), for the same reason.
  **`id` is claimed too** (2026-10-21), and so are our own `nullplayer.*` markers. cPro2 minimal's
  `<SC:OneDirectionText>` embeds a `<OneDirectionText id="sc.main.text">` whose script copies every
  param onto its `my.text.main`; handed the `id`, it renamed that text to a second `sc.main.text`,
  the `embed_xui` link lost it, and `sc_text.maki`'s `setText` landed on the empty wrapper — no artist
  or title. The SC objects themselves are the evidence for the claimed set: they take `mymove` and
  `ttip` precisely because `move` and `tooltip` never reach a script.
- **`notify="key,value"`** on a group instance delivers `onSetXuiParam("key", "value")` even when the
  instance tag is `<group>`, not the XUI tag name. Lobe's Pledit uses
  `<group id="wasabi.standardframe.statusbar" notify="content,pledit.normal.content.group">` — the
  standard frame script needs `content` to call `newGroup`, but `deliverXUIParams` only sends
  attributes for XUI-tag instances. `notify` is parsed separately and fires on any object with scripts.

`<script param="…">` may carry Winamp's markup macros rather than a path. The expanded XML document
resolves `@HAVE_LIBRARY@` to `1` (we host a library surface) before initialization, and leaves
anything unknown untouched; the VFS is not involved. Defix's global script reads
`stringToInteger(getParam())` as "is there a media library?" and drops the tab when told there is not.
See [loading.md](loading.md) for the document-wide rule; four other skins use the same macro on a
container attribute instead of a script.

`WasabiSkinRuntime.instantiateGroup` performs the expansion (set by `WasabiSkinInitializer`, so
runtime growth shares the load-time VFS, limits, and object budget). Scripts declared inside the new
subtree are parsed and started via `startScripts(addedBeneath:)`, bounded by `maximumRuntimePrograms`
and by `WinampModernScriptStarts.maximumDepth` (a new subtree's `onScriptLoaded` may instantiate more groups;
ClassicPro nests two levels — the SUI builds the tab strip, which builds each tab).

**`newGroup` is only half of it.** Wasabi instantiates in two steps, and a skin that uses both needs
both:

```c
Tab tabI = newGroup("cpro.tab");   // created under the *calling script's* group
tabI.init(tabHolder);              // moved where it actually belongs
```

- `init(parent)` **reparents**. Treating it as a no-op left every cPro-Bento tab in the wrong parent,
  so each tab button's `setDispatcher(getScriptGroup().getParent())` addressed an object nothing was
  listening on — the tab strip had never worked in any version.
- The new subtree's own scripts must start on **attachment**, not on creation: a script's first act is
  to look around from its own group (`getScriptGroup()`, `getParent()`, `findObject`), and started
  before `init` it sees the wrong parent. Groups wait in `pendingRuntimeGroups`; one that never gets an
  `init` (Winamp Modern's frames simply leave theirs where `newGroup` put them) starts anyway once the
  outermost dispatch unwinds.
- That nested `onScriptLoaded` is dispatched to a **subset** of programs while the outer one is still
  on the stack, so the re-entrancy guard is keyed by dispatch scope as well as by (target, event) —
  otherwise the outer dispatch swallows it and every runtime-created control comes up unbound.
- **A subtree started mid-session is told what is playing** (B82). A script loaded with the skin hears
  the window's opening `onTitleChange`/`onPlay` from its first track update; one started later would
  hear nothing until the next track. So `startScripts(addedBeneath:)` ends by seeding the *new*
  programs only — `onTitleChange(current title)` when there is a title, `onPlay` when playing — once
  `hasStartedScripts` is set. Never skin-wide: `beat.m` resets its VU maximum on every title it hears.
  The measured case is ClassicPro's Now Playing widget, rebuilt on every NOW-tab click
  (`CustomObject` `groupid`), whose three `SC:FadeText` lines are filled only from `onTitleChange`.
  `onAlbumArtLoaded` is not seeded: it is sent when a cover finishes loading
  (`announceAlbumArtLoaded`, B479), not per track.

#### `GroupList.instantiate` — the list that builds its own entries

The **other** runtime expansion, and a different receiver from `System.newGroup`:

```maki
Group g1 = grplst.instantiate(param, 1);   // "1" here is the amount of times the group
Group g2 = grplst.instantiate(param2, 1);  //  will be instantiated
```

That comment is the author's own, in Big Bento Modern's `config_vscrollbars.m`. Three things it
settles, each of which a first reading of the call site got wrong: the second argument is a **count**,
not an index; the receiver is a `<GroupList>`, not a plain group; and the result is usually *not used*
— the call is made for its side effect on the list.

A `<GroupList>` is a **vertical stack**, and the two things a groupdef cannot carry have to be stamped
onto each entry as it is added:

- **Width.** The entries declare `h=` and no `w=` at all, because the list is expected to size them.
  Left at its markup geometry an entry is zero-width — and its own contents, which are relative to it
  (`w="-203" relatw="1"`), are *negative*, not small. Each entry is set to `x="0" w="0" relatw="1"`.
- **Top.** Every entry would otherwise land at `y=0` and cover the one before it. The offset is the
  sum of the earlier entries' **declared** heights. Declared, not resolved: they are stacked before
  any layout pass has run, so a resolved frame exists for at most what is already on screen, and it is
  the declared number the author sizes the page around — the same number the page's scrollbar script
  compares its `param`'s third token against to decide whether to show itself at all.

Everything else is `newGroup`'s machinery unchanged: `instantiateGroup` does the expansion, the new
subtree's scripts wait in `pendingRuntimeGroups` and start on attachment, and the count is bounded
(64) on top of the shared object budget because it is skin input.

**This is how a WACUP-era skin ships its options.** Big Bento Modern's nine config pages and its SUI
equalizer tab are each an empty `<GroupList>` plus a scrollbar in XML; every control on them lives in
a `…part1` / `…part2` groupdef that one script expands here. Before the method existed the pages had
no content and the whole four-variant family reported compatibility level `unsupported` although it
drew perfectly well. Expect a cascade behind it (`getApplicationPath` was the next domino): a page
that has never been built has scripts that have never run.

#### Binding a host singleton by class GUID

`System` is not the only global a skin's `std.mi` declares. `PlEdit` (the playlist editor) and
`ColorMgr` (the colour-theme manager) are system-flagged globals of their *own* classes, and the
engine binds them by class GUID rather than by the names they answer to. Four things make that work,
and each of them is a way to get it silently wrong:

1. **`MakiClassGUID.runtimeBound` is a carve-out, not an allow-list.** The parser seeds a
   system-flagged global with the `System` object *unless* its class is in that set, in which case it
   leaves it null for `seedHostSingletons` to fill. Forget the carve-out and the global keeps the
   System object: every call on it falls through to `invokeSystem`, reports the method unsupported,
   and aborts the handler.
2. **The stored constant is the canonical form; the *input* is the raw one.** `signature(for:classGUID:)`
   receives the class table's raw value and folds it itself. `MakiClassGUID.canonical` is an
   **involution** — folding an already-folded constant hands back the raw form — so comparing against
   a pre-folded value matches nothing, and matches nothing *quietly*.
3. **The GUID the interpreter passes is the method's *declaring* class**, not the receiver
   variable's. That is what makes a short verb bindable at all: `apply` can be given an arity because
   it is gated to `GammaSet`, and a method of the same name on another class still gets `nil`.
4. **Gate the name even when the corpus says it is unique today.** `apply` appears on exactly one
   class across the installed skins; registering it globally would still be wrong, because a wrong
   arity is the one error the interpreter cannot recover from — it leaves values on the stack and
   desynchronises everything after the call. Fail-closed costs one handler; a wrong arity costs the
   rest of the program.

To find the GUID: dump `program.classes` and the `isSystem`/`isGlobal` variables of a program that
calls the method. The class table is binary, so `strings` on the `.maki` shows the method names and
never the GUIDs.

`ColorMgr.getGammaSet(name)` hands back a `GammaSet` carrying only that name; `apply()` on it routes
through `themeSwitchRequested` — the same route `System.setColorTheme` already takes, deliberately,
so the two cannot disagree about the active theme. A name the skin does not ship is answered with the
object anyway and `apply()` is inert: refusing at `getGammaSet` would abort the caller's whole
handler over one bad name.

#### Rotary controls: `Map`

A `Map` is a bitmap the script samples rather than draws: `getValue(x, y)` returns the pixel value at
a point (MMD3's `map.png` is a 44×44 grayscale sweep of the knob's angle) and `inRegion(x, y)` says
whether the point is on the control. `new Map` and `new Timer` produce the same kind of dynamic
object — class GUIDs are not in the archive — so an object becomes a map on its first `loadMap`.
Knob scripts mix `getMousePosX()` with the x/y of a mouse event in one expression; the cursor is in
screen space (*The screen model moves whole*, below), so only its differences are meaningful there.

**The two are not the same space, and that is why the expression exists.** `getMousePos*` is
screen space; a mouse event's x/y are relative to the **receiver's parent** — the same origin
`getLeft()`/`getTop()` answer from. Every rotary control in the corpus is written that way:

```c
// LOBE and Rika, in the handler itself:
float v = map.getValue(x - anim.getLeft(), y - anim.getTop());   // → the object's own pixels
// mmd3, shipped as source in scripts/volumebasstreble.m:
WinX = getMousePosX() - x + Volume.getLeft() + (Volume.getWidth()/2);   // → the knob in cursor space
```

`getMousePosX() - x` is the parent's origin, which is the conversion mmd3 needs and the reason the
subtraction is written at all. Sending the canvas point made LOBE's seek dial sample (213, 26) of a
48×35 map — zero everywhere — so its dial seeked to 0 and its volume strip set 0 (B30, 2026-08-21;
Styx's volume knob was the same). mmd3's own knob group is at (0, 0), which is why the two
conventions agreed there and this survived 50 phases. Converted once, in
`WinampModernScriptRuntime.pointInEventSpace`, which the view, the `RENDER_CLICK` probe and the
interaction sweep all call — until 2026-10-21 each harness kept its own copy, so neither could see a
change to the rule.

**An XUI widget is not a space of its own to a script outside it.** When the receiver's parent is a
`<groupdef xuitag=…>` instance whose own script is not the listener, the space climbs past it to the
first plain group or listening script's group (`mouseEventSpace`). Alpha Media Player X5's slider
channels are a `main.c` layer inside an `amp:channel.v`, and its player script clamps `y` to the
channel's top **in the player group** (`128…546` for volume); told the widget-relative point, bass and
treble pinned at their top and volume landed 128px off the press. The first fix went further, to the
listening script's group whatever lay between, and the interaction sweep caught it on JRS: its
layout-level knob script reaches its knobs through a plain nested group and subtracts `getTop()` inside
it, so the layout point put every press 113px off the knob's map. A **plain** group stays the space
whoever listens; a widget's own script still hears the widget's space.

**The screen model moves whole (B357, 2026-11-03).** `System.getMousePos*`, `clientToScreen*` /
`screenToClient*`, the viewport, `popAtXY` and a hosted container's **or layout's** `getLeft()`/
`getTop()` all answer in screen space — top-left points on a display (`winampScreenOrigin`): the
cursor on the player's, a window's origin on that window's, the viewport on `NSScreen.main`'s (the
key window's), which agree while the player is on one display — because skins do arithmetic across them. Moving one alone breaks the rest:
B123 (archived) measured multipass's drawers inverting with only the cursor moved, and B357's first
cut moved only `clientToScreen*`, which left Xenon's tray-close test (`getMousePosX()` against
`d2.clientToScreenX(…)`) reading 278 against 762. A knob that subtracts a mouse event's x from
`getMousePosX()` (mmd3) uses only cursor differences, so the origin cancels. The one script that adds
a layout's origin to an *in-canvas* position — multipass's `newGroupAsLayout` colour-themes group,
`resize(layoutMainNormal.getLeft() + 54, …)` — is a real window in Wasabi and an overlay here, so
a geometry write on that group (`resize` or `setXmlParam`) takes the owner window's origin back out (`floatedGroups`). With no host (the
harness) a layout still answers its declared or resolved origin.

A `Map` is also a general **image-inspection** object, not only a knob lookup: `getWidth`/`getHeight`
size things from artwork, and `getARGBValue(x, y, channel)` reads whole pixels — ClassicPro derives
its visualization colour bands this way (`colorbandpeak="r,g,b"` from channels **2, 1, 0**, i.e. the
index is BGRA). And `loadMap` takes **either a resource id or a VFS path**; ClassicPro's "is the
plugin installed?" probe is the path form (a 1×1 `installed.png`, checked with `getWidth() != 1`).
Supporting only ids made cPro-Bento conclude the engine was missing and try to switch skins.

#### Asking a skin what it actually shipped

Engines are written to run against skins that omit optional pieces, and they ask two questions:

- **`isInvalid()`** — is this object real? True for a null receiver *and* for an object whose declared
  bitmap never resolved. ClassicPro probes for optional artwork by declaring a hidden layer over it
  (`<layer id="read.bg.left" image="player.left.alt" visible="0"/>`) and asking that layer. Answering
  "valid" for a skin that ships no `mainframe_lr.png` sent `player.maki` on to swap the window frame
  over to bitmaps that do not exist — visible as holes punched through the window's edges.
- **`getCurCfgVal()`** — the value of the config attribute the object is bound to via
  `cfgattrib="{GUID};Name"`. The GUID is the section key, the same addressing `getItemByGuid` uses.
  `getXmlParam("cfgval")` on a bound object answers the same value (B279): NEO's and Ashen's
  `shuf_rep` read it, not `getCurCfgVal()`, and as markup it was always `""`.

#### Winamp's own preferences answer Winamp's defaults

A skin may read a preference **Winamp** registers, not one of its own: `getItemByGuid` addresses
the item, and nothing in the archive ever calls `newAttribute` for it. Winamp registers these at
startup, so an unset one there reads its default, never `""`.
`WinampModernConfigBridge.hostDefault(section:key:)` is that table, consulted by
`ConfigAttribute.getData` when the store has no value. The GUID is matched case-insensitively,
because the corpus spells `{9149C445-3C30-4e04-…}` both ways. It answers exactly one entry today:

| Item | Attribute | Answer | Source |
|---|---|---|---|
| *Skins and UI Tweaks* `{9149C445-3C30-4e04-8433-5A518ED0FDDE}` | `Text Ticker Speed` | `"0.333333"` | gen_ff `wasabicfg.h` `DEFAULT_TEXTSPEED 1.0f/3.0f`, stored through `%f` (`StringPrintfW(double)`) |

Shield_Amp's and Ebonite_2_1's shared `OneDirectionText` sets its step to `20/stringToFloat(value)`,
which is 60 ms (B148). The same item's `Enable desktop alpha` now answers `"1"` (B331, 2026-10-30):
every NullPlayer window is truly translucent, as `isDesktopAlphaAvailable()` already says, and Xenon's
`eq.m` paints an opaque `eqfakedta` rect over its round Equalizer whenever the preference is not `1`.
41 gold+silver skins read it (`unzip -p` grep for `Enable desktop alpha`).
`Enable tooltips` stays **unanswered**: nothing here asks for it. Xenon asks by item *name*
(`Config.getItem("Skins and UI Tweaks")`), so that one entry carries an `itemName` and answers both
spellings; the stores stay separate and `Text Ticker Speed` is still answered by GUID only. Both
widenings moved HALOAMP's, GlassAMPfinal's and MoonLight's library windows (HALOAMP 200x152 to 521x329:
its `attribs.m` mirrors `Enable tooltips` between the two spellings), which no measurement says is
right. Add an entry only with a measured reason, never a guess.

#### `Timer.setDelay` re-arms a running timer; `getDelay` answers it

Wasabi's `STimer::setDelay` re-arms a started timer at the new delay, and `getDelay` returns the delay
as set (`Src/Wasabi/api/script/objects/timer.cpp`). Skins change pace from inside their own
`onTimer`. `OneDirectionText` starts on its `firstdelay` (1000 ms on Shield_Amp) and switches to the
60 ms step on the first tick, when `getDelay() == FirstDelay`. `getDelay` was unimplemented, so that
tick aborted before it moved anything. A timer's `onTimer` is dispatched with `try?`, so **the abort
printed nothing**: `CALL_TRACE` showed the handler's last call and then the next tick. `setDelay`
also only stored the value, so the step would have stayed at one pixel a second (B148). Wasabi's
default delay is 1000 ms; ours is still 5000 for a timer `start`ed without one. No corpus skin
has been seen to depend on it.

#### Monitor dimensions are logical desktop coordinates

`System.getMonitorWidth()` / `getMonitorHeight()` answer the whole display containing the skin's
**player window**, not unconditionally `NSScreen.main`. That distinction is observable as soon as the
player moves to a secondary display: Big Bento uses the width to size its right-side playlist and
uses both dimensions for notifier placement.

The values are AppKit **logical screen points**. Do not multiply `NSScreen.frame` by
`backingScaleFactor`; Retina backing pixels are a rendering detail and would put the monitor in a
different coordinate space from the runtime's other desktop values. This is separate from a view's
canvas coordinates: mouse/object geometry remains in skin pixels and UI Size is applied at the view
boundary. A System monitor call has no GUI receiver from which the runtime can discover a window, so
`WinampModernMainWindowController` supplies the active player's screen through
`monitorSizeRequested`; the runtime's `NSScreen.main` lookup is only an unwired/headless fallback.

MAKI exposes signed integers, so fractional AppKit dimensions floor, non-finite or non-positive
values become zero, and oversized values clamp to `Int32.max` rather than trapping during conversion.

#### Track metadata the skins actually read

Skins do not call dedicated bitrate/sample-rate APIs. `songinfo.maki` lowercases
`System.getSongInfoText()` and pulls values out around the literals `kbps`, `khz`, and the channel
words. The units must be **attached to the number** (`320kbps`, `44.1kHz`) — a space between them and
the fields stay empty. The rate is kHz to **one decimal**, spelled `kHz` (B283): skins compare the
whole string to `"1411kbps stereo 44.1kHz"`, the stock parser cuts the token at its `.`, NEO slices a
7-character rate field off the end, and Logicallity's and The_Music's screenshots read `44.1KHZ`.
classicPro reads it back with `stringToInteger("44.1")`, so `stringToInteger` takes the leading
integer and ignores the rest (`"44.1"` → 44, `"abc"` → 0), as CardiumII's `44100 HZ` also needs.
`WinampModernHost.songInfoText` builds this; `trackDisplayTitle` supplies the
`"Artist - Title"` a song ticker shows (`trackTitle` alone drops the artist).

A skin reads that string through a `<text display="songinfo">`, so that binding must carry
`songInfoText` and not the artist/album, or its KBPS/KHZ fields stay empty however good the parse is.

For the *per-field* tags — the ones a file-info panel prints a line each for — a skin calls
`System.getPlayItemMetaDataString(key)`. That table lives on the host
(`WinampModernHost.playItemMetadata(forKey:)`) and is documented once, in
[compatibility/maki-surface.md](../compatibility/maki-surface.md). Two things to carry away before
you go there: `""` means "hide this line", so an unanswerable field must never get a placeholder;
and everything past title/artist/album comes from the **library row** for the playing file, because
a `Track` does not carry them. That is also why a skin can show a full panel for a local file and a
four-line one for a Plex stream without anything being broken.

A `songticker` carries no `text`/`default` attribute — its content **is** the current track, and it
scrolls by default. `ticker="bounce"` slides to the end and back; any other enabled value scrolls
continuously and is drawn twice with a gap so it never blanks between cycles. Both the TrueType and
bitmap-font paths share `tickerMotion(for:overflow:textWidth:)`.

#### `getAutoWidth()` / `getAutoHeight()` measure the string; they never read the box back

A `<text>` carries two different sizes — the **box** it was declared with (`w`/`h`, often
`relatw="1"` and therefore its parent's) and the **line** its string occupies. `getAuto*` is the
line's, always, and answering with the declared attribute instead is a feedback loop waiting for a
skin that sizes a container from a label inside it. Big Bento Modern is that skin: `tabcontrol.maki`
sets each SUI tab to `4 * label.y + label.getAutoHeight()` where the label is declared `h="60"` inside
a 60-tall tab, so the declared height fed itself back in and every tab came out 96 — icons stretched
1.66×, strip drifting 37px per tab (BB24). The order for both is: an `autowidthsource` /
`autoheightsource` object first, then — for `text` and `songticker` — the measurement, then the
declared attribute and the artwork for everything else. A **group** still answers from its declared
size; only text objects measure.

**The stock skin is the second instance, and it was invisible for eight phases.** Winamp Modern's
titlebar centres its title and sizes the two streaks either side of it from
`title.getAutoWidth()`, where the title is declared `w="50"` and carries a *different string in every
window* (`WINAMP`, `VISUALIZER`, `VIDEO`, `:componentname`). Every window was laid out as though its
title were 50px wide; the playlist's is 75. Nothing looked broken — the streaks flanked a plausible
box — which is the shape to expect from this defect: a fixed `w` on a text object is usually a
placeholder, and a layout built on it is wrong by however far the string misses it.

**`fontsize` *is* the line height.** Winamp hands that number to GDI as the font's cell height, so a
script reads back exactly the number the skin wrote — not a value derived from the face's metrics.
CoreText's ascender−descender+leading for the same label answers 25 against Winamp's 24, which is
invisible in one control and a pixel of drift per tab in a strip of seven. The point size the
*drawing* uses is the other number, 0.8 of this one (`pixelHeightToPointSize`), because the em GDI
renders inside that cell is smaller than the cell. `WasabiTextMetrics.pixelHeight(of:)` and
`pointSize(of:)` are the two, and a bitmap font answers from its own `charheight + vspacing` before
either.

#### What a text object shows: `setText` beats `display=`, and `setText("")` gives it back

Four things can answer for one `<text>`, and the order between them is the whole rule.
`WasabiTextMetrics.content(of:host:)` resolves it, and every reader goes through that one function —
the renderer, `getText()`, `getTextWidth()`, `getAutoWidth()`:

1. **The playlist status line** (`id="PE_Info"` or `display="PE_Info"`) — always the host's line.
2. **`setAlternateText`**, while it is non-empty.
3. **`setText`**, while it is non-empty.
4. **`display=`**, else the XML `text`/`default` literal, else `alternatetext` as a placeholder.

Rule 3 is the one that is easy to get wrong, because in Winamp there is no precedence at all: a
`display=` binding *writes* the object's text when its value changes, so whatever was written last is
what shows. Resolving the binding live on every draw instead — which is what this engine does — makes
the binding win forever unless a script's write is allowed to outrank it. **B39** was that bug. Big
Bento Modern declares `display="SONGNAME"` on all 17 of its `Bento:InfoLine` objects *purely so
`ticker="1"` works*, says so in the markup (the "Victhor trick", `xml/player-normal-mcv.xml:378`), and
fills each line from `fileinfo.m`; every line drew the song title, which reads on screen as a repeated
title rather than as a broken panel.

**The revert half is not optional, and it is the commoner pattern.** A sweep of the 36 skins then installed
found 13 that call `setText` on a display-bound object, and most are a transient readout laid over the
songticker — MMD3's SEEK/VOLUME/BASS/TREBLE, Styx's and Ebonite's seek and volume overlays,
BLAKK's stick — taken back down with `setText("")` a moment later.

**A non-empty override stands until the script clears it — it does not expire when the bound value
moves.** That is deliberate and the corpus decided it: micro's `oldtimer.m` overrides a
`display="time"` timer every 20 ms to draw the old Winamp `00:00` format, and Ebonite's `clock.m` puts
a wall clock over the same binding while stopped. An expiry-on-change would flicker both between two
formats. Nothing gets pinned to a stale value in exchange, because every non-reverting writer in the
corpus rewrites on the next track change (Anaheim's `metadata.m`, Nokia's `display.m`, both from
`onTitleChange`).

The override lives on `WasabiTextMetrics.scriptTextKey` — its own key, not a Wasabi attribute name —
for the same reason `scriptAlternateTextKey` does: a skin must not be able to declare an override in
markup, where `text=` keeps its own meaning as the literal an unbound object draws. `setText` writes
the XML attribute too, so anything reading it directly (a `<Wasabi:Button>` label) still follows the
script.

#### `onTextChanged` is how a skin learns a host readout moved

Winamp's `Text` raises `onTextChanged(newtext)` whenever its content changes, and skins use it as the
*only* signal that a host-supplied value is worth re-reading. A skin may put no logic in `onTimer` at
all and still update constantly.

`WinampModernScriptRuntime.refreshBoundText()` polls the objects whose content comes from the host — a
`display=` binding, a `songticker`, the playlist status line — and raises the event on the ones that
moved. The window controller drives it from its host-state hooks (track change, playback state, the
clock tick), which is exactly when a bound readout can change. Literals are deliberately excluded: a
`<text text="Add">` cannot change, and firing for one would be a lie.

The **first observation of real content fires too**. Winamp raises the event when a readout goes from
nothing to something, and a skin whose readouts are written only from this handler has no other way to
learn its opening value — seeding silently (the first thing this code did) meant a queue that was
already populated before the first poll never produced a change, so the readouts stayed blank for the
whole session. Empty content still says nothing.

**Why this matters more than it looks:** Defix's playlist box writes its `Items:` and `Time:` readouts
from a subroutine whose only caller is `onTextChanged`. Reading the disassembly carelessly makes it
look like `onTimer` work — the two handlers are adjacent, and `op25` is a **call** into the shared
block, not a jump within one handler. Undispatched, the whole readout was unreachable code.

**A *script's* `setText` raises it too, and the poll is not the only source (B141).** Winamp raises the
event from inside `setText`, so a skin can drive layout off a string it wrote itself. ClassicPro's
file-info drawer is the measured case: every row is a `<Text id="label">` beside a `<Text id="text">`,
both declared at `x="0"` and stacked on purpose, and `infoline.maki` measures the label and shifts the
value clear of it from `label.onTextChanged` alone — where the label's own string arrives as an XUI
param, i.e. through `setText`. With no dispatch the handler never ran and every row drew its value on
top of its label. Two guards go with it: **only on an actual change**, as Wasabi does, and **never
re-entrantly** — a handler is free to answer with another `setText` on the same object
(`textChangeInFlight`), which is an unbounded recursion rather than a second event. The write also
records itself in `lastDispatchedText`, or the next `refreshBoundText` tick reads the script's own
write as a host-side change and fires a second time. Measured with `WINAMP_MODERN_RENDER_SCRIPTS=1`:
26 of cPro-Bento's programs run `ontextchanged` that never ran before, no other event's set changes,
and no default layout renders differently — the page these rows live on is not shown at load.

#### The mouse wheel is a *layout* event, and it carries two arguments

`onMouseWheelUp` / `onMouseWheelDown` are how a skin scrolls anything it draws itself — a settings
page, a drawer, a custom list. Two measured facts, both easy to get wrong:

- **The arity is two, not one.** Read off two independent skins' bytecode: Big Bento Modern's
  `config_vscrollbars` (`@638`) and cPro-Bento's `centro.multidrawer` (`@1091`) both open with two
  `op3` stores. Wasabi documents them as `(clicks, lines)`; neither corpus consumer *reads* them —
  both relay them straight into `sendAction`'s `p1`/`p2` — so the names come from the API and the
  count comes from the bytecode. A wrong arity is the one error the interpreter cannot recover from.
- **The binding is on the layout, not on the control under the pointer.** All **84** `onMouseWheel*`
  bindings across the five corpus skins that declare them land on `layout#normal` or `layout#shade`.
  Each script then decides whether the turn was meant for it with `isMouseOverRect()` — which reads
  the live pointer position, so it needs a window and answers `false` headlessly. Big Bento declares
  `config_vscrollbars` **nine times**, once per settings page, so nine handlers run per notch and
  eight correctly do nothing. Dispatching to the object under the pointer reaches none of them.

`WinampModernMainView.scrollWheel` (`WinampModernMainView+Wheel.swift`) therefore handles NullPlayer's
own surfaces first (the colour-theme list, the playlist holder) and then dispatches to
`renderer.layout` (`WinampModernScriptRuntime.dispatchWheel`). A turn nobody took is the volume over the
player window (`isPlayerView`), by Classic's step (`ScrollWheelStepper`, `stepVolume`), except over the
playlist or an embedded library, which pass it on.
**A handler that ran is not a turn taken**: the ClassicPro engine's drawer runs two per notch wherever
the pointer is, testing a flag its `onEnterArea` set and not `isMouseOverRect()`. A turn is the skin's
when a handler called anything but `isMouseOverRect()`; traced with `WINAMP_MODERN_CALL_TRACE=1`, an idle
one calls nothing. Before that the wheel never reached a skin at all and Big Bento's settings pages had no
working scroll — everything below the fold was unreachable (BB19).

> **`WINAMP_MODERN_RENDER_EVENTS=onmousewheelup` measures half of this and no more.** It calls
> `dispatch` itself, so it proves the bindings exist, the arity unwinds and nothing aborts — it does
> **not** go through the view, and `isMouseOverRect` is false with no window. A nonzero count is not
> a working scrollbar.

#### `embed_xui` — the wrapper **is** the control, and must not keep a second copy of its value

A `<groupdef embed_xui="slider">` wraps a control and speaks for it. Three things follow, and Big
Bento Modern's settings scrollbar needed all three before it would scroll at all (BB19) — each was
broken on its own, and each fix looked like it had done nothing until the next one landed:

- **The range declared on the wrapper is the embedded control's range.**
  `<SC:VScrollBar low="0" high="100">` around a bare `<slider>` means that slider counts 0…100. Left
  on Winamp's 0…255 default, every number the skin read was on the wrong scale: the page computes
  `scrollToPercent(99 - position)`, and positions of 113/118/123 made that *negative on every press*.
- **`getPosition`/`setPosition` on the wrapper address the embedded control.** The skin's up/down
  buttons move the **inner** `<slider>` (`cscrollbar.maki`) while the page reads the **wrapper**
  (`vscroll.getPosition()`). Two objects with two values drift permanently — the page read `0`
  however far the bar had been dragged.
- **Value events cross the seam.** `onSetPosition`/`onSetFinalPosition`/`onPostedPosition` are
  forwarded to the embedding owner alongside the pointer set, so a script bound to either one hears
  the control move exactly once.
- **`getText`/`setText`/`getTextWidth` follow the same link** — the value in question is a string
  rather than a number, and everything above applies unchanged (B40). Big Bento Modern's file-info
  lines are the proof from the text side: `<groupdef id="bento.infodisplay.line" embed_xui="text"
  xuitag="Bento:InfoLine">` wraps a `<Text id="text">`, `fileinfo.maki` fills the **inner** text,
  and `fileinfo_lyrics_finder.maki` reads the **wrapper** with `getText()` to build its search
  string. Kept apart, the reader answered `""` and the lyrics button searched the web for the bare
  word "lyrics" — a symptom that looks like a broken browser and is nothing of the kind. Measuring
  the wrapper is just as wrong: it draws nothing itself, so `getTextWidth()` on it is the width of
  an empty string.

- **The commands declared on the wrapper are the embedded control's commands** (B70). A `<groupdef
  xuitag="…" embed_xui="…">` wrapper is a `<group>`, which has no click behaviour of its own, and the
  object the pointer lands on is the embedded one — so `action`, `param`, `dblclickaction`,
  `rightclickaction` and `tooltip` are forwarded to it at creation. Geometry and identity stay on the
  wrapper; for a button's artwork see the next rule.
  Enkera's **whole transport** is `<button:glow … action="play">` over a bare `<button id="but"
  fitparent="1"/>`; Defix's playlist and visualization bars are `<Defix:Bottom.bar.button
  action="PE_Add">` over a `mousetrap`. In every one the artwork drew, the press animated and the
  script's hover glow ran, so the button looked alive and reached nothing — *"they react but do
  nothing"*, which is the signature of this defect. **23 declarations in 2 skins**: Enkera 6
  (`play`/`pause`/`stop`/`prev`/`next`/`eject`), Defix 17 (`PE_*` ×5, `VIS_*` ×8, `TOGGLE` ×4).
  The probe line that names it is `CLICK markup action:` — absent entirely when the hit object carries
  no command, which reads exactly like a button with no behaviour to declare.

- **A bare button's artwork and state are the embedded button's.** `image`, `hoverimage`,
  `downimage`, `activeimage`, `nstates`, `cfgattrib` and `cfgvals` cross onto an embedded
  `button`/`togglebutton`/`nstatesbutton` whenever the wrapper states `image`, replacing the ones
  the button states, and the wrapper
  (`WasabiEmbeddedXUI.wrapsButton`) then neither draws that artwork nor takes the press. It keeps
  its box, because its other children are laid out and clipped in it. Official Tristania is the
  case: its `Deimos:GlowButton` script shows Play or Pause by hiding the *inner* `glowbutton.button`,
  so a disc drawn on the wrapper covered Pause's ‖ glyph and still took the click. Its
  `Deimos:NStatesGlowButton` repeat/shuffle/crossfade lamps drew nothing at all, because
  `image="player.button.repeat"` is a state prefix that only means something on the
  `NStatesButton`. **The instance wins:** a wrapper that states `image` replaces each key of the
  embedded button's artwork set that it states, as Wasabi sets an instance's params after the
  groupdef's; a key it does not state (a `hoverimage`, say) stays the button's own. Big
  Bento's tab mousetrap is a placeholder `image="wtf"`; left on the wrapper, the tab icon drew under
  the active-tab layer once a tab could show as active (CPro_iPhone3gv2's pass, 2026-10-24: gold+silver
  moved only the two Win10 Big Bento variants, whose icons now sit 1px in, on the mousetrap).
  Corpus effect of the rule itself: Ebonite's and iNTELLI_design's
  window-mode buttons draw at their bitmap's own size, clipped by the wrapper, instead of squashed into it.
- **A wrapper's activation is its button's.** `setActivated`, `setChecked`,
  `setActivatedNoCallback`, `getActivated` and `isChecked` called on an `embed_xui` wrapper act on the
  control it embeds (`embeddedControl(of:)`). ClassicPro's `closeTab` clears every tab by
  `setActivated(0)` on each `cpro.tab` *group*; kept on the group, every tab ever clicked stayed lit
  (CPro_iPhone3gv2, every CentroSUI skin). Corpus effect: Defix and Big Bento draw their current tab
  as active at load, and JRS's `basic.scroll` option reads the state its script set.
  The **event** crosses too: `onActivate` on the embedded button is dispatched to the wrapper as
  well (`embeddedXUIForwardedEvents`). Freeform Simpsons' options script binds `onActivate` to each
  `T3:Checkbox` wrapper (`embed_xui="checkbox.toggle"`) and shows or hides a character from it; with
  only the methods crossing, every Enable/Hide box ticked and hid nothing. Corpus effect: only that
  page moved — its boxes now draw ticked at load, as their `default="1"` says.
- **A button's label is drawn once, by the embedded button** (B217). The wrapper's `text=` crosses
  onto an embedded `button`/`togglebutton` that declares none, bare or `Wasabi:` (B237), so an
  embedded `Wasabi:Button` takes it too — krazyPlayer's and Vortex's `SC:HyperLinkButton` link labels
  are that case, and vanish without it. The wrapper then draws no label of its own: before B217 an
  artwork-less `Wasabi:Button` wrapper drew its fallback label *and* the embedded button drew the
  real one. Five cPro skins showed a doubled, bold-looking `Search`, and only Azenis²'s grid hid the
  wrapper's copy. The rule is `WasabiSceneRenderer.ownLabel(of:)`, which the plain-button label in `draw` and the label in `drawTextButton`'s border both use.
- **An `embed_xui` that names no child means the group's only slider** (B349, 2026-10-31).
  Draculas_Helmet's `<Drac:Conf-Slider>` says `embed_xui="slider.button"` over one `<Wasabi:HSlider
  id="slider">`. Nothing has that id, so nothing was embedded: `setPosition` landed on the bare group
  (thumbs at 0) and `onSetPosition` never reached the group `configure.m` listens on, so the opacity
  sliders never called `setAlpha`. 8 gold+silver skins carry the pattern (_Mercury, BOOM, Bubble_Tea,
  D-Shock, Draculas_Helmet, impulse, plus Hal's Eye and Prakrit, where no lone slider answers);
  `testAnUnmatchedEmbedNameMeansTheGroupsOnlySlider`.

Two related rules that fell out of the same investigation:

- **`setPosition` clamps to the declared `low…high`.** Every scrollbar in the corpus steps its slider
  relative to itself (`setPosition(getPosition() + 5)`); unclamped, the up button walks off the end
  and never comes back. A slider that declares *neither* bound is left alone — Anaheim's brightness
  slider is `low="-4096" high="4096"` and must not be fenced into 0…255.
- **A vertical slider driving nothing of its own starts at `high`**, the top of its travel. Read as
  `0`, Big Bento's pages opened by computing `scrollToPercent(99 - 0)` — 99%, their own bottom — and
  seven of its nine settings pages launched scrolled to the end of themselves. Only a slider with no
  `action` is seeded; a seek or volume slider is told its position by the host.

#### `leftClick()` is a press, not just an event

A script's `obj.leftClick()` does what the mouse does to that object (B71): a togglebutton flips
(`toggleActivation`) or — when it has no action — a `cfgattrib` control writes its attribute
(`toggleConfigAttribute`), then `onLeftClick`, then the object's `action=`. That is the order a real
click runs in `WinampModernMainView`; keep the two in step. The bound write comes **before**
`onLeftClick` since B279: NEO's `shuf_rep` reads `getXmlParam("cfgval")` there to name the button's
tooltip, and Big Bento announces `Repeat: Playlist` from its release — written after the release, both
named the state the click had just left. **A `SWITCH` runs first** (`switchesLayoutOnClick`, mouse and
`leftClick()` alike): the script hears the click in the layout it brought up. Würlitzer's shade `mode`
button shows the `avs` window and its `fond` layout from `onLeftClick`, and the player's
`onSwitchToLayout` closes `avs` on every switch; switched after the handler, the return from shade
left the grille's holes open onto the desktop and clicks fell through them. Skins use `leftClick()` to
route a click through an invisible proxy: Defix's detached visualizer answers Reattach and Random
with `leftClick()` on a ghosted `cfgattrib` togglebutton (`vis.DTTB`, `vis.random.active`), and while
`leftClick` dispatched only `onLeftClick` the attribute never moved and both buttons were dead.

#### A click flips its togglebutton before the script hears the release

Wasabi's `ButtonWnd` flips a togglebutton (or selects a radio) in `onLeftPush`, before the release
reaches the script's `onLeftButtonUp`/`onLeftClick`, so a handler's own `setActivated` has the last
word. ClassicPro's `CproTabButton` relies on it: its `onLeftButtonUp` clears every tab and then
`setActivated(1)` on itself, and flipped afterwards the tab just chosen went dark. Azenis² selects its
EQ mode the same way through `leftClick()` at load. The view, the render dump's `CLICK` and the
interaction sweep all flip before `onleftbuttonup`.

#### Scrolling: `scrollToPercent` is a viewport offset, not a layout change

`scrollToPercent(p)` parks a container's contents at `p`% of their travel — `0` is the top — and the
renderer turns it into an offset applied to the children when the scene nodes are **built**, so
drawing, clipping and hit testing all follow from one place (a control scrolled halfway up the page
is clickable where it is drawn and nowhere else). Travel is whatever the children overflow the
container by, so a page whose content fits never moves however hard a skin scrolls it — one rule
serves a long settings page and a short one with no per-page configuration.

Every route a user has ends at this one call: the scrollbar's drag (`onSetPosition`), its up/down
buttons, and the wheel. While it was an accepted no-op, *nothing* scrolled by any means.

#### A layout must not be left with no way to seek

A script's `hide()` can strand the user. An invisible object is not hit-testable, so a layout that
ends an event with **no visible control carrying a positional host action** has lost that action and
cannot get it back — nothing is left to click in order to re-show anything.

`settleStrandedControls` undoes exactly that hide. Three things about its shape are load-bearing:

- **It settles, it does not veto.** A skin that swaps one control for another writes
  `a.hide(); b.show();`, and at the moment of the hide `b` is still hidden — a call-time veto would
  refuse a perfectly good swap and leave both on screen. The check runs where `onResize` already
  settles, once the outermost event unwinds, by which time `b` is up.
- **It restores through `setVisible`, not by writing the attribute.** The `onSetVisible(1)` that
  dispatches is what puts a skin's *mirrored* objects back. Big Bento mirrors `progressbar` and
  `player.seek.bg` to its seeker's visibility, so the skin's own mirror undoes itself.
- **Only positional actions** (`SEEK` today). Transport buttons are swapped constantly
  (`play.hide(); pause.show()`) and have a paired counterpart; a seek bar has none. Protecting `PLAY`
  would restore a play button every time a track started. Extend the set when a measured skin strands
  another action, not on principle.

The measured case is Big Bento Modern (BB16). `seek.maki` binds all seven handlers to
`Slider#seeker.ghost` and its `onLeftButtonUp` calls `hide()` on that same object — a duplicate
`findObject("seeker.ghost")` where **stock Winamp Modern's** version of the same script reaches for a
*readout* (`player.seekbar.pos`) that does not exist in the layout, so the call is a no-op on null
there. One press-release took the whole seek bar out and seeking stopped working until a track change.
**Defix Hi-END runs the identical script and never trips the rule**, because its `<Slider id="seeker">`
stays visible and still carries the action — which is the point: the rule keys on a property of the
*layout*, not on which skin it is.

#### An event handler is also a method, on every kind of receiver

A script may **call** one of its own event handlers instead of waiting for the event, and the corpus
does this constantly — ClassicPro's `beat.m` re-solves its geometry with `frameGroup.onResize(0, 0,
w, h)`, its `eq.m` labels the bands by calling `System.onEqFreqChanged(freqmode)`. `dispatchableEventArity`
is the table of names this is allowed for, and it is explicit because an unknown arity would
desynchronise the interpreter's stack.

The table is consulted on **three** receivers, and all three have to be wired or the idiom fails on
whichever one is missing: a GUI object, `System`, and a **dynamic** object — the runtime-created
`Timer` / `Map` / `Region` / config family. The dynamic route was the one that was missing.

`Timer.onTimer()` is the common case: *run the timer's body now, don't wait for the next tick*. Big
Bento Modern's songticker answers `sendAction("cancelinfo")` — which `seek.maki` posts on every
mouse-up and on `onSetFinalPosition` — with exactly that call, to put the song title back the instant
a seek preview ends. Unimplemented, the call threw and took the **whole** `onAction` handler with it,
so the ticker stayed stuck on `Seek: 1:13/4:05 (30%)`. The tell in the click probe is a chain ending
`… -> player-normal-group.xml.onaction!FAILED` with an `unsupportedScriptCapability` finding naming an
`on*` method — an unsupported *event name* in that list means a missing dispatch route, not a missing
feature.

`attribute.onDataChanged()` is the other common case, and the one with teeth: it is how a skin
**applies its stored settings at load**. A `cfgattrib` handler only ever fires on a *change*, so a
skin whose layout depends on an option has no other way to reach the state the option describes on a
launch where nobody touched it — Big Bento Modern's `pledit` ends `onScriptLoaded` with exactly that
call, and it drives the enlarged playlist, the album-art pane and the search box together. It was in
the method table with an arity but *not* in `dispatchableEventArity`, so it fell through to a
`return .null` and the whole settings pass was silently skipped (BB32).

**An inert handler call is not a no-op — it is a wrong value, later.** The damage here was not the
missing layout: it was that `playlist.dualwnd` therefore kept its markup seed, and the same script's
`onScriptUnloading` persists `getPosition()` into the skin's own config. One quit wrote that seed
over the skin's own 335px default, permanently, and every later enlarge honoured it. When a skin
saves a value it read back from us, a call we answered with nothing becomes a value we invented. Look
for the save side (`onScriptUnloading`, an `onDataChanged` collapse branch) before concluding an
unimplemented method is cosmetic.

**A missing arity is silent in a way a missing implementation is not** (B100, 2026-09-04). An
unimplemented method goes through `unsupported(_:program:)`, which prints
`CALL-TRACE <name>(…) -> UNSUPPORTED, handler aborts [file]` and lands in the compatibility report. A
name with **no signature** fails one step earlier — inside the interpreter, which cannot unwind a
stack whose depth it does not know — so `invoke` is never reached and *nothing* is printed. What a
trace shows is a handler that simply stops mid-sequence with no failure line anywhere. When you are
looking at that, look for a method with no signature before concluding the engine is fine.

The measured case is the pointer's own pair. `onEnterArea`/`onLeaveArea` were dispatched as **events**
throughout, so nothing about hovering was ever broken; what they lacked was the arity that lets a
script *call* them, and ClassicPro's `CentroSUI2.m` uses them as the only way to raise and drop its
album-art overlay. That took out cPro2's whole Now Playing selector — and took it out twice, once
before `openMini` for the pick whose command id is `0` and once inside it for every other pick, which
is why the report said the menu did nothing rather than that one entry did nothing.

#### Two handlers for one event: a repeat runs once, two *different* bodies both run

A program can declare the same (object, event) pair twice, and what to do about it depends entirely
on whether the two bodies are the same handler.

`MakiProgram.dispatchBindings` keeps every binding **except** one whose body repeats an earlier body
for the same (variable, event) pair; `bindings` keeps them all, for the harness. Bodies are compared
by shape: a body runs from its entry point to the next entry point the program declares, jump targets
are taken relative to the entry point, and **variable indices are renumbered by first appearance**,
because the compiler gives each copy of a repeated handler its own temporaries.

- **The repeat.** Defix's `MAIN_LAYOUT_1` declares `ConfBT2.onLeftClick()` **twice** — the same 125
  instructions reading the same config string, one copy through `v586` and the other through `v591`.
  Running both fired the button's whole action twice per click, and because the action is a *toggle*
  the two cancelled: the playlist window flashed open and shut on every press, and an open one
  refused to close. **The render harness could not see it** — it owns no windows, so the doubled
  toggle measured as one clean `CLICK action:` line. It was found by driving the click in the running
  app with `WINAMP_MODERN_DEBUG_CLICK` + `WINAMP_MODERN_CALL_TRACE`.
- **The two real handlers.** Big Bento's `mcvcore` declares `System.onScriptLoaded()` twice with
  bodies that have nothing in common: the first finds every object of the Multi Content View and
  decides which of the album-art and visualization panes to show, the second starts a timer. The
  earlier "keep the last binding" rule shadowed the first, so **every** object variable in that
  script stayed null, both panes stayed in the scene, and the visualization box drew black over the
  cover art (B38.4). One skin's rule had silently become the other skin's bug.

`WINAMP_MODERN_RENDER_SCRIPTS=bindings` prints `@<entry point>` and `(shadowed)` per binding, which is
how the two shapes are told apart without reading bytecode.

#### `PlEdit` — the playlist-editor API

`std.mi` declares **`PlEdit`** as a host-owned global exactly as it declares `System`, and skins call a
dozen methods on it: the queue's length and current entry, an entry's title/length/filename/metadata,
and the edits behind a playlist context menu.

**The gap was not the methods — it was which variable is `System`.** The compiler marks *every*
host-owned global with the variable record's `system` flag, and `MakiBytecodeParser` read that flag as
"this **is** the System object". So every `PlEdit.getCurrentIndex()` in the corpus arrived as a call
**on System**, and failed there as an unknown System method. That is why Defix's `getcurrentindex` gap
surfaced on interaction and not at load, and it is why implementing the methods alone would have
changed nothing. The parser now carves out the classes the runtime binds itself
(`MakiClassGUID.runtimeBound`) and `WinampModernScriptRuntime.seedHostSingletons` binds them by class;
a system-flagged global of any *other* class keeps the System object it always had, so nothing that
worked before became a null receiver.

**The API is keyed on `PlEdit`'s class GUID, not registered by name.** Half of these names belong to
other classes — `getLength` is an `animatedlayer`'s **frame count** (no arguments, an integer;
ClassicPro's `beat.m` reads it 28 times), `getTitle` a container's caption, `clear` a list's.
Registering `PlEdit`'s `getLength(track)` by name would have re-declared the animated one with the
wrong arity and desynchronised the interpreter's stack in skins that have nothing to do with
playlists.

| Method | Arity | Answers |
|---|---|---|
| `getCurrentIndex()` / `getNumTracks()` | 0 | the playing row (0-based, −1 for none) and the queue length |
| `getTitle(t)` | 1 | the entry's display title — the same string the drawn list shows |
| `getLength(t)` | 1 | **a string**, `m:ss`, and **empty** when unknown — ClassicPro tests it against `""` before bracketing it |
| `getFileName(t)` | 1 | the entry's path (or URL for a stream) |
| `getMetaData(t, field)` | 2 | `title` / `artist` / `album` / `filename` / `length`, empty otherwise |
| `playTrack(t)` / `removeTrack(t)` / `showTrack(t)` | 1 | play, remove, scroll-to |
| `moveTo(from, to)` | 2 | reorder — **two** arguments, see below |
| `showCurrentlyPlayingTrack()` / `clear()` | 0 | scroll to the playing row; empty the queue |

`System.getPlaylistIndex()` (0 args) is a *System* method, not `PlEdit`'s, and **six of the seventeen
skins** ask for it — the most demanded unimplemented method in the corpus. Winamp's own notifier shows
it as `getPlaylistIndex() + 1 + " of " + getPlaylistLength()`, which pins both the base and the
pairing. `showCurrentlyPlayingEntry()` (0 args) is the same request made of the playlist **widget**;
Itemskin and micro reach it through `findObject`, so it is a GUI method with a receiver.

**`moveTo` is why the arities are measured and not ported.** It reads like a one-argument "scroll to"
and is `moveTo(from, to)`: Defix's *Move selected to top* passes a literal `0` for the first selected
row and then a running counter, its *to bottom* passes `getNumTracks() - 1`. Count the net pushes
between the receiver and the call — the compiler emits the receiver first, then one push per argument
in **reverse**, so `arguments[0]` is the first declared argument.

**Skin-supplied paths: `enqueueFile` / `playFile`.** These two are the only methods on this seam
that take a value the *skin* chose rather than one the host handed out, so they were a sandbox policy
question rather than an arity one (B21). The policy grants **ingest, not enumeration**: `findFiles`
still answers `-1` and `getFileSize` answers only for the playing local file (B359, ClassicPro's
`fileinfo.m` asks with `strmid(getPlayItemString(), 7, …)`, `0` otherwise), so a script has no way to *discover* a path — only to
hand back one it was given (`PlEdit.getFileName`, `System.getPlayItemMetaDataString("filename")`, or
one it saved into a private string), or one the skin's author or the user typed. Both real callers
are exactly that: T800's five memory slots save the playing item and play it back, and Big Bento's
programmable buttons play a path the user enters in the skin's own `query.pathurl` box.

`skinSuppliedMediaURL` accepts an `http`/`https` URL unchanged — the host's existing stream ingest,
no filesystem involved — or an **absolute POSIX path to an existing regular file** (not a directory,
not a fifo or device node) whose extension the player already supports. Everything else is a **silent
no-op**: both methods are void, Winamp ignores a path it cannot play, and raising would abandon the
rest of the caller's handler over one bad string. Refusals print their reason under
`WINAMP_MODERN_CALL_TRACE=1` and are deliberately not counted as unsupported-method demand.

A row is titled from the URL's file name (`Track(lightweightURL:)`); a bare stream address has none,
so the bridge's `playlistAppend` titles it with the whole address instead of leaving the row blank.
Helloween's nose is the case: its `radio.maki` plays `http://83.170.113.110:8080`, a station that no
longer answers (2026-11-10; the endless buffering is M87, shared playback).

ClassicPro's `clear()` + `enqueueFile` pairing is unaffected: `findFiles`'s bounded `-1` early-returns
before the `PlEdit.clear()`, so that caller still never runs.

Note the reach originally filed for these was wrong. `playFile` is Big Bento Modern, its Windows 10
variant and T800; `enqueueFile`'s only caller is the shared **ClassicPro engine**, which the corpus
command excludes. cPro-Bento carries neither.

Drive it headlessly with `WINAMP_MODERN_RENDER_PLAYLIST` — see [harness.md](harness.md).

#### `MLPlaylists` — the Media Library's saved playlists

A **third** system-flagged global beside `System` and `ColorMgr`, and the same carve-out story as
`PlEdit`: until it was added to `MakiClassGUID.runtimeBound` the parser seeded it with the System
object, every call on it reported the method unsupported, and the handler died there. Big Bento's
programmable-button right-click menu built three whole submenus and then aborted on the first call
into this one, so the button read as dead — the failure shape this document records twice already.

| Method | Arity | Answers |
|---|---|---|
| `getNumItems()` | 0 | how many saved playlists the library holds |
| `getItemName(i)` | 1 | that playlist's display name, in the library's own sort order |
| `playItem(i)` | 1 | replace the queue with it and start playing |

Distinct from `PlEdit`, which is the **play queue**; this is the list of *saved* playlists. Answered
from `MediaLibrary.playlistsSnapshot` through the component seam, so a skin's menu lists the same
names the Media Library window does. Nothing here throws: every measured caller guards the feature on
the global being non-null and on `getNumItems()` being greater than zero (Big Bento draws
"no playlist found"), and an out-of-range index from a menu built off an earlier snapshot is a no-op.

**Finding a host singleton's GUID:** `WINAMP_MODERN_RENDER_GLOBALS=1` prints every system-flagged
global with its canonical class GUID and what the runtime bound it to. That is the dump this section
used to only describe — see [harness.md](harness.md).

#### The equalizer tells the skin it moved

`onEqBandChanged(band, value)` and `onEqPreampChanged(value)` are the EQ's `onVolumeChanged`: Winamp
raises them whenever the equalizer moves, **whoever** moved it. Five of the 17 skins handle them
(multipass, mmd3, Rika, winampmodern566, Overdrive_2) and each drives its own EQ readout from nowhere
else, so before Phase 41 those readouts followed the skin's own drag and no other route.

`WinampModernScriptRuntime.refreshEqualizerState()` is the single funnel and it dispatches **only what
changed**. Everything comes through it — the skin's slider drag, `System.setEqBand`/`setEqPreamp`
(which announce themselves inside the call, where `setVolume` waits for the handler to end), the skin's preset menu, `EQ_AUTO`, every
playback-state hook, and a 1 Hz safety poll beside `refreshBoundText`. The poll is what catches the
routes nothing calls back on: a preset applied from the menu bar, the classic equalizer window's
sliders, a restored session. As with `onTextChanged`, the first observation announces rather than
seeding silently.

Two things the corpus pins down and a reimplementation must not guess:

- **The value is MAKI's −127…127**, the scale `getEqBand` answers in — Rika slices a region map at
  `128 - value` and would read off the end of the image on any other. `band` is **0-based**; the XML
  `param=` on an `EQ_BAND` control is **1-based** (`WinampModernEQAction` owns that conversion, and it
  is the reason all three of the renderer, the view and the script bridge decode through one place).
- **Some skins never read the arguments.** multipass's eleven `ledfillbar` bars re-read their
  `parentslider`'s position from the handler instead, so every `EQ_BAND`/`EQ_PREAMP` slider's 0…255
  position is synced from the host *before* the events go out. The renderer has always drawn the thumb
  from the host; this is the script's view of it catching up.

Drive it headlessly with `WINAMP_MODERN_RENDER_EQ` — see [harness.md](harness.md).

#### The keyboard is a string, and a borderless window has to ask for it

`System.onKeyDown` hands the script **one string** — Winamp's own accelerator name, `"alt+g"`,
`"ctrl+w"`, `"esc"` — not a virtual keycode. Every handler in the corpus compares it against a
**lowercase** literal, and two of the three compare without normalising first (winampmodern566's
`strKey == "alt+a"`, Defix's `strKey == "esc"`; only multipass runs it through `strLower` first), so
an `"Alt+G"` would miss all of them. `WinampModernKeyAccelerator` builds the string; macOS modifiers
map literally, in the order `ctrl+alt+shift+`, because winampmodern566 reads the prefix positionally
(`strLeft(strKey, 4) == "ctrl"`).

**Command is deliberately not folded onto `ctrl`.** ⌘W closes a window on this platform and ⌘A selects
all; letting a skin's `ctrl+w` shadow the app's own menu equivalents is a capability no skin asked for,
so a ⌘-carrying event produces no accelerator at all.

**`complete;` is the consumption signal.** MAKI's opcode 40 is not control flow — the compiler emits it
before the handler's own return — so the interpreter just counts it, and `dispatchKeyDown` reports
whether the count moved. A handler that ran and matched none of its branches never reaches one, and
the key falls through to the responder chain. Defix's `esc` handler has no `complete;` at all.

> **A borderless `NSWindow` is refused the keyboard.** `canBecomeKey` defaults to false without a
> title bar, so `NSView.keyDown` is never called however willingly the view takes first responder —
> which is the whole reason this event was unreachable, not the dispatch. `WinampModernSkinWindow`
> overrides it, exactly as `BorderlessWindow` already does for the modern-skin windows. The view then
> accepts first responder unconditionally and treats `keyDown` as a *fall-through*: the playlist's
> Delete first (still gated on a clicked row), then the skin, then `super`.

A skin that means *one* window gates its handler on `isActive()` — the event reaches every program in
the skin whatever window is focused, as in Winamp. See [compatibility/maki-surface.md](../compatibility/maki-surface.md).

Drive it with `WINAMP_MODERN_RENDER_KEY` (harness) or `WINAMP_MODERN_DEBUG_KEY` (the app) — see
[harness.md](harness.md).

### Writing back the position a window just read is not a move

`resize(getLeft(), getTop(), w, h)` is how a skin resizes a window while leaving it where it is, and
the two halves of it have to agree about the space they are in. They did not: `getLeft()`/`getTop()`
on a **layout** answered its own canvas origin — 0, as they still do with no host — while the `x`/`y` a `resize()` writes are pushed
out to the desktop as absolute screen coordinates. A skin handing back what it just read therefore
parked its window in the top-left corner of the monitor. Big Bento Modern does exactly this from
`pledit.maki` every time the side playlist opens (B61).

**It is fixed on the write, not on the read.** `writeGeometry` takes the origin a window reported
*before* the write (`reportedOrigin`), and `applyContainerGeometry` skips `containerMoveRequested`
when the new `x`/`y` are that same pair. Only the round trip is recognised, never the value — a script
that writes a position it did not read is still a move, whatever that position is, which is what keeps
Big Bento's search-results popup landing under its search box (BB31). `reportedOrigin` is also what
`getLeft()`/`getTop()` answer, so the check compares against the very integers the script was handed:
a layout's `x="12.7"` reads back as 12, and a 12 written back is not a move.

**A hosted layout reports its desktop position, like a container** (B357), via
`containerOriginQuery` → `WinampModernMainWindowController.winampScreenOrigin` — the exact inverse of
the point `containerMoveRequested` accepts. It is a window in Wasabi, and it moved together with the
cursor, `clientToScreen*` and `popAtXY` (*The screen model moves whole*): moved alone it pushed
multipass's drawers *and their hover regions* off the artwork, because multipass compares that origin
with `getMousePosX()`. The one script that adds a layout's origin to an *in-canvas* position,
multipass's `newGroupAsLayout` group, is converted back in `writeGeometry` (`floatedGroups`). With no
host (the harness) a layout still answers its declared or resolved origin, usually 0. The graph's
`x`/`y` are only that fallback, because they hold the last position a *script* wrote and go stale the
moment the user drags the window, `place`, the tiler or state restoration moves it.

**The other half of the same asymmetry is the *cross-window* round trip** (B69). A skin can draw one
window's chrome in a *second* window and keep the two laid over each other:

```
chrome.resize(content.getLeft(), content.getTop(), content.getWidth(), content.getHeight())
```

Both receivers are layouts, which then read 0, and the write above was suppressed as "unmoved" — the
frame stayed wherever the tiler had parked it while the content window sat somewhere else on screen.
Recognised on the write, the same way. `WinampModernBorrowedOrigin` (its own file; the runtime keeps
only `scriptReadsOrigin`, `borrowedWindowOrigin` and the glue record) remembers the origin the last
window object *reported* along with the desktop origin it actually sits at, and when a write on a
**different** window object names coordinates derived from it, the point is re-expressed in the
reader's space. A value the script did not read is still a plain move.

**One rule for both ways a script writes a position** (ONYX V2, 2026-10-17). `resize(x, y, w, h)`
names both axes at once; `setXmlParam("x", …)` and `setXmlParam("y", …)` name one each. ONYX parks
its visualization window over the player's art box the second way, with an offset:

```
vis.setXmlParam("x", player.getLeft() + 52)   // "player + 52"
```

With no host the layout reads 0, and matched only within a pixel (the B110 jiggle) that was a plain
move to desktop 52 and the window floated loose. So a write matches when it is within a pixel of the
read **or** the read was a layout's canvas origin (0) — arithmetic on a layout's 0 can only mean
"relative to that window". Since B357 a hosted layout reads its desktop origin, so `player + 52` is
already a desktop point: it does not match and lands as a plain (clamped) move to the same place. A
container reads its real desktop origin, so for a container read only the ±1 case matches. Each axis of a read
is **spent by the write that uses it**, and the read is **forgotten when the outermost event unwinds**
(`dispatch`'s `isOutermost` block), so a stale read can never pin a later write that only happens to
name the same coordinates. Any script move of an auxiliary window, pinned or not, marks it placed
(`placedAuxiliaryWindows`), or `place` re-tiles it the first time the script shows it (Olimpiadas'
notifier `resize()`s to the viewport corner before its first show).

**A layout a script sizes to 0×0 stays off screen** until a script gives it a size again
(`scriptCollapsedLayouts`, kept in `applyContainerGeometry`'s `applySize`). ONYX gives its
visualization window no size in the mini player; Winamp draws that 0×0, and kept at its declared 67×72
it floated as a black square. Any positive size from any writer brings it back. Pinned by
`WinampModernOnyxV2Tests`.

Such a move is **pinned**, and a pin is not clamped to the visible frame — `containerMoveRequested`
carries the flag. Clamping it is what pulled Itemskin's library frame 82px off its content window: the
tiler had already put the content window's right edge past the screen, and only the frame — the one of
the pair a script moves — was pushed back.

**The pin lands before the size** (B160). Wasabi applies `resize(x, y, w, h)` as one box and then
notifies; the host is asked in two calls, and the size is the one that dispatches `onResize` inside
the resized window. So `applyContainerGeometry` sends a pinned move (`desktopOrigin:`) before the
size, and each goes out once. The host sizes every `.wal` window around its top-left, the corner
the pin names, so the position survives. Sized first, Itemskin's
content window heard its resize while still at its old position, its frame script pulled the frame
back onto it, and the frame's `onMove` then dragged the content back too: stretching the playlist by
its top edge grew the pair downward from where the top had been. Only the borrowed-origin case is
reordered. A plain move still follows the size, because it is clamped to the screen by the size the
window ends up with, and the self round trip moves nothing. `resize()` no longer asks for a layout's
size a second time ahead of `applyContainerGeometry`; the one difference is a `resize()` to a zero or
negative size, which that extra request used to clamp to the layout's minimum and which now leaves
the window's size alone, as `setXmlParam` of the same values always has.

**The match carries a one-pixel tolerance, and it is not slack** (B110). Wasabi's own standard frame
nudges its minimum-size clamp by ±1 to force a re-layout:

```c
frame_layout.resize(comp_layout.getLeft()+1, comp_layout.getTop()+1, 258, 258);
frame_layout.resize(comp_layout.getLeft()-1, comp_layout.getTop()-1, 258, 258);
```

Read exactly, both writes miss by one, degrade to plain moves, and park the frame in the corner of the
display. The tolerance is safe because the coordinate was demonstrably *just read* off another window
object, and the offset is carried through to the desktop origin — so the 1px jiggle the script asked
for is what happens, rather than being swallowed. Verified live on Ebonite 2026-09-03: dragging the
frame's grip below 258 clamps both windows to 258x258 **in place**.

**The idiom is also the only place the host learns which window is glued over which** (B110). Nothing
else knows: the relationship lives entirely in the skin's script. `borrowedWindowOrigin` records the
pair (leader = the window read, follower = the window written) as `windowsGluedOver`, and
`WinampModernMainWindowController.restackGluedWindows` uses it to re-raise the follower — otherwise the
client buries its own border and title, and what is left on screen is a bare client box with the
frame's right edge and one resizer grip poking out past it. It runs on every window open, on every key
change, after every `.wal` raise-all (`WindowManager.bringAllWindowsToFront` calls it, since raising can bury a frame — `components.md`) and once after launch settles (keying it to `windowDidBecomeKey` alone missed the case that
matters: at launch the frame is shown *before* the client). The re-raise is one runloop turn late on
purpose — a `windowDidBecomeKey` notification is delivered *during* the ordering that raised the
window, and an `order(.above:)` issued inside it is undone by the rest of that pass.

**The record is directional, and the direction has to be chosen when it is written.** A standard frame
writes *both* ways — `syncFrame()` puts the frame on the client's origin, `syncContent()` puts the
client back on the frame's — so taken at face value the idiom says A-over-B *and* B-over-A. Recorded
both ways the restack fought itself and whichever pair it handled last won, which is how the client
came back on top of its own chrome after it had already been fixed once. The frame is the one of the
two a script asked `newDynamicContainer` for (`isDynamicallyClaimed`); the client is a window the skin
declares and the user opens. Only that direction is kept. `WINAMP_MODERN_GLUE_TRACE=1` prints the
pairs and every restack — see [harness.md](harness.md).

**A window that is not on screen has no position to lend** (B156). The read carries whether its
window was visible (`containerVisibilityQuery`), and a round trip off one that was not answers
`.offScreen`. The write then keeps its window where it is, and only its size applies. Itemskin's AVS
frame script answers the content window's `onSetVisible(1)` with `syncContent()` *before* it shows
the frame, so the frame it reads has never been placed: a new dynamic container sits at the screen's
bottom-left. Pinned there, every hosted window it frames opened 74pt below the screen, over the slot
the tiler had just given it. Its timer puts the frame on the content once both are shown, which is
the direction the pair is meant to settle in. The harness answers no visibility, which counts as on
screen, so headless behaviour is unchanged.

**The host moves a glued pair together** (B156). The frame's own `onResize`/`onMove` pull the content
onto the frame, so a host move of the content alone is undone by the next such event if it comes
before the frame's timer. A UI Size change does exactly that. See [components.md](components.md) →
*Where a skin's windows go*.

**A drag carries the frame in the same window-server move (2026-10-02).** A host drag moves the
content as the dragged window, as a docked peer, or as the player's child window. It never moved the
frame, a dynamic instance that is not a snap target, so the frame only caught up on the script's
next 10 ms tick. On Pure Inspired's playlist docked under the player, measured by sampling
`CGWindowList` through a circular drag, the two were apart in **61%** of samples (held group drag)
and **19%** (quick drag), about 16 pt each time. `attachGluedWindowsForDrag` now links every visible
follower to its leader with `addChildWindow` on `windowDragDidBegin` and unlinks it on
`windowDragDidEnd`: **0%** after. The link lasts only for the drag, because a script-driven move or
resize of the content must not carry the frame, which the script then moves itself (a double carry).
A follower that is the dragged window itself is not linked; its own `onMove` pulls the content, as
before. Snapping skips a window's glued partner (`gluedPartner(of:)`). Snapped against the content on the
frame's exact rect, a solo drag of the frame stuck until the pointer passed the 15 pt threshold, in
~16 pt jumps every ~35 ms; after the fix it moved every 8.5 ms.

**A backdrop is a child window for as long as both are shown** (B390 follow-up, 2026-11-08). The
drag-only link above is for frames; a follower judged a *backdrop* (seen through the leader's holes,
`WinampModernGlueBackdrop`) is linked by `attachBackdrops` with `addChildWindow(_:ordered: .below)`
the moment its verdict lands and at every restack, and let go when either window closes. Restacking
after the fact was not enough on Würlitzer: the `avs` window opened on top (its verdict lands after it
first draws, and nothing restacked then), a quick drag showed its square edge lagging the grille, and
the skin's Minimize sent it to a Dock tile of its own, after which the restored player had no
visualization behind it. As a child the window server keeps it under the player, moves it in the same
operation and takes it into the Dock with it; `minimizeAllWindows` skips child windows, and
`WindowManager.updateDockedChildWindows` keeps a `.wal` backdrop child the way it keeps a drop shadow.
A pair is judged only while both windows are visible, and a pair with no overlap stays undecided
rather than cached as "frame".

### `onSetVisible` — a window a script closes has to be *reopened*, not just ordered in

`onSetVisible` is dispatched per container by `notifyContainerVisibility`, and two rules about it are
not obvious until a skin closes its own scene from that handler. Itemskin's playlist frame is the
measured case (B112, 2026-09-04) and it does exactly that:

```
--- onsetvisible ---          ; standardframePL.maki, WINAMP_MODERN_RENDER_DISASM=@window.xml
239: op16 -> 246              ; if (!visible)
240:   v34.start()            ;   the 10 ms timer that keeps chrome parked on content
243:   call @362              ;   chrome.resize(content.getLeft/Top/Width/Height)
246:   v21.hide()             ; ← PLEdit.normal, the playlist window's OWN layout
249:   v19.hide()             ; ← layout.clear.pl, its frame window
252:   v34.stop()
```

**Opening a container shows the layout it is on.** `hide()` writes `visible="0"` on the layout object,
where nothing but another script call clears it; Winamp has no such residue, because
`Container::setVisible(1)` re-enters the current layout. Ordering the native window in is not enough.
Left standing the flag is terminal rather than cosmetic, because it is read in **two** places: the
renderer skips the layout (the window paints nothing) *and* the `onSetVisible` walk skips it, so
nothing inside hears `onSetVisible(1)` and the handler that would undo the hide is never reached. The
playlist opened as an empty box with no frame and no way back, and because the frame window was the
missing half it read as a chrome-creation defect — `newDynamicContainer` was answering correctly the
whole time.

**A window that has never been shown is not a window that closed.** Every auxiliary container is
announced once at `scripts.start()` with whatever its window says, and for one a skin ships
`default_visible="0"` that first announcement is `false`. That is a statement of the starting state,
not the event Winamp fires when a window is ordered out, and a handler is entitled to tear its scene
down on it. Recorded, not dispatched. Same class as *a write that changes nothing is not an event*
([../compatibility/maki-surface.md](../compatibility/maki-surface.md)).

A third symptom rode along and is worth recognising on sight: with the frame window never on screen,
the sync above read `getLeft()/getTop()` off a layout that has no desktop origin, got `0,0`, and
parked the client at the screen's bottom-left corner — AX `(0, 943)` on a 1080-tall display, exactly
`(0, screenHeight - windowHeight)`. A window in a screen corner is the signature of a cross-window
coordinate read whose source window does not exist yet; see *Writing back the position a window just
read* above.

### `System.onShowLayout` / `onHideLayout` — the only signal a layout script gets

Winamp shows the main player's layout as the last step of loading a skin, and a script that lays the
window out from that event has **no other signal that it may start**. Nothing dispatched it here at
all until 2026-09-01, so every such script was dead — silently, because the elements all parsed and
every `onScriptLoaded` ran.

ClassicPro engine "two" is the measured case and it is total: `two/scripts/layout.m` places the whole
info + transport band only from `fullScreen()`, whose sole cold-start caller is this event. See
[classicpro.md](classicpro.md) → *Engine "two"*.

`WinampModernScriptRuntime.start()` announces the **main player only**, after `onScriptLoaded` and
`ColorMgr.onLoaded`. Every other container opens on request, and telling a skin that a window it has
not been asked to show is on screen is a worse answer than silence.

**Dispatching the event was not enough to make the handler work**, and the second blocker was two
sections down: `_layout==shade` answered *true* for the normal layout, so cPro2 kept taking the wrong
branch for three days after the event started firing. See *An object is never equal to NULL* (B124).

**It is announced at cold start only.** `dispatchColdStartLayoutShown` is the single
`onshowlayout` dispatch site in the codebase, and **`onHideLayout` has none at all** —
`WinampModernMainView.activateLayout` records the new layout with `markLayoutRealized` and dispatches
neither event. So a shade↔normal round trip runs neither handler: cPro2 never calls `saveSkinPos()`
on the way into shade, and never re-runs `fullScreen()` on the way out, so the window geometry the
skin saved for you is not restored. The band itself survives, because `fullScreen`'s writes are
`setXmlParam`s that persist across a layout switch, so the visible symptom is geometry, not paint.

Still open. Before adding the dispatch, note it is not free: announcing a layout the host is *leaving*
reaches every skin with a shade mode, so it wants live verification of the symptom first and a corpus
sweep after.

What a round trip *does* preserve now is the window's own canvas, which is a different mechanism and
not a reason to consider this closed — see *A layout comes back to the canvas it was on* below (B139).
Engine two's saved geometry still depends on the two events above.

### `isVisible()` on a *layout* means "is this the container's active one"

A container shows exactly **one** layout at a time, so `normal` and `shade` must never both report
visible — that is a state no Winamp skin can be in. Answering for the window alone (a layout *is* a
window object, so it inherited the container's answer) made both true, and a skin that tells the two
apart then read the wrong one: engine two's cold start is gated on
`if(_layout==normal && !shade.isVisible())` and never ran.

Answered from the graph (`activeLayoutByContainer`) rather than from the host, so it holds in the
headless harness too, where no container visibility is reported at all. A container with no recorded
active layout keeps the old behaviour rather than answering "invisible" for everything it owns.

### `getLayout()` answers NULL for a layout that has never been shown

Winamp builds a container's layouts **on demand** — only the one on screen exists — so from a script
running inside `normal`, `getContainer("main").getLayout("shade")` is NULL until the user shades the
window. Skins are written against exactly that, and the idiom is everywhere:

```maki
normal = getContainer("main").getLayout("normal");
shade  = getContainer("main").getLayout("shade");
if (normal) { vol = normal.findObject("vol.on"); ... }   // block 1
if (shade)  { vol = shade.findObject("vol.on");  ... }   // block 2
```

Two blocks over **the same variables**, guarded so only one can run. We build every layout up front,
so both ran, block 2 won, and the bindings landed on objects in a layout the user cannot see. Big
Bento Modern is the measured case (BB37): **89 of its bindings pointed into `layout#shade`**,
including the click that opens its volume panel, its mute buttons, its play/pause animation and its
album-art wiring — the visible player had no working volume control at all, and a
`RENDER_CLICK` on the volume icon reported `hits button#vol.on bindings=false`.

So a layout answers a script only when it has been **realized** — the container's opening layout at
load, plus any layout since switched to (`switchToLayout`, or the host shading the window). The gate
is scoped two ways, and both matter:

- **Only a script that lives inside a layout is gated.** That script is speaking from one window
  state, so the others do not exist for it yet. Its *own* layout always answers, which is what keeps
  the shade copy of the same script resolving shade's objects — otherwise the fix would just move the
  dead control from one layout to the other.
- **A skin-level `<scripts>` block is never gated.** It has no layout to speak from, and it is often
  the only place a skin wires its *other* layouts from: multipass's `skin.xml` wires normal and shade
  together, from one program, into separate variables. Gating it too cost **236 (event, object) pairs**
  across the corpus's shade and stick layouts to buy nothing.
- **Only the script's own container is gated** (B134, 2026-09-05). The rule models one window's
  mutually exclusive states, so it has no standing over a *different* window's layouts, and applying
  it there broke Anaheim Player 01's body colour. `BodyColor.maki` lives in the Skin Options window
  (`group#Page2<layout#normal<container#skin_options`) and wires **main**'s `normal` and `mini` bodies
  together, one `setXMLParam("image", "NormalBody"+n)` and one `"MiniBody"+n` per recolour, so the
  player and the mini player wear the same body. `main/mini` is a layout nobody has opened, so
  `getLayout("mini")` answered NULL, that assignment went nowhere, and the mini window sat on its
  markup default `MiniBody1` — the white body — however red the player went. Nothing in the Big Bento
  shape wants the cross-container half: both of its blocks name its own window. Note this is a *third*
  window reaching in, not the player reaching out — the reporter never opened Skin Options, because
  the wiring happens in that script's `onScriptLoaded` and the gear only calls it back.

Measured against a baseline worktree over all 62 archives: 14 (event, object) pairs gained, none
lost; 547 of 552 rendered PNGs byte-identical. B134's container scoping was swept the same way over
the 69 archives then installed: invariants identical, 588 of 590 PNGs byte-identical, the two that differ being Anaheim's
own `main/mini` and Anexa's `main/shade`, which differs between two runs of the same build. Read a
suspect binding with `WINAMP_MODERN_RENDER_SCRIPTS=bindings`, whose targets carry their ancestor
chain — it is the field that names both the layout **and** the container a binding landed in, and
B134 is one line of it (`button#BodyBtn<group#Page2<layout#normal<container#skin_options`) read against
the layout the script was asking for.

### An object is never equal to NULL, and `!= NULL` is not always false

The direct consequence of the section above: a skin only branches on `getLayout()` answering NULL if
`==` can *tell*. Until 2026-09-04 it could not. `MakiValue.object`'s `stringValue` is `""` and so is
`.null`'s, and the `==`/`!=` opcode fell through to a string comparison for every pair it had no
explicit case for — so **every live object compared equal to NULL**, and `x != NULL` was permanently
**false**.

Both halves were live defects, in opposite directions:

- **`== NULL` matching everything** took the wrong branch. cPro2's cold start is
  `if(_layout==shade && …) saveSkinPos(); else if(_layout==normal && !shade.isVisible()) fullScreen(…)`,
  with `shade` legitimately NULL on a cold start. The *normal* layout matched the shade branch, so
  `fullScreen()` — the only cold-start caller that places `two.screen` — never ran, the info and
  transport band drew on top of the titlebar, and a 28px dead strip opened above the SUI. B124.
- **`!= NULL` never matching** skipped guarded work entirely. Every `while (t != NULL)` walk exited
  before its first iteration — ClassicPro's `CproTabs.m` is built out of them — and every
  `if (x != NULL)` guard was passed over. The corpus sweep for B124 caught Big Bento Modern's
  Windows 10 edition drawing the **restore** glyph on a window that was not maximized, from exactly
  such a guard.

The rule is now one function, `MakiInterpreter.valuesAreEqual`, so it can be asserted without a
compiled program: an object is equal to nothing but an identical object, `NULL` still compares equal
to the integer 0 it compiles from (MAKI has no null literal — see `coerced`), and the object cases are
ordered *before* the fallback so identity still decides two objects.

**Watch the direction when this kind of change lands.** It does not make scripts do less; it makes
guarded blocks that never ran start running. That is why the regression proof was a full 69-skin
render sweep rather than the one reported skin — the only other visible change in the corpus was in a
skin nobody had reported.

### `onPostedPosition` goes to every `<slider action="SEEK">`, not to an id

The play clock used to post to `graph.objects(xmlID: "HiddenSeek")` — stock Winamp Modern's own name
for its off-screen seek slider — so a skin that calls its seek slider anything else never heard the
clock. ClassicPro engine two hangs its entire seek fill off `two.info.seeker.slider.0`.

**Dragging such a bar still works while it never advances**, which is what makes this look like a
paint bug: a drag is the *user's* value change and only the clock comes through this event. The rule
is the one `clockDrawnObjects()` already uses to decide what repaints from the clock — a seek slider
is `action="SEEK"`, whatever it is named. `HiddenSeek` stays in the union, and the ids are
deduplicated because stock declares both a `Seeker` and a `SeekerGhost`.

### `parser_onCallback` hands its attributes in **document** order

The two parallel lists a `parser_onCallback` receives are read *positionally*, and a skin may key its
whole apply loop on reaching a particular one. ClassicPro's `read-classicpro.m` does exactly that:

```
if (strlower(paramname.enumItem(i)) == "id") busyWith = paramvalue.enumItem(i);
else if (busyWith == "normal.info.timebig.text") { … apply … }
```

Everything written *before* `id` is skipped by construction, and the engine comments that it relies on
the id arriving first — which it does, because the skin writes `id` as the first attribute.

`WalXMLNode.attributes` is a dictionary and therefore unordered; the callback used to sort it
alphabetically for determinism. That put `id` at index 4 of 10 and silently dropped `display`,
`fontsize`, `forcefixed` and `h` from **every** `<Style>` in the file. `WalXMLNode.attributeOrder`
now records document order at parse time and `orderedAttributes` is what the callback walks; a node
built in code rather than parsed still falls back to sorted order.

The failure mode is worth remembering in general: a partially-applied style is far harder to spot than
one that never applied, because the attributes that *did* land make it look like the mechanism works.

### `getCurAppLeft/Top/Width/Height` answer in Winamp's screen space

All four report the player window's box with **y measured downward** from the top of its screen, the
same coordinate every other window read in this runtime answers in (they go through
`containerOriginQuery`, which the controller fills from `winampScreenOrigin`). The obvious
`NSApp.mainWindow?.frame` is wrong twice over: AppKit's `minY` is the window's *bottom* measured
upward, and `NSApp` is an implicitly-unwrapped global that is **nil** until an `NSApplication` exists,
so reading it *traps* in the headless harness rather than answering.

ClassicPro seeds `normal.resize(x, y, …)` from `getCurAppTop()` when the user has no stored position,
so an upward y put the player wherever the flip landed. Both faults were unreachable until
`System.onShowLayout` began to be dispatched — `fullScreen()` is the only caller.

### A layout switch is not a pane collapse — the resize baseline stops at the boundary

`dispatchResize(targets:previous:)` reports **two** things, and the second is easy to miss. Objects
whose box moved hear `onResize` with their new frame; an id that was in `previous` but is *not* among
the current targets is read as an object that left the layout, and is told `onResize(x, y, 0, 0)`
once. That second rule is load-bearing: closing Big Bento's side playlist collapses
`player.component.playlist.frame` to 0 wide, everything inside resolves negative and drops out of the
scene, and the group whose `onResize` gives the tab area its width back is *inside* that subtree. It
has to hear the collapse or the SUI keeps the hole the open playlist left.

**But the previous scene must never be a different layout.** `WinampModernMainView.activateLayout`
drops `lastResizeFrames` before anything can dispatch, so the layout being entered is never diffed
against the one being left. Without that boundary, shading a window declares every object of the
normal layout vanished and hands each a 0-wide resize — and a skin that reads its own width is
entitled to act on it.

cPro is the measured case (B138), and it is destructive rather than cosmetic. `centro.playlist1` is
the player's right-hand playlist pane, and `xui/CentroSUI/_v1/scripts/CentroSUI.m` is unambiguous:

```maki
area_right.onResize(int x, int y, int w, int h){
    if(w<10){ area_right.hide(); }
    else    { area_right.show(); }
```

So shading hid the pane — the skin doing exactly the right thing with a lie — and nothing ever told a
*hidden* pane that its width was 196 again, so unshading returned a player with the pane's space
reserved and flat frame grey drawn in it. The reporter's words were "they cannot reclaim the playlist
panel empty space".

Note where the trap is: clearing the baseline at the seeding dispatch would not have been enough. A
script that moves something while the new layout comes up settles the geometry and runs a **diffing**
pass of its own before that line is reached, and that is the pass that did the damage — the write
landed 30 ms after the shade switch, from the vanished branch, on an object of the layout the window
had just left. The clear belongs at the top of the switch.

**It does not reproduce headlessly on its own.** A synthetic skin has no script to move anything
mid-switch, and the corpus dump activates each layout once, so `normal → shade → normal` renders
byte-identical before and after the fix. `WINAMP_MODERN_RENDER_LAYOUTS` ([harness.md](harness.md))
drives the round trip, and it still will not show you this one: it took an attribute-write trace in
the **running app** to see `group#centro.playlist1 visible: 1 -> 0` and a stack naming the branch.

### A layout comes back to the canvas it was on, and `linkwidth`/`linkheight` share it

`activateLayout` used to reset the canvas to `defaultSize(for:)` on every switch, which throws away
whatever size the window actually had. For a layout the skin sized itself that is invisible — the
default *is* the size. For anything else it is a visible jump, and the content fit is exactly
anything else: it runs once, on the first scene after `start()`, and cannot be re-derived later. cPro's
player declares `default_w="500" default_h="500"` and the fit grows the real window to 691x541, so a
shade round trip put it back at 500x500 with the tab strip on its abbreviated artwork (`LIB`/`PLE`/`VID`
rather than `Media Library`/`Playlist`/`Video`), because the strip lays out from the width it is given
(B139).

Two rules replace the reset, both Winamp's:

- **Each layout remembers its own canvas.** Recorded on the way out, restored on the way in, clamped
  by the layout being entered. A container with three layouts remembers three sizes, and one that
  never leaves its opening layout has an empty memory and behaves exactly as before.
- **`linkwidth` and `linkheight` share that axis across every layout a chain of links reaches**,
  whichever side wrote the link (`WasabiSceneRenderer.areLinked`). cPro's player is a pair —
  `one/xml/player-normal.xml` has `linkwidth="shade"`, `player-shade.xml` has `linkwidth="normal"` —
  so shading keeps the window's width instead of snapping to 500. AmpTunes_III is a **ring** on both
  axes (Media→Visual→Video→Online→Media), and Winamp_Portrait__WMP12 a chain: read as a mutual pair
  only, entering Visual from Media found no link back and the window jumped to Visual's own default
  (2026-11-10). A linked axis takes the size the window is leaving on *every* entry, not only the
  first, so a resize on one tab carries to a tab already seen. An axis that is not linked is the
  entered layout's own business — its remembered size, or its default — which is what lets shade's
  `maximum_h="23"` still win.

A restored size is not one the renderer chose, so `autoFit.canvas` is cleared with it and the
content fit leaves it alone — the same rule `resize(to:)` already relied on.

### `onMove()` is dispatched to the window objects only

A resize is a change *inside* the scene, so `onResize` reaches every object whose own box moved. A
move is not: nothing inside the window changed position relative to anything else, so `onMove()`
(arity 0) is addressed at the `<container>` and its active layout and at nothing else
(`dispatchWindowMove`). It fires from `WinampModernMainWindowController.windowDidMove`, so every route
that moves a `.wal` window reaches it — the user's drag, `place`, the tiler, state restoration.

It went undispatched entirely until B69. Six corpus skins bind it (Ebonite, Itemskin, Defix, both Big
Bentos, winampmodern566), and for Itemskin it is what lets the user drag a frame window at all: without
it the frame came away from its content and the frame script's 10 ms sync timer snapped it back a frame
later.

### gotoTarget animation

`setTargetX/Y/W/H/A` + `setTargetSpeed` + `gotoTarget()` animates an object toward its target
values using exponential ease-out (`factor = 1 - pow(1 - speed, dt / 0.020)`, frame-rate-independent
against Winamp's 20ms tick). Implemented in `startTargetAnimation` / `tickTargetAnimation` in
`WinampModernScriptRuntime.swift`.

**speed = 0 means instant.** Skins use `setTargetSpeed(0)` for snap-to-target (Anaheim's hover
controls: speed=0 to show, speed=0.5 to fade). The code checks `rawSpeed <= 0` at the top and snaps
immediately — copy targets to actuals — but answers `ontargetreached` from a one-shot timer on the
next tick, never inside the caller. Ryoko Asakura's notifier `gotoTarget`s at speed 0 in
`onScriptLoaded` and only *then* creates the timers its `onTargetReached` starts; answered
synchronously, the handler started two null timers, so the notifier never typed its text and never
faded away (B293). `WINAMP_MODERN_SYNC_SNAP_TARGET=1` is the A/B switch back to the synchronous event.
A sweep taken without `RENDER_SETTLE` can catch a speed-0 chain one tick earlier than before
(Winampple's `main.normal` gains its `layer.PLEditBG` node; settled, identical).

**A move to where the object already is still takes its duration.** `startTargetAnimation` answers an
at-target `gotoTarget` with `onTargetReached` from a one-shot timer of `targetspeed` seconds, never
synchronously: answered inside the `onTargetReached` that re-armed it, the event-reentrancy guard
dropped it, and Ryoko Asakura's volume readout — a 0.1 s poll built from at-target alpha fades in
`ryk_volume.m` — froze at the launch volume (B281). A headless dump taken sooner than such a chain's
speed sees the state before it: Winampple's drawer `SetPLEdit` lands 0.4 s after load (11 fewer
`main.normal` nodes in the sweep, same pixels; `RENDER_SETTLE=1` restores them).

**Unset target properties stay at their current value.** When a script calls `gotoTarget` without
setting `setTargetA`, the target alpha must be the object's current alpha, not 0. `targetAttr`
defaults to `"0"` (correct for x/y/w/h) but wrong for alpha (would fade everything to invisible).
The fix: `targetAlpha` uses `object.attributes["targeta"].flatMap(Double.init) ?? ca` where `ca` is
the current alpha (defaulting to 255). The speed=0 snap path already handled this correctly with
`?? object.attributes["alpha"] ?? "255"`.

**A rightward x animation rests one pixel short of its target** (intake #8, 2026-11-09). When
`tickTargetAnimation` reaches a target with `targetX > startX`, the object settles at `targetX - 1`;
leftward and y moves land exactly. The skins say so themselves: MBOS's `LRdoor.m` ("Remember to add 1
to StartX for R, and not to for L"), and Just_Buttons and MalteseXp open their slides with
`StartX+1`. Landing exactly left Just_Buttons' closed thinger a pink one-pixel lip.

**A target animation moves the object, not its XML.** `getXmlParam("x"/"y"/"w"/"h")` still answers
the declared value after `gotoTarget` has moved it; the first animated write
(`WasabiObject.moveForTarget`) keeps the original in the object's `declaredXMLParams` — off
`attributes`, so nothing draws, dumps or forwards it — `getXmlParam` reads it through `xmlParam(_:)`,
and `setXmlParam` — which *is* the XML — drops it. Alpha Media Player X5's EQ and Mute levers depend on it: on is
`setTargetY(getXmlParam("y") - 17)`, off is `setTargetY(getXmlParam("y"))`. Answered with the moved
position, off went nowhere and a second on put the lever 17px above its switch, out of sight
(2026-10-21).

**Alpha inheritance cascades to children.** `WasabiSceneNode.inheritedAlpha` propagates through the
scene tree during `append()`. The main `draw` method sets `context.setAlpha(alphaFraction *
inheritedAlpha)` once; per-drawer methods must NOT override it with their own `setAlpha` call or the
inheritance is lost.

### `getObject` skips a duplicate id that never came up

Ids are supposed to be unique inside a window and routinely are not: **304 duplicate ids inside one
group/layout across the 61-skin corpus**. Most are harmless, because nothing looks them up. The ones
that bite are the copy-paste leftovers a skin never removed, and those are usually dead in the way
Wasabi itself names — `isInvalid()`: an object whose `image`/`bitmap` names a bitmap the skin never
declares, so it has no size and can neither draw nor be clicked.

T800 carries one, and it cost the player its play button (B120). Its jaw stacks `Play` and `Pause` on
the same rect (105,288, both on `player.main.play`), the standard `play2pause.maki` pair; but
`player-normal.xml` declares a **second** `id="Pause"` earlier in the same group, parked at x=803 in a
177-wide layout on the undeclared `player.main.pause`. `getScriptGroup().getObject("Pause")` returned
that corpse, the script hid and showed it for the rest of the session, and the live jaw Pause — declared
*after* Play, so topmost-wins hands it every click — was never hidden. Pressing play sent `pause`, in
every playback state.

So the lookup answers with **the first match that came up**: a live match outranks a dead one, and
declaration order decides everything else. Two live duplicates still resolve to the first, and an id
that is only ever dead still resolves to it — ClassicPro asks for exactly those, since `isInvalid()` is
how a script probes for artwork a skin is free to remove. `findObject` shares the walk, so both spellings
agree. Across the corpus only **6** lookups have a dead candidate ahead of a live one (T800 `Pause`,
PaddPreview `balance`/`preamp`, micro `drawer`, EPS High-End `casseteroll2`, Nullsoft Media Player 10
`borderstretch`), which is the measured blast radius of the rule.

The general lesson for a dead control: when two objects share a rect, ask which one the *script* is
holding before touching the hit test. `WINAMP_MODERN_RENDER_CLICK` names the object that won the point
and the action it ran, and `WINAMP_MODERN_RENDER_PROBE` shows whether the object the script should have
hidden is still in the scene — a phantom shows up there with a `0.0, 0.0` size.

### `Map.loadMap(id)` covers the bitmap's **sub-rect**, not the whole file

`loadMap` takes a declared bitmap id as readily as a path, and a `<bitmap>` is routinely a *slice* of
a shared sheet:

```xml
<bitmap id="window.titlebar.menu.1" file="buttons.png" x="0" y="87" w="10" h="21"/>
```

A map of that id is 10×21 starting at (0, 87): **pixel (0, 0) of the map is pixel (0, 87) of the
file**. `getWidth`/`getHeight` answer the slice's size for the same reason. The *path* form has no
declaration behind it and stays the whole file, which is what ClassicPro's two width probes
(`read.suiframe.png`, `installed.png`) ask for.

**This one is silent when wrong, which is why it is worth a section.** Sampling the file's own origin
does not fail or return zero — it hands back a plausible colour from a real image, so every caller
reads a confident wrong answer. And both known callers are **self-checks a skin runs on its own
artwork**, which is exactly the shape that fails invisibly:

```maki
Map temp = new Map;
temp.loadMap("window.titlebar.menu.1");
if (temp.getARGBValue(0,0,3) != 0)                        // not fully transparent
  if (temp.getARGBValue(0,0,2)==255 && temp.getARGBValue(0,0,1)==0
      && temp.getARGBValue(0,0,0)==128) {                 // the template's (255,0,128) filler
    myGroup.hide(); disableMenu = true; bg_title.show();  // no menu bar for this skin
  }
```

ClassicPro's `mainmenu.maki` anticipates a skin that never cut its menu artwork and hides its own
menu bar for it. Reading (0, 0) of `buttons.png` gave it a transport button, the test never fired,
and four cPro skins drew five magenta boxes across the titlebar that Winamp never shows. The channel
index is BGRA (`getARGBValue(x, y, 0..3)` = B, G, R, A), pinned separately by `player.maki`.

### A `Map` that loads nothing is 64x64; `new PlEdit` is the playlist editor (2026-10-20)

Both turned up behind Ebonite's blank Album Art window, and neither is about covers.

- **Winamp's missing bitmap is 64x64**, and a `Map` over one reports that size. The corpus says so
  itself: 18 script tests compare a map against 64, nearly all of them "not found" checks
  (`getWidth() != 64`, `getWidth()==64 && getHeight()==64`). `SC:Cover` relies on it the other way —
  it sizes its `<AlbumArt>` holders by `ArtW/ArtH` from a map of a file name that is still `""`, and
  answered 0x0 that ratio was `0/0`, the holders came out 0x0 and the window stayed blank; Winamp's
  64/64 filled the frame. Only the size: its pixels still read 0 (`getValue`), so the `Map`-probe
  cover scripts' `getValue(0,0) > 0` still means "not found". ClassicPro's `installed.png` probe tests
  `!= 1` and is unaffected. `WinampModernScriptRuntime.missingMapSide`.
- **`new PlEdit` answers the singleton**, exactly as `new ColorMgr` does (`makeObject`). `SC:Cover`
  does `PeListener = new PlEdit` and reads the playing row through it; as a `.dynamic` shell
  `getCurrentIndex()` was `UNSUPPORTED` and its whole `onTitleChange` aborted.

### A script may call its own `onSetXuiParam` as a method

The same idiom already recorded for `onAction` and `onEqFreqChanged`: a XUI object's script hands
*itself* a param it computed, rather than one the markup declared. ClassicPro's Now Playing widget
resolves the skin's list background and feeds it to its own handler:

```maki
Color myColor = ColorMgr.getColor("wasabi.list.background");
String temp = integerToString(myColor.getRed()) + "," + …;
System.onSetXuiParam("bgcolor", temp);
```

Both halves of that were missing, and the failure mode is worth noting: an unsupported method aborts
the *whole handler*, so the two lines above took the widget's entire `onScriptLoaded` with them —
every Layer FX wire-up below them, its poll timer and its reflection height — and the widget drew as
an empty pane while `RENDER_SCRIPTS` reported only the first missing name. Fixing one moved the abort
to the next line rather than curing anything, which is the normal shape of this: **read `failed=` as
the first casualty, not the only one.**

`ColorMgr.getColor(id)` answers a `Color` with `getRed`/`getGreen`/`getBlue`, resolved through the
renderer's own path — references followed, gammagroup and the active colour theme applied — so a
widget that paints itself from the skin's palette cannot disagree with the palette.

### A runtime `setXmlParam` is also an `onSetXuiParam`

Wasabi delivers a param a *script* sets the same way it delivers one the markup declares, but scoped
to the programs the written object owns. `deliverXUIParams` runs once at load and only for XUI tags;
this is the other half.

ClassicPro's Widgets Manager is the measured case: `widgetsManager.maki` instantiates a
`widgets.manager.listitem` per widget and then *only* writes params on it —
`g.setXmlParam("widgetname", …)`, `"widgetauthor"`, `"widgetversion"`, `"widgetpos_main"` and the
rest — while `widgetManItem.maki`'s whole body is one `system.onSetXuiParam` switch. With the write
silent, every row drew its groupdef's placeholder text and dead buttons.

Two ordering traps come with it. `GroupList.instantiate` must start its subtree's scripts
**immediately** rather than queueing them behind the dispatch — the queue exists for `newGroup`'s
two-step create-then-`init(parent)` dance, where a script must not look around before it has been
placed, and `instantiate` has no second step. Deferred, all eight `setXmlParam` calls landed before
the handler was listening. And the object is configured the instant it is created, so the write and
the handler have to be in the same turn.

### Round-trip writes are per axis (B397)

`resize(x, y, w, h)` on a window is "not a move" only for the axes the script read first (`getLeft` for x, `getTop` for y). An unhosted layout reports (0, 0), so a script that writes x=0 after reading only `getTop()` — -Lithium- parks its bar at `getViewportLeft()` — is a placement, not a round trip.

### Shape-fitted layouts (B395)

A layout stating only `w`/`h` (or nothing at all, which would open at the classic 275x116: LayerONE's 286x139 body, B453; not inside a script-created `dynamic` container, where WTM's `cont.clear.ml` moved 461 to 200) (no `default_*`, `minimum_*`, `background`, `alphabackground`) grows to where its `sysregion` layers' opaque pixels end (`shapeFittedSize` in `WasabiRendererLayoutSizing.swift`), and the main window follows the post-start fit in `WinampModernMainWindowController` ("contentFit" resize). AR-7: 320 declared, 362 drawn.
