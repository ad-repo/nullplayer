# Loading a `.wal` skin

Reference for the `winamp-modern-skin-guide` skill: VFS mounts, the initialization passes, the retained object graph, and the coordinate conventions.

### VFS mounts

Fixed logical mounts only — the skin never sees a real path:

| Logical path | Backed by |
|--------------|-----------|
| `/Skins/<sanitized-name>/` | the `.wal` archive |
| `/Skins/<other skin>/` | another **installed** `.wal`, mounted lazily — see *Sibling skin mounts* |
| `/Skins/Default/` | Winamp's stock Modern skin — **usually nothing**, see *`@DEFAULTSKINPATH@` is an optional mount* |
| `/Plugins/classicPro/engine/` | the imported ClassicPro engine, when installed |
| `/System/` | code-supplied defaults via `WinampModernAdditionalMount` |

Path variables: `@WINAMPPATH@`, `@SKINPATH@`, `@COLORTHEMESPATH@`, `@DEFAULTSKINPATH@`,
`@SKINSPATH@` (= `/Skins`, the skins *collection* root — the whole Big Bento Modern family writes
`@SKINSPATH@\<Skin Name>\xml\player.xml`, 420 occurrences in the 36-skin corpus and all of them in
that family). Windows
separators, `.`, and `..` are normalized; a path escaping `/` is a hard error. A `*` wildcard is
allowed **only** in the final include component and returns sorted, deterministic results.

**`@HAVE_LIBRARY@` is a markup macro, not a path variable.** After the include graph is expanded,
every XML attribute value replaces it with `1`, because NullPlayer hosts a Media Library surface;
unknown `@…@` macros remain unchanged. The ordering matters: the resolved document is what surface
inventory, synthesis, type registration and object creation all read. Four measured skins put the
macro on a Media Library container's `default_visible`, while Defix also passes it to a script.

Cross-mount climbs work, which is how cPro-Bento reaches its engine:
`@COLORTHEMESPATH@\..\..\Plugins\classicPro\engine\load.xml`.

**A path a skin writes starting at the root means the *skin's* root** (B45). In Winamp the skin is
the filesystem it names, so `<include file="/standardframe/standardframe.xml"/>` reads from the skin
directory; here the skin is one mount inside a larger VFS, and taking that `/` literally lands
beside the mount rather than inside it. `WalVirtualFileSystem.resolve` therefore tries the literal
reading **first** and re-bases on `@SKINPATH@` only when nothing exists there — so this loader's own
entry paths, another mount, and every `@SKINPATH@`/`@SKINSPATH@` expansion (already absolute, and
which would nest the skin root inside itself if re-based) all keep resolving exactly as before. Only
paths written *raw* with a leading separator are re-based, and the fallback is what a failure still
names when neither reading exists. **1 site in the 36-skin corpus**
(`rg -o 'file="[/\\][^"]*"' "$corpus"`) — Shield_Amp's `xml/pledit-normal.xml:3`.

**A missing `<include>` is a warning, not a failure** (Phase 35) — Winamp warns and carries on, and
two shipped skins (`Itemskin`: `xml/eq.xml`, `Overdrive_2`: `xml/pledit-elements.xml`) name a file
their archive does not contain. The expander skips it, records `resourceMissing` at `.warning`, and
expands the rest of the document; this is the same tolerance `WasabiSkinInitializer` applies to a
missing bitmap, cursor or TTF. **Scoped to the skin mount:** the tolerance only covers a path that
resolves inside `@SKINPATH@` — or inside `/Skins/Default`, the one root a skin may name with nothing
behind it (see *`@DEFAULTSKINPATH@` is an optional mount*). An include that climbs into another mount — the ClassicPro engine line
above — still fails the load, because that one means *the engine is not installed*, and a skin that
loads and draws almost nothing is worse than a named error. Cycles, depth, expansion limits, path
escapes and unresolved variables are all unchanged: still hard errors.

**The tolerance covers the include that names the missing file, and nothing deeper** (B45). It used
to wrap the recursion as well, which attributed every depth to the outermost node: one unfound
include discarded everything its *parent* file contained, silently, and under the parent's name.
Shield_Amp's `xml/pledit.xml` is a `<container id="Pledit">` whose only child is
`<include file="pledit-normal.xml"/>`; that file's own root-relative include failed, the whole of
`pledit-normal.xml` was dropped, and the container was built **empty** — a playlist window the PL
button could never open, reported by the render sweep only as `dropped container: Pledit (no
layout)`. It also laundered the one failure the skin-mount scope exists to keep fatal, since a
ClassicPro engine include nested under an ordinary in-skin one was judged by the *outer* path.

### A container root's id has to be unique, and the source location says how to make it so

Every consumer downstream of expansion addresses a window by its **id string** — `WasabiSceneRenderer`'s
`containerID`, the Skin Windows menu, `TOGGLE`'s container fallback, and the per-container layout and
frame persistence in `WinampModernSkinState`. A second container root claiming an id another already
holds is therefore unreachable: it is never the answer to a lookup for that id. Two causes produce
that shape, and they want opposite answers, so `WasabiSkinInitializer` keys the first declaration's
**source location** and compares (B96):

- **Same location — one declaration reached twice.** A skin that includes the same file from two
  places gets two container roots out of one `<container>`; `jvc.tape.v0.5` reads `xml/pledit.xml`
  from both `skin.xml` and `xml/amp.xml`, and its `Pledit` came out twice. The repeat is **dropped**,
  with a `duplicateIdentifier` warning. This is the container-root half only — re-including an
  elements file to share its resources and `<groupdef>`s is ordinary Winamp practice and is untouched
  (see the duplicate-definition rule below). B75, a skin that runs every handler twice because it
  includes the same *script* twice, is the script-side sibling and is still open.
- **Different locations — two declarations sharing an id.** `WMP11-BlueVU/xml/VU-Meters.xml` writes
  `<container id="Meter" name="VU Meters Large">` and then `<container id="Meter" name="VU Meters
  Small">`. Both are windows the skin means to ship, so both are **kept**, and the second is renamed
  to `Meter#2` (`#3` for a third, and so on) so it can be addressed. The **first** keeps the declared
  id, which is what Winamp's own container table answers with, so `getContainer("Meter")` and every
  persisted key resolve exactly where they did. The skin's `name=` is untouched — that is what the
  Skin Windows menu shows, and it is the only thing telling the pair apart to a user.

Corpus: one rename (`WMP11-BlueVU`) and one drop (`jvc.tape.v0.5`) across all 70 archives then installed; every other
skin takes the identical path, because the branch only fires on a repeated container-root id.

**Do not read `resolved=0` on a repeated container id as an engine defect.** The render dump keys its
renderers by container id and tears each one down at the end of its turn, so before this a duplicate
id took two turns on one renderer and the second ran against a **torn-down** cache — reporting
`resolved=0` and listing the *first* container's bitmap ids as missing. That is the harness, not the
skin's resource scope. `jvc.tape`'s `Pledit` missing `pl.button.bg` and `pl.button.small` is a real
and separate two-bitmap miss.

#### A container re-declared *inside* itself is the same window (B270, 2026-10-26)

The nested case is a third shape, settled at include expansion (`WalXMLDocumentLoader.expand`), not
in the initializer: a `<container>` whose direct child is a `<container>` with the same id (case-
insensitive) takes that child's children in its place, and the outer's attributes stand.
Official_Zwan_Skin's `xml/player.xml` opens `<container id="main">` around
`<include file="player-normal.xml"/>`, which declares `main` again around `normal`, `shade` and
`Thinshade` — the only player the skin ships, so the skin's own evidence is that they are `main`'s
layouts. Before, the outer `main` held only a nested container, had no layout and was dropped. A
nested container with **another** id is left alone. Gold+silver at the time: Zwan was the only skin
whose render changed.

### What the XML parser tolerates, and what it still rejects

`WalLenientXMLParser` accepts multiple roots and raw ampersands. It also, since B33, accepts a file
that **runs out before it closes everything it opened**: the EOF check emits a `malformedXML`
**warning** at the open tag's location and returns the tree. Nothing is lost by doing so — a node is
attached to its parent (or to `roots`) when it *opens*, not when it closes, so by the time the check
runs the unclosed tag already holds all of its children and every sibling written after it.
`maximumDepth` still bounds how much can be left open, so nothing about the sandbox changes.

`Shield_Amp` is the measured case and was the only skin of the 30 then installed that failed
outright:
`opensource_notifier/notifier.xml` opens two `<container>`s, closes one, and ends on a
`<script file="…"/>`. Winamp loads it. The throw cost the skin all nine of its surfaces.

`parse` therefore returns `WalParsedXML { roots, diagnostics }` rather than `[WalXMLNode]`, and
`WalXMLDocumentLoader.loadFile` folds those diagnostics into the document's own list, so the warning
reaches the compatibility report like any other. Still hard errors, unchanged: an **unexpected
closing** tag (a `</foo>` matching nothing on the stack — no corpus skin does this, so it stays strict
until one demands otherwise), an unterminated comment, declaration, tag or attribute value, a tag
with no name, and every depth/node-count bound.

**An attribute value is normalized as XML says** (B261): a literal tab or line break inside it is a
blank, and only a character reference (`&#09;`, `&#10;`) is the character. H2O Liquid lines its
CPU-usage columns up with blanks and literal tabs, which meet only at one blank per tab; RODE 3 Lite
wraps its About text across source lines *and* writes `\n`, and kept as breaks the two doubled every
line and ran the text into the logo below it.

### A byte order mark decides the encoding, and it has to be read before the fallback chain

`WalXMLDocumentLoader.decodeText` sniffs the mark — UTF-32LE/BE, UTF-8, UTF-16LE/BE — strips it, and
only then falls through to the old chain of UTF-8 then ISO-8859-1. **The order is the whole point.**
ISO-8859-1 maps all 256 byte values, so it accepts any input whatsoever and can never report a wrong
guess; a decoder chain ending in it has no failing branch to hang a third encoding off. Before B93 a
UTF-16 file failed UTF-8 (on `ff fe`, which is not valid UTF-8), landed on ISO-8859-1, and came back
as one character per byte with the nulls intact — so the parser read `ÿþ<\0g\0a\0m…`, scanned every
`<` as an opening tag, matched no `</` against any of them, and climbed until the depth guard threw:

```
colorthemes.xml:260:6: [xmlDepthExceeded] XML nesting exceeds 256 levels.
```

The guard was right and the skin still did not load. `cpro2_dark_aluminum` is the measured case, and
it was refused outright. Note the two orderings that matter inside the sniff: `ff fe` opens **both**
UTF-16LE and UTF-32LE, so the 4-byte marks are tested first, and a UTF-8 mark is *stripped* rather
than decoded, or a leading U+FEFF sits in front of the first tag.

Reach was measured at 3 files across the corpus and only the one on an include path was fatal
(`languages/Wasabi.xml` in both Big Bento Modern editions is never included). **Treat that as a
floor, not the reach** — Windows XML tooling emits UTF-16 by default, so an author on Windows
produces one without deciding to.

### `loadMap("file.png")` resolves against the **skin**, not the calling script

`Map.loadMap` takes either a declared `<bitmap>` id or a path, and the path form is relative to the
skin — an engine's scripts live in their own mount and read the *skin's* artwork by bare filename.
ClassicPro's `player.maki` sizes the Winamp corner bolt with `loadMap("buttons.png")` and gives the
button its `image`/`downImage` only when `getWidth()` answers 332; resolved beside the script (in
`/Plugins/classicPro/engine/one/scripts/`) the file was never found, the width came back 0, and the
logo was invisible at rest — its `hoverImage` is the only artwork the markup declares, so it appeared
only under the pointer. Try the script's own directory first, then `vfs.skinRoot`, and require the
file to **exist** at each step rather than returning the first path that merely canonicalizes.

### Sibling skin mounts

An **overlay skin** is written against another skin: its own archive ships only what it changes and
it pulls the rest out of the base skin's directory by name through `@SKINSPATH@`. Both *Light*
editions of Big Bento Modern are overlays — 6 of the 8 includes in their `skin.xml` come from the
base archive, only `color-presets.xml` and `system-colors.xml` are their own — which is exactly how a
one-palette variant ships as a 300 KB archive.

So the VFS mounts a sibling **lazily**: when a path lands under `/Skins/<name>/…` that **no mount
already owns**, `WalVirtualFileSystem.mountSiblingIfNeeded` asks `siblingMountResolver` for it and
mounts what comes back at `/Skins/<name>`. `WinampModernSkinLoader` installs that closure; it looks
in the directory holding the archive being loaded first (so a `.wal` opened from `~/Downloads`, or by
the render-dump harness, finds the sibling next to it), then in
`WinampModernSkinImporter.defaultDestinationDirectory()`, matching `safeMountName(basename)`
case-insensitively — a *sanitized* name comparison, never a host path built from a skin-supplied
string.

- **The skin's own self-references never reach the resolver.** Big Bento writes
  `@SKINSPATH@\Big Bento Modern\…` 159 times for its *own* files; its own mount owns those paths, so
  the "no mount owns it" gate short-circuits every one. Do not add a self-mount special case.
- **Bounded** (security-model rule 2): at most **4** sibling archives per load (`entryLimitExceeded`
  past it), each opened with the same `archiveLimits` as the main skin, and a name the resolver
  answers `nil` for is memoized so a hostile skin cannot force one directory scan per reference.
  No cycle detection is needed — a name is mounted at most once and include cycles are caught by
  `WalXMLDocumentLoader`.
- **A missing base names itself.** `missingRequiredMount` — *"This skin requires the skin 'X' to be
  installed."* — is deliberately **not** `resourceMissing`, so it bypasses both tolerance blocks that
  would otherwise swallow it into a half-loaded skin (the missing-include warning above, and
  `resolveSkinResource`'s `@SKINPATH@` fallback). Same rule as the ClassicPro engine: *the thing you
  need is not installed* stays a named, hard failure. There is deliberately **no** renamed-archive
  leniency: falling back to the current skin's mount would silently draw an overlay against the wrong
  artwork.

The contract this puts on the user: **the installed filename must match the skin name the overlay
asks for.** `Big Bento Modern.wal` renamed is `Big Bento Modern Light` failing to load.

### The bundled default skin (2026-10-12)

**NullPlayer ships one `.wal` skin: iTunes Miniplayer**, by spacecowgoesmoo, redistributed with the
author's permission (#540), so Modern mode comes up on a real skin on a first run.

| | |
|---|---|
| Artifact | `Sources/NullPlayer/Resources/Skins/iTunes Miniplayer.wal` (committed as released, ~1.1 MB) |
| Updating | Copy the new release over it **under the same versionless name**, bump the version column of the `itunes-miniplayer` row in `scripts/third_party_components.tsv`, run `scripts/generate_third_party_notices.sh`, then `scripts/validate_notices.sh` |

**Never put the version in the filename.** The skin scopes its saved font and size choices by
archive filename (its README says so), and the filename stem is also what `selectSkin` persists
under `winampModernSkinName`. A versioned name would reset both on every update.

**The filename is the identity, the title is not.** `installedSkins()` and `bundledDefaultSkin()`
both derive a skin's name from its filename stem, so `WinampModernSkinImporter.bundledDefaultSkinName`
(`iTunes Miniplayer`) must match the archive's stem. It is what the mode loads before any import and
what **Remove “name”...** falls back to. Unlike Classic's `NullPlayer-Silver.wsz` it **is listed in
the skin menu**, so a user who imported others can pick it again; it is never removable.
`selectedSkin()` owns that fallback: a stored name that matches nothing — no key, a removed skin, or
an earlier default's name carried over by an upgrade — resolves to the bundled default, not to
whichever installed skin sorts first (that happens only in a build missing its bundled skin).
`trashSkin` only clears the key. *Which skin is selected* and *which skin is loaded* are different
questions: a stale key, a failed load (placeholder), or a debug `-winampModernSkinPath` launch
separate them. Anything asking which skin is on screen reads the window controller's
`loadedSkinName` — `AppStateManager`'s main-frame save and restore do, so a size is recorded under
the skin it belongs to and a size saved under a retired name is not put back on the default.

**Picking vs. removing.** `availableSkins()` is the user's imported skins plus the bundled default:
the menu lists it and `selectedSkin()` matches a stored name against it, falling back to the bundled
default. A skin the user imported under the default's name replaces the bundled copy in that list.
`installedSkins()` stays the *user's* library (files in Application Support) and nothing else — the
Phase 2 importer test pins that — and is what `removableSelectedSkin()` checks, so the bundled
default never offers **Remove**. The bundle is searched on the same three paths
`WindowManager.findBundledClassicSkin` uses, because SwiftPM's resource bundle, the raw
`swift build` output, and the assembled `.app` put resources in three different places.

**The check before committing an update.** Render it through the dump harness with a corpus
directory holding just that archive ([harness.md](harness.md) → the corpus render sweep):

```
WINAMP_MODERN_WAL=<dir with only iTunes Miniplayer.wal> \
WINAMP_MODERN_RENDER_DUMP=<out> WINAMP_MODERN_RENDER_BITMAPS=1 \
  swift test --filter WinampModernRenderDumpTests
```

Two lines have to hold, and **look at the PNG** too — they are structural and say nothing about what
was drawn:

```
RENDER-DUMP compatibility level=full
BITMAPS main/normal: resolved=<n> missing=
```

Anything less than `full`, or a non-empty `missing=`, means the default skin is exercising a
degraded path — which is exactly the thing a user's first run must not do.

### `@DEFAULTSKINPATH@` is an optional mount, and the only one

`@DEFAULTSKINPATH@` means Winamp's **stock Modern skin**, which sits beside the user's own skins in a
real installation. NullPlayer ships none, so `/Skins/Default` is normally empty. A skin names it to
borrow windows it does not style itself: canum's `skin.xml` pulls `xml/eq.xml`, `xml/thinger.xml` and
`xml/pledit.xml` out of it, and there is no reason to expect the corpus to stop at one.

Two rules, both of which cost canum its whole load before B92:

- **It carries a trailing separator**, set through `setVariable(…, trailingSeparator: true)` exactly
  like `@SKINPATH@` and `@COLORTHEMESPATH@`, because skins concatenate a filename straight onto it.
  Assigned bare, `@DEFAULTSKINPATH@xml/eq.xml` canonicalises to `/Skins/Defaultxml/eq.xml` — and the
  fused name comes back out of the sibling mount verbatim, as *"requires the skin 'Defaultxml'"*.
  **A mount name in an error that is two words run together is this bug**, not a corrupt skin.
- **An unanswered path under it is `resourceMissing`, not `missingRequiredMount`.**
  `mountSiblingIfNeeded` returns `false` for this root rather than throwing, so the include expander's
  skipped-include warning applies (`WalXML.isInsideSkin` accepts `/Skins/Default/` alongside
  `vfs.skinRoot`) and `WasabiSurfaceSynthesizer` then builds the surface out of **the skin's own
  frame**. That is nearer to what the author asked for than refusing the skin.

**Do not alias `Default` onto `winampmodern566.wal`.** It is the *Winamp5 Base Skin*, a reference
subset: it has `xml/pledit.xml` and neither `xml/eq.xml` nor `xml/thinger.xml`, so two of canum's
three includes would still fail — and the shipped stock skin they were written against is not in the
corpus at all. A skin genuinely installed as `Default.wal` is still mounted and still resolves; that
path is unchanged.

**A climb out of the root is rebased onto the skin (B321).** Braun_CC_50 writes
`@DEFAULTSKINPATH@/../about/about_fg.jpg`: the author's own `about/` folder beside the stock skin,
which a shipped `.wal` carries inside itself. When the literal `/Skins/about/…` finds nothing,
`resolve` retries it under the skin's root. 1 of 1091 corpus archives does this.

**This is the only optional root.** Every other absent sibling mount stays the hard, named
`missingRequiredMount` above, and so does the ClassicPro engine — an overlay drawn against missing
artwork, or a cPro skin with no engine, must say so rather than half-load.

### The pipeline

```
.wal file
  └─ WalArchive              validate + bound (ZIP, read-only, on-demand inflate)
      └─ WalVirtualFileSystem  mount at /Skins/<name>/, resolve @VARS@, case-insensitive
          └─ WalXMLDocumentLoader  parse skin.xml, expand <include>/<elementinclude> + globs
              ├─ WinampModernSurfaceInventory   what the skin declares (pre-graph, bounded walk)
              └─ WasabiSurfaceSynthesizer       append windows for missing surfaces
                  └─ WasabiSkinInitializer  6 ordered passes → registries + retained graph
                      ├─ WasabiSceneRenderer   graph → Core Graphics
                      ├─ WinampModernScriptRuntime  MAKI programs bound to graph objects
                      └─ WinampModernHost      the only door to AudioEngine
```

Synthesis sits **before** initialization on purpose: synthetic XML must go through the same
registration, inheritance validation, object creation, and script binding as the skin's own. After
`scripts.start()`, `WinampModernSurfaceCoordinator` reconciles the catalog against the containers that
actually opened.

`WinampModernSkinLoader.load(from:additionalMounts:)` is the headless entry point for the whole
left column and returns a `WinampModernLoadedSkin`. Every test and the window controller go through
it — there is no second path.

### Initialization passes

`WasabiSkinInitializer` runs six explicit, tested passes, in this order:

1. resource registration
2. groupdef/XUI registration + inheritance validation
3. object creation
4. script binding
5. initialization
6. first-paint preparation

Group semantics worth knowing:

- `inherit_group` **is** the inheritance edge (depth limit 64, cycle-detected). The derived group
  wins on **children** as well as attributes: a derived child that redeclares an inherited `id`
  replaces that child **in the base's slot**, so the base's draw order survives, and any other
  derived child appends. An inherited child the derived group is silent about still draws.
  Appending both lists instead built the whole subtree twice (B116): WMP11-BlueVU redeclares
  `wasabi.frame.layout` at `h="-69"` where `wasabi.standardframe.nostatusbar` has `h="-12"`, and
  `RENDER_PROBE main/normal` showed both — 354x135 *and* 354x78 — each dragging a duplicate
  `frame.top.middle` (edge strips, titlebar, caption buttons) drawn every frame. The duplicates
  landed mostly on top of each other, which is why it read as cost rather than as a visible
  defect. Keeping the un-redeclared children is load-bearing in the other direction: that skin
  never redeclares `frame.bottom`, and dropping the base's children would take its bottom border
  with them. `WasabiSkinInitializer.merging(inherited:with:)`.
- `embed_xui` is retained as metadata and is **not** an inheritance edge. It does two jobs: the
  instance's children are created under the object it names, **and** that object *is* the XUI, so the
  pointer events it receives are forwarded to the embedding group. Defix's `bento.tabbutton` embeds a
  `mousetrap` button while the core script hooks `onLeftClick` on the group (`switch.ml`) — without
  the forwarding every tab lit up under the pointer and switched nothing.
  The instance's `content=`, `title=` and `children=` pass to the embedded object too, which then
  builds the body they name (`buildHostedWidgetBody`). 1010 Fullscreen's `Deimos:ConfigPage` wraps a
  `Wasabi:TitleBox` and its `Deimos:ConfigSheet` a `Wasabi:TabSheet`; the widget was already built
  from the template when these reached it, so every Preferences page was an empty box (B214).
- A skin's `<groupdef id="wasabi.tabsheet">` **restyles** Winamp's tab sheet, which still builds the
  pages it is given (Mac OS X Panther, Anunaki). Only a skin's own `xuitag="Wasabi:TabSheet"`
  groupdef under another id replaces the widget and leaves its pages to the skin.
  The restyle is the **content** background: it sits in a group below the tab strip, where Winamp
  draws its buttons; laid over the whole sheet, Panther's grid painted the tabs out.
- `xuitag` registers a custom XML tag name for group instantiation.
- A duplicate definition does **not** replace the earlier one wholesale: every version is kept, and a
  `<group>` expands the version in force *where that group is written*. Winamp's parser is streaming,
  so an id redefined mid-document serves the groups after it and leaves the ones before it alone.
  T800 is the measured case — it gives `player.main.cms` one body for its full player and a
  completely different one for its shade layout; last-wins gave the full player the shade's controls,
  most of which then fell outside the canvas and were culled, leaving every button in the skin dead.
  `WasabiGroupDefinition.documentOrder` is the node's pre-order index in the expanded document
  (`documentOrder(of:)`); `definition(forInstance:documentOrder:)` picks the newest version at or
  before it. Template children inherit the position of the reference that expanded them, which is
  when Winamp would have read them. Two deliberate leniencies: a reference with no document position
  (`System.newGroup`, a synthesized node) takes the newest version, and one that precedes every
  definition of its id takes the first rather than nothing. The redefinition still warns —
  **but only when it actually differs** (B29). A skin sharing an elements file between two containers
  re-includes every resource and `<groupdef>` in it, which is ordinary Winamp practice and was 198 of
  LOBE's 233 findings; a definition is compared on what it *is* (a resource: kind + logical file +
  attributes; a groupdef: XUI tag, `inherit_group`, `embed_xui`, defaults and the whole template
  subtree via `WalXMLNode.isStructurallyEqual(to:)`), with the source location ignored. Corpus:
  1343 → 851 diagnostic occurrences over the 30 skins then installed, and every differing redefinition still reported.
- A redefined **bitmap** is later-wins (the registry has one entry per id), which is what Winamp 5
  skins are written against: cPro-Bento's `custom-element-overide.xml`, included after the
  ClassicPro engine's `load.xml`, is the skin's look, and SpongeBob_Squarepants (`version="1.2"`)
  redefines `main.vol.*` for its EQ shade. **A document declaring `<WinampAbstractionLayer
  version>` below 1 takes the definition in effect where each container is declared** (B401,
  `WasabiWinamp3BitmapScope`): an attribute naming a redefined id is pointed at a private
  `<id>@winamp3.<order>` copy of the earlier definition. Lapis_Lazuli (`0.8`) defines `glass` as its
  dome sheen before the player and as a 195x21 bar in `standardframe.xml` after it, and its Winamp3
  screenshot shows the sheen. `0.8` is not Winamp3-only (141 of 315 gold+silver skins declare it,
  T800 and Bio-Nid among them), but the rule changes the resolution in 4 of them and the render in
  Lapis and a 3px corner of NightWing_II's playlist. Rewritten once at load: a script's
  `setXmlParam("image", id)` still gets the last definition. A rule keyed on that version for
  anything wider, such as clipping a layout to its backing, reached 97 skins and was reverted (B411).
- `registerWasabiStandardLibrary` seeds the curated `wasabi.*` base groups that ship inside Winamp
  rather than in the archive. Skin/engine definitions register first and always win. A base outside
  the curated set warns and is dropped rather than failing the load.
  - The shells are **identifier-only on purpose** — a body would push structure we invented into every
    skin that inherits it. `wasabi.titlebar` is the one measured exception: a clean-room
    `<text default=":componentname">` filling the box, because CornerAmp instantiates
    `<Wasabi:TitleBar>` inside its own standard frame and never defines the tag, so every CornerAmp
    window came up with a nameless title bar. It invents no artwork (CornerAmp ships no
    `wasabi.titlebar.*` bitmaps) and adds exactly one node per framed window.
  - Two alias passes, and the order matters: `WasabiStandardFrames.conventionalXUITags` runs *before*
    seeding (its destinations are the skin's own groupdefs), `wasabiStandardLibraryXUITags` *after*
    (its destinations are the shells). Both only fill an *unclaimed* tag, so a skin's own `xuitag=`
    always wins. The standard-frame pairs are in **both** lists on purpose — a skin that declares
    the groupdef is aliased to its own in the first pass, and one that declares none falls through
    to the shell in the second. Before B95 they were only in the first, so a skin with no frame of
    its own left `<Wasabi:StandardFrame:*>` resolving to *nothing at all*.

#### A standard frame the skin never defined instantiates its own client area (B95, 2026-09-01)

A `<Wasabi:StandardFrame:*>` **names its body by group id** — `content="player.content.group"` —
and in real Winamp the frame's own `standardframe.maki` does the `newGroup(getParam("content"))`.
A skin that ships that groupdef ships the script with it; a skin that expects Winamp's ships
neither, so the named group never entered the graph at all. Not undrawn — **absent**, the same shape
as [`WasabiTitleBox`](rendering.md) and `<Wasabi:Frame>`'s two panes.

`Winamp 3.0 Default` — Nullsoft's own *"Winamp3 Base Skin"* — is every full-size layout of one such
frame, and it measured **9 nodes, `resolved=0`**: a blank white 275x116, the only skin in the corpus
that loaded and rendered nothing. Its windowshade layouts are plain groups and always drew fine,
which is what isolates the cause to the frame rather than to the skin. B95 was filed against the
missing `wasabi.*` chrome bitmaps; that is real but it is the *survivable* half — Formamp and
corneramp_redux are missing part of the same set and render acceptably. The frame is the fatal half.

`WasabiStandardFrames.contentGroupNode` supplies the client area and the initializer expands it onto
the frame **instance**, beside the `<Wasabi:TitleBox>` and `<Wasabi:Frame>` expansions, gated on
`!claimedBySkin`. Three things worth keeping:

- **`contentInset` is measured, not chosen.** `Winamp 3.0 Default`'s `placeholder` sits at `6,5` in
  its content group and lands at `11,20` in the skin's own `screenshot.png`, which puts the client
  origin at `5,15`; its resize grip is a 16px sprite at `254,85`, so the client must be at least
  270x101 inside a 275x116 window. That is the whole derivation of `(5, 15, -5, -15)`.
- **The title strip goes on the instance, never in the shell's body.** The shell is also reachable
  as an ordinary base — EPS's notifier writes
  `<group id="wasabi.standardframe.nostatusbar" x="0" y="0" w="0" h="0" relatw="1" relath="1"/>`
  and wants the empty base it asked for. Putting the strip in `shellTemplateChildren` pushed a stray
  object into it, and `testEveryOtherShellStaysIdentifierOnly` is the guard that caught it.
- **`window.titlebar.title` is the one object such a skin addresses by name.**
  `<sendparams target="window.titlebar.title" default="WINAMP"/>` is how `Winamp 3.0 Default` names
  its own player, so the strip carries that id or the send lands nowhere.

Reach when this landed: **5 skins, 18 layouts** — `Winamp 3.0 Default` (8 layouts, blank → fully
drawn), TomK (`gallery` and `colorwnd`, empty windows → the image gallery and a working theme list),
corneramp_redux (5), Overdrive_2 and jvc.tape (playlist titles). The other 31 skins of that corpus, and its 531 layouts,
in the sweep are pixel-identical.

**An undecodable image degrades; an oversized one still fails.** A `<bitmap>`/`<cursor>`/
`<bitmapfont>` whose file *exists* but has no valid image metadata registers **without** its
`logicalFile` and records an `invalidImageResource` **warning** — the renderer already answers `nil`
for an image it cannot decode, on every path. The Big Bento Modern Windows 10 edition ships a
zero-byte `window/no_alb_art_shade.png`, and that one dud PNG failed the *whole* skin. The memo is
per resolved path, so a second `<bitmap>` naming the same dud file degrades too. `validateImage`
itself is unchanged and `imageDimensionsExceeded` stays a hard error: that one is the *bound*, not a
content problem, and so is every traversal/escape/variable failure.

#### An attribute that names an image file gets an implicit bitmap (B94, 2026-09-01)

Wasabi creates a bitmap on the skin's behalf when an attribute names an image **file** where a
declared `<bitmap>` id was expected, so `image="play/Bar.png"` is as good as `image="volume.bar"`.
Resolving only the declared form left a skin authored entirely that way drawing none of its own
artwork: Darjah 1 declares no `<bitmap>` for its player at all, both of its layouts reported
`resolved=0`, and it fell back to NullPlayer's generic transport over a plain background. **606 such
declarations across 9 corpus skins** — Pure Inspired 184, K-jr 133, MoonLight 78, Darjah 1 75,
the three DewyTears editions 40 each, WMP11-BlueVU 10, Itemskin 6.

A second registration pass over the expanded document walks every node's attributes and, for a value
ending in `.png`/`.jpg`/`.jpeg`/`.gif`/`.bmp` that resolves to a real image in the skin, registers a
bitmap under the path string itself. Doing it here rather than at the ~24 sites that read a bitmap id
is what makes one change reach all of them — layers, buttons, sliders, an `animatedlayer`'s frame
count, `Map.loadMap`, and a script's `setXmlParam("image", …)`. The path resolves through
`resolveSkinResource`, so the declaring file's own directory is tried first and the skin root second:
Darjah writes `image="Player/Normal.png"` from `xml/player-normal.xml`.

Four bounds, all pinned in `WinampModernB94Tests`:

- **It runs after every declaration and never displaces one.** A `<bitmap>` keeps its id, its crop
  and its gamma group; an implicit bitmap is only ever created for an id nothing else claims,
  `<elementalias>` included.
- **It is the whole file.** A path form declares no `x`/`y`/`w`/`h` and no `gammagroup`, so there is
  no crop and no colour-theme tint — the same reading `background=` already takes (B90).
- **It never answers a colour request.** `registerImplicit` does not touch `colorsByIdentifier`.
- **It is not a declaration**, and `WalResourceDefinition.isImplicit` says so, because one caller has
  to tell them apart. `fontSheet` reads `<bitmapfont file=>` as an id first and a path second, and
  the id branch must take a **declared** bitmap only. An implicit id is skin-wide (below), so with two
  directories each writing `font.png` it can hold another font's file, while `logicalFile` was
  resolved for this one. Tint is not the reason: a `gammagroup` on a `<bitmapfont>` does nothing, and
  MMD3's ticker, time, KBPS and KHZ are the sheet's own white in Winamp 5.9.2 (`rendering/colour.md`).

**The id is the path string, so it is skin-wide.** Two files that write the same relative path from
different directories — `a/a.xml` and `b/b.xml` both saying `background="bg.png"` — get one implicit
bitmap, the first file's; the second never reaches the directory-relative lookup in
`bitmap(background:declaredIn:)`. Nothing in the corpus has been seen to depend on either reading,
and this is not measured against Winamp; checked 2026-10-25 while keying the group alpha-mask cache,
whose per-file key cannot help while the bitmap underneath is shared.

The file gets the same `validateImage` check a declared `<bitmap>` gets, sharing its memo; a failure
just declines to create the implicit bitmap, with no warning — nothing asked for the file yet, so
there is no skin to fail. A path-shaped value the archive does not contain still registers nothing
and still draws nothing, which is Darjah's remaining `play/on.png` (the file it ships is
`player/On.png`, a different directory — Winamp misses it too).

Corpus sweep, 549 renders: **62 changed across 13 skins**, every one an improvement, and MMD3 and
mmd3 byte-identical once the `fontSheet` bound was in. Two structural changes, both correct: the five
DewyTears `main` layouts resize 275x116 -> **299x113**, which is the exact size of the
`player/background.png` that now resolves, and Darjah's `main/du` drops the fallback transport node
it no longer needs.

### A skin's settings must start in a state its own scripts can express

`WinampModernConfigDefaults.apply` runs in `WinampModernSkinLoader.load`, **before** the runtime is
handed out, because a skin lays its windows out from these values inside `onScriptLoaded` — a seed
written afterwards arrives a whole layout late.

It exists for one shape, and the file is meant to stay nearly empty: a set of `cfgattrib`s the skin
treats as a **radio group** (its own `onDataChanged` forces exactly one member to `"1"` and zeroes the
siblings), where every member is registered with a `"0"` default. A profile that has never run the
skin then lands **all-zero — a state the skin has no branch for**, and Winamp only avoids it because
its config file already carries a choice. Big Bento Modern's tab strip is the measured case (BB29):
`tabswitch.maki`, `tabcontrol.maki` and `tabbutton.maki` are each a three-way `if` with no `else`, so
all-zero skipped every branch, the strip's divider kept its markup `x` of 0 and drew *over* the icons,
and its button was dead for ever — `onLeftClick` only cycles *between* the three states.

Two properties make it safe to keep: it is keyed on the skin's **own markup** (the group is only
considered when the document binds a control to a member, and the section GUID comes from that
binding, so a skin that declares none of them is untouched), and it is idempotent — once any member
reads `"1"`, whether from this seed or from the user's own pick, nothing is written again.

> **This is not the place for "the skin looks nicer this way."** The value seeded has to be the one
> the skin's *markup* is already laid out for, so it restores the author's arrangement rather than
> choosing a look. Bento's markup ships `sui.tabs w="40"` / `sui.components x="57"` — the exact
> numbers its icons branch writes — which is what makes `Tabs: Icons` the authored start.

### Retained graph and coordinates

**`findObject` is the wide lookup, `getObject` the narrow one.** `getObject(id)` searches the
receiver's own subtree; `findObject(id)` searches that subtree **first and then the rest of its
layout** (its container when it has none; next paragraph), which is the whole reason a skin reaches for one name over the other. Defix's core
script holds `sui.content` and asks it for `switch.ml`, a tab button in a *sibling* subtree: resolved
from descendants alone, all five tab lookups came back null and the script bound its handlers to
nothing, so the SUI never changed tabs. The nearest match still wins, so a skin with the same id in
both places keeps getting its own.

**"The rest" is the receiver's layout, not its container** (B298). A layout is a window, and a skin
that declares one script in several layouts means each copy to bind its own window's objects.
StarTrek_LCARS_AMP_PADD_II loads `main.maki` in five groups across `normal` and `compact`; widened to
the container, every copy's `findObject("Rew5s")` reached the one normal-layout button, and one
stopped click ran `previous()` five times. Ashen's Lite and Mini volume bars never moved (their copies
of `volumebyframe.maki` drove Normal's), and motorhead's shade script hooked Normal's buttons. A
receiver outside any layout still widens to its container. Two copies **in one layout** still both
bind: StarTrek's `player.normal.playbuttons` copy needs `songticker` from its sibling `player.normal`
(the author's own comment, and a `messagebox("ooch!!")` if it is null), so the sibling's copy reaches
`Rew5s` the same way, and a stopped click calls `previous()` twice. That is the skin's doing under any
rule that serves its songticker. `WINAMP_MODERN_FINDOBJECT_CONTAINER=1` is the A/B switch.

`WasabiObjectGraph` owns every node (including detached ones). IDs are monotonic and deterministic
for a deterministic expanded document, which makes `snapshot()` the golden-test surface. XML `id`
values are attributes and are **not** unique, so `objects(xmlID:)` returns an array.

Geometry stays in **Wasabi top-left coordinates** throughout the graph. The signed-anchor rule is
encoded in `WasabiGeometry`:

- `x=-60 relatx=1` → `parent.width - 60`
- `w=-120 relatw=1` → `parent.width - 120`
- same for Y/height; missing dimensions use the intrinsic size

**The `relat*` flags are `atoi(value) != 0`, not `== 1`.** Skins ship other numbers and mean nothing
by them beyond "relative": Big Bento Modern's dimmed album-art backdrop is `relatw="2" relath="2"`,
Ebonite_2_1 has six declarations at `relatw="2"`, and The_Nokia_5220 has two at `relatw="5"`. Read as
`== 1` every one of those silently fell back to **absolute** geometry — which is how Big Bento's
oversized backdrop came out as a *small crisp second copy of the album cover* beside the real one, a
defect that reads as "the album art is drawn twice" and sends you looking at the album-art code.

Two traps in the same attribute:

- **Do not read the number as a percentage.** It fits the values that first suggest it — Bento's
  `99`/`100`, Ebonite's `85`/`93` — and then breaks on Ebonite's own `group w="0" h="0" relatw="2"`,
  where 0% collapses the group but the plain relative reading gives the ordinary fill-the-parent
  idiom, and on `relatw="5"`, which is not a percentage at all. Enumerate the whole corpus before
  believing a mechanism derived from two skins.
- **A non-numeric value stays absolute** (`atoi`'s answer) — **except a literal `"%"`, which is
  percent mode** like `2` (`WasabiGeometry.percentFlag`). corneramp_redux and Shield_Amp's theme
  buttons are `w="50"`/`"25"` with `relatw="%"`: read as absolute, "Previous" drew as "Pr…" in a 50px
  box. 1010 Fullscreen's ten EQ bands are laid out the same way.

Use `atoi` semantics (leading integer), not `Int(_:)`, which refuses a trailing character and would
send `"1px"` down the opposite branch from the one Winamp takes.

`x`/`y`/`w`/`h` follow the same rule: trailing junk ends the number rather than voiding it.
MoonLight and Pure Inspired write decimal commas (`w="29,5"`, `h="2,2"`), which Winamp reads as 29
and 2; read as `Double(_:)` they were absent, so MoonLight's title and clock had 0-wide boxes and
Pure Inspired's seek line never drew. A value with no leading number (`w="auto"`) is still absent.

> **Gotcha:** the Y flip to AppKit's bottom-left happens exactly **once**, at the Core Graphics
> drawing boundary in `WasabiSceneRenderer` (and once at the event boundary in `WinampModernMainView`).
> Never store flipped coordinates back into the graph, and never insert AppKit types into graph objects.

A `<layout>`'s `w`/`h` are **optional**, exactly like any other object's: one that declares neither
is sized by its `background` bitmap (`WasabiSceneRenderer.defaultSize(for:resources:)`), and only a
layout with no background at all falls through to the classic 275×116. ZDL's Reel-To-Reel writes
every one of its layouts that way — with the old unconditional fallback its 275×348 player got a
275×116 canvas, everything below the reels landed outside it where `append` culls it, and what was
left stacked on top of the reels. Same rule in the two collapsed-window checks
(`WinampModernContainerTopology`, `WasabiSurfaceInventory.isWindow`): a window is collapsed
only when it *declares* a ≤2px box, or a skin that sizes its equalizer from art looks like it has
none and gets a synthesized one built over the top of it.

#### `fitparent="1"` is a size, not a box

`fitparent="1"` makes an object **the size of its parent** — it writes `w="0" h="0" relatw="1"
relath="1"`. Winamp Modern and ClassicPro use it constantly for their SUI/content groups; without it
those groups resolve to a 0×0 rect at the origin and every descendant collapses into the top-left
corner. Three rules around it, each paid for (B142, 2026-09-06):

- **A stated `w`/`h` loses to it.** ClassicPro's whole SUI is `<Centro:SUI fitparent="1" h="100"/>`,
  and reading that `h` as an addition to the parent's height (which `fitparent`'s implied `relath="1"`
  makes it) grew the component pane 100px past its frame and pushed the playlist's ADD/REM/SEL bar
  clean out of the window. The margin form is the same attribute — ClassicPro's drawer pages are
  `<group id="drawer.video" fitparent="1" y="1" h="-1"/>` — and read as an *absolute* `-1` that is a
  negative box, which the negative-box rule drops along with every child under it. Either way the
  answer is the parent's size.
- **It says nothing about `x`/`y`.** The object sits where its offset puts it, and a script may write
  that offset later: cPro Venus's playback buttons are one `<group id="c.buttons.centered" x="20"
  y="-20" fitparent="1"/>` that `cbuttonsc.maki` centres from the layout's own resize with
  `setXmlParam("x", integerToString(w/2-112))`. Answering `fitparent` with the parent's box *origin
  included* pinned that to zero and left the whole cluster jammed against the left edge at every
  window width — the reported defect.
- **An axis whose `relat*` the same tag writes after it keeps its own size** (B295, 2026-10-27):
  krazyPlayer's holders are `<component fitparent="1" h="-20" relath="1">`, sized to end at the
  button bar, and answered with the parent's height its playlist ran 20 px over ADD/REM. A bare
  `w`/`h` still loses (cPro's SUI above). Gold+silver: krazyPlayer's three holders, Shield_Amp's stick
  LCD (`w="-396" relatw="1"`, now ending at its rounded cap), CPro_Winamp_for_Mac_Sync's `h="75"
  relath="0"` meta grid, Big Bento's `y="1" h="-1" relath="1"` tab mousetrap, Defix's SUI tab strip.
- **It is applied where the tag writes it**, so geometry earlier in the same tag is geometry Winamp
  threw away (`WasabiGeometrySpec.discardingGeometryOverwrittenByFitParent`, applied at object
  creation so a script's later write still wins). Two tags in the 79-skin corpus state geometry before
  `fitparent`: Venus's group above, whose `y="-20"` kept would clip 10px off the venus wordmark in the
  titlebar, and Ebonite's `x="0" y="0" … fitparent="1"`, which writes what it would be given.

Attributes an object inherits from a groupdef default or a XUI instance are *not* judged by that
order — only names the same tag wrote are, because guessing at a position for the others would resize
objects whose markup nobody has read.

#### The protective window minimum

A `<group>` whose box the skin **declared** (its own `w`/`h`, or `fitparent`) clips its children,
because a group is a window in Wasabi — Defix's cassette display is a 263×79 group holding a 117×117
reel bitmap, and unclipped both reels spilled 53px below the cassette and painted over the song
ticker beneath it. A group with **no** declared box does *not* clip: its rect is one the renderer
inferred, and clipping children to a guess erases content that is really there. Across the 15
measured skins the rule changes four rendered images and leaves 13 skins byte-identical.

**An `xuitag` instance is a group** (B149, 2026-09-28): `<OneDirectionText w="293" …>` is its
`groupdef` instantiated under the tag's name, so it clips on the same declared-box terms. Before
this, Shield_Amp's songticker drew its ~900px moving title across the whole player body. Measured
across the 79-archive corpus sweep, it changed Shield_Amp and Ebonite_2_1's four tickers (the fix)
and a 2px glyph fringe at the left edge of Big Bento's info lines (≤6/255). It also lowered the
protective `MLibrary` minimum from 414 or 452 to the declared 354 in S7Reflex,
nullsoft_media_player_10_forked and winampmodern566. Their library title widgets had been
overflowing at narrow widths. Now they clip, as they would in Winamp, where 354 is the floor. The
only visible change at 354 is the caption cut to its bar ("Med…").

`layoutMinimumSize` is **not** just the layout's `minimum_w`/`minimum_h`. Those numbers are written
for Winamp, where every group clips its children; we clip a declared group and inherit otherwise, so
past a certain size a child that no longer fits can still paint over its siblings. The
renderer therefore probes for the smallest size at which the scene still lays out the way its author
drew it, and raises the declared floor to it (`computeProtectiveMinimumSize`). Every window's
`contentMinSize`, `resize()`, and `clampRestoredFrame` go through the same number.

**A script that writes its own floor stands the probe down, on the axis it wrote** (B127). The probe
resolves a *hypothetical* canvas without telling the scripts about it, so it measures a scene the
skin would never draw — and a skin that computes `minimum_w`/`minimum_h` at runtime has stated
precisely what the probe can only infer. cPro2 Dark Aluminum is the case: `two/scripts/layout.m`
writes `minimum_h` = `i_titlebar + i_info + i_playback + 8` = **106** from `fullScreen(false)`, while
the probe answered **352** because ClassicPro's playlist search bar (19px, `visible="0"` in the XML
and shown by its own script) overhung its pane by one pixel as the canvas shrank. It would never
have been standing there in the app: `xui/PlaylistPro/_v2/PlaylistPro.m` opens its `onResize` with
`if (h < 102 …) topbar.hide()`. The user-visible symptom was that the small player could not be
dragged down past its SUI tabs, three times taller than Winamp's. Recorded on the object itself
(`WasabiObject.scriptAuthoredMinimumAxes`, written from `setXmlParam`) rather than derived from the
attribute, because the XML value and the script's are the same key — and the XML value alone is *not*
a statement, since it is exactly the number written for Winamp that the probe exists to correct.
Across the installed corpus (69 skins, 2026-09-05) two layouts write one at all: this player, and
Ebonite's `sc.alphaframe/scdef`, whose 250x250 already equals its protective floor.

A layout that declares **no** range at all (none of `minimum_w`/`minimum_h`/`maximum_w`/`maximum_h`)
is a different case: it is fixed at its own size, and `userResizeLimits` reports that size as both
limits so the window cannot be dragged or restored to anything else. Only the user-facing range is
pinned — a script's `resize()` still goes through `resize(to:)`'s own clamp.

The reference is the layout's own **default size** — at the size a skin ships at, its scene is
correct by definition, so overhang present there is deliberate and only failures introduced by
shrinking count. There are two failure kinds and they are tracked **separately**: an object escaping
the box it resolved against, and an object vanishing from the scene (`append` culls a node that
lands wholly outside its parent). Counting only the first loses the search's monotonicity — a wildly
overflowing object stops being counted once it leaves its parent completely — and merging them lets
an object that is allowed to overhang also silently disappear. The result is capped at the default
size, so this can never make a window bigger than the skin describes. It costs ~20 scene builds per
layout, cached per layout id.

#### The two y-origin conventions (source of a whole class of bugs)

Three different APIs are involved and only one of them is bottom-left:

| Operation | Origin | Rule |
|---|---|---|
| Wasabi `y=` in XML, graph frames | top-left | native, never converted |
| `CGImage.cropping(to:)` | **top-left** | indexes raw pixel rows — pass the Wasabi `y` **unchanged** |
| `CGContext.draw(image:in:)` | bottom-left | places the image's *bottom* row at `rect.minY` |

Because `draw(in:)` runs under the renderer's flipped CTM, `rect.minY` is the visual *top*, so every
bitmap must be re-flipped about its own rect or it renders vertically mirrored in place. That is what
`drawImage(_:in:context:)` exists for — **use it for every image draw**, never `context.draw` directly.
`drawFlippedText` does the same job for text.

Converting a Wasabi `y` to a bottom-left origin before `cropping(to:)` mirrors the source rect about
the sheet's centreline, so every sprite is cut from the wrong row of the atlas. Sprite-sheet crops in
`drawBitmapText` and `drawAnimated` index rows directly for the same reason.

A **clip mask** goes through the same rule as a drawn image, and cannot be re-flipped afterwards the
way `drawImage` re-flips its rect — restoring the graphics state would discard the clip. So the mask
is built pre-flipped instead (`WasabiResourceCache.regionMask`, which reads its source buffer bottom
row first). A mask built the wrong way up looks plausible on a symmetric control and is wrong on
every other one.

### A custom XUI with no width spans its parent (2026-10-25)

An `embed_xui` instance that states no `w`, around a child sized from it (`relatw="1"`), takes its
parent's width from its own `x` (`WasabiRenderer`, beside the other unstated-size rules). Nebular's and
BLAKK's `<Nebular:Checkbox x="0" y="0" usetext="…"/>` carry the label as `w="-10" relatw="1"`; at 0 wide
the label resolved to -10 and every Configure checkbox drew bare, while the same author sized the
dropdown beside them. Corpus sweep: those two windows moved and nothing else.

### A layout with no size of its own is sized by its content

`w`/`h` are optional on a `<layout>`, and the fallback chain runs:

1. `default_w`/`default_h`, then `w`/`h` — what the author declared;
2. the `background` bitmap's size (ZDL's Reel-To-Reel declares every layout that way);
3. **the laid-out content's extent** — this rule;
4. the 275×116 classic default.

Every number in that chain is read trimmed, as an object's geometry is (`WasabiGeometrySpec`).
wTunes' player is `<layout id="normal" w=" 300" h="100">`; untrimmed, `" 300"` did not parse and
the width fell through to the classic 275, cutting the right 25px off a 300×100 background.

Before this, a layout with neither a box nor a background fell through to its **`minimum_w`** — the
floor it is *allowed to shrink to*, which is not a size anybody drew. ClassicPro's Widgets Manager is
the case: `<layout id="normal" minimum_h="400" minimum_w="100" noparent="1" ontop="1" nodock="1">`
and nothing else, so it opened **100×400** — a tall empty sliver — on all five cPro skins, including
cPro-Bento. Its content group opens with a 305×57 header bitmap, clipped to 92 wide.

Measured, never inferred: the layout is resolved at a candidate size, and any node escaping **its own
parent's box** is content the canvas is too small to hold, so the canvas grows by the largest escape
and the layout is resolved again. Relative children track the canvas and never overflow, so only
intrinsic artwork moves the number and the loop reaches its fixed point in one or two passes. It is
bounded to four regardless, and clamped by any `maximum_w`/`maximum_h`.

**Overflow that does not shrink when the canvas grows is not content the window is too small for** —
it is artwork drawn deliberately past its box, and no size will ever satisfy it. A stalled axis stops
and steps **back one**, to the last size not chosen to chase the residual. Two measured cases, and
the step-back serves both:

- BLAKK's video window stretches `component.bottom.middle-video`, a 407px sheet, across a 204px frame
  and reports the same 51px overhang at *every* canvas. It stalls on the first comparison, so the
  step back is to its declared 204 — which is right, and is the window its author drew.
- The Widgets Manager overflows by 213 (the header), then by a standing 3 from a list item's
  artwork. It stalls on the second comparison, so the step back is to the 313 the header asked for
  rather than all the way to the useless 100.

**A background the archive does not ship leaves an axis at the classic 275×116, and the fit takes it
down to the content (B362).** Growing alone could not: Psonidelic's EQ shade is
`<layout id="shade" background="player.eq.winshade.bg">` with no box, its bitmap is missing, and
its `relatw`/`relath` content group holds a 275×15 strip, so it opened 275×116 with black under the
strip. An axis with no box, no container default, no floor and a named-but-missing `background` is
`AxisFit.seedFromContent` (`WasabiRendererLayoutSizing.swift`, which decides every axis once:
`authored`, `growFromDeclared` or that): it starts from `intrinsicContentExtent`, the far edge of every
node that stays put when the canvas grows (`canvasProbe`; artwork and absolute boxes, while stretched and
anchored children end wherever the canvas does), clamped by `maximum_*`, and then grows as above. Only a *named* background: a layout naming none is often sized
by its script at show time, and Minus' and MIPOD's notifiers measured 95x90 at rest and lost their
title. Gold+silver, 2026-11-05: Psonidelic's shade 275x15, EPS_High-End's `shade_metallic` 275x116 →
400x100 (all five buttons, two had been cut off) and its speakers 86x193 (no art either way).

**The fit runs once, on the first scene resolved after `runtime.start()`** — that is when the content
exists, because a `Wasabi:StandardFrame`'s client group is instantiated by the skin's own
`standardframe.maki`, not by the markup. Measured: the Widgets Manager is 19 nodes at `init` and 30
after. A first attempt that fitted in `init` read an empty frame, left the window at 100×400 — its
whole defect — and grew four *other* skins that happened to be complete by then. Reading `canvasSize`
settles the fit, because the first thing anybody does with a renderer is ask how big its window
should be, and that read comes before the first scene is resolved.

**The result is a minimum as well as a default.** The fit only acts while the canvas is still the one
it chose, so it cannot help a window whose size arrives from somewhere else first — restored state
above all, which is how the Widgets Manager kept coming back at 100×400 every launch. Below 313 the
header is genuinely clipped, so it is not a size anyone can have meant, and the existing
`contentMinSize` plumbing carries it to the window. AppKit applies `contentMinSize` to the *next*
resize and never retroactively, so `applyLayoutConstraints` also grows an already-too-small window —
upward only, bounded by the same limits a drag obeys — and is called a second time after
`scriptsDidStart()`, because the first call runs before any content exists.

#### A standard frame's content states its own minimum, and the window grows to it (B261)

A frame's content groupdef can declare `minimum_w`/`minimum_h` (H2O Liquid's `cfg.content.group`
fixes itself at 350x235). The frame's script places the content at its margins, so the window that
honours it is the content's minimum plus those margins: H2O's `Cfg` grows from its declared 400x300
to 405x335. `WasabiSceneRenderer.frameContentFittedSize` (`WasabiRendererFrameContent.swift`)
measures each content group a frame names (`content=` or `notify="content,…"`) on the resolved
scene and is folded into the same two places as the content fit above: the auto-fitted canvas and
`contentFittedFloor`. Clamping the *group* to its range instead was tried first and pushed content
past the frame in Lobe, Hal's Eye, PaddPreview, motorhead and H2O's Color Controls. Gold+silver:
eight windows grew, all with their content inside the frame. Rika's Color Themes is the borderline
one: its content group is empty with a 350x200 minimum and its picker sits on the layout at a fixed
313, so the window widened 38px and the picker no longer spans it.

#### A window is wide enough to show its own title (B282)

The window's title — a `<text>` whose content is its `:componentname` or its container's name
(`WasabiTextMetrics.showsWindowTitle`) — widens the window until it draws whole inside its clip.
Silverskin_3's 20px-advance bitmap titles read `AYLIST EDITO` and `VERSKIN HE` at the skin's own
widths. `WasabiSceneRenderer.titleFittedSize` (`WasabiRendererTitleFit.swift`) measures on the
resolved scene, so a group that clips before the box does (Aria_of_the_Soul) is counted, and fits
only a title whose box stretches with the window: a fixed-width box (JRS) or a script-placed one
(stock Winamp Modern's titlebar) is left alone. It widens only; the height floor stays the content
fit's. It runs after the two fits above, in the same two places, from one `contentFit()` measured
once per layout, and it **outranks `maximum_w`**: it is a floor, and `userResizeLimits` keeps the
maximum at or above every floor. `WINAMP_MODERN_RENDER_TITLES=1` prints what it measures.
Gold+silver: three windows grew (Silverskin_3's playlist and help, Aria_of_the_Soul's playlist).

#### `default_w`/`default_h` are `<container>` attributes too (B136, 2026-09-05)

Step 1 of that chain reads the **layout**. A `<container>` may state the same pair, and the fallback
chain is:

1. the layout's own `default_w`/`default_h`, then `w`/`h`;
2. **the container's `default_w`/`default_h`** — this rule;
3. the layout's `minimum_w`/`minimum_h`;
4. the `background` bitmap, then 275×116.

`default_x`/`default_y` were read off the container all along (`WinampModernContainerTopology`
`defaultOrigin`); the size pair was not, and every window a skin sizes that way opened at its own
floor instead. 29 container declarations across the installed corpus state one, and exactly **four
layout axes on two skins** change with the rule — each toward the number the author wrote:

| Skin | Window | Was | Author's `<container>` |
|---|---|---|---|
| Nullsoft Winamp 2000 SP4 | `PLEdit/normalpl` | 276×242 | `default_w="550"` |
| Nullsoft Winamp 2000 SP4 | `MLibrary/normal` | 275×484 | `default_w="550"` |
| Nullsoft Winamp 2000 SP4 | `AVS/normal` | 96×30 | `default_w="354"` |
| Ujola Cat | `PLEdit/normalpl` | 430×200 | `default_h="242"` |

The floor stays a floor: it clamps whatever the chain produced, exactly as before.

**A layout shaped by its `alphabackground` skips step 2** (B254, 2026-10-23). Its window is cut out of
that bitmap, so it ends where the artwork does and the container's number can only add empty space or
crop the art: MD__Ganbare_Rakkatan_the_Sixth's 408×531 player opened 816 wide under
`default_w="816"`, and M3's 344×222 player was cut off at `default_h="164"`. Moving the background
above the container for *every* layout is wrong — 75 unsized layouts in the corpus sit under a sized
container, and most are AVS, video, playlist or browser frames whose background is a small tile
(Arion's 72×72, SP4's 10×10) that the container's size is meant to stretch. Across the 318 skins that
use `alphabackground` (every tier), the rule moved exactly those two windows.

#### A component window with no stated size, and why its fit cannot wait for `start()`

`minimum_*` standing in as a size is wrong in general and mostly harmless — until a skin states an
axis nowhere at all. Nullsoft Winamp 2000 SP4's `AVS/normal` states no height, only `minimum_h="30"`,
a floor barely taller than the standard frame's own titlebar, so its `<component>` box resolved to
**346×2**: a black sliver the user had to drag open by hand.

Demoting `minimum_*` below the classic default is *not* the fix — measured, it takes micro's
deliberate 150×110 player to 275×116 as collateral. `componentRoomFittedSize` is the narrow rule
instead: an axis is grown only when

- the container declares a `component=` (a window that exists *to* host one — a player parks holders
  it is not showing, and Lobe's `main/normal` and `main/switch` each keep a 25px one), **and**
- the skin states no size for that axis anywhere — neither on the layout nor on its container, **and**
- the holder it feeds resolves under 24px (`degenerateComponentExtent`, two 12px rows). It was 32
  until B325 (2026-10-30): _Mercury's and PAD's `Pledit` state only `minimum_h="116"` and leave a
  31px list, so the canvas grew to 335 under a window that opened at 116, and the user saw the bottom
  of the scene, a black pane and the command bar. AVS's 2px sliver still grows
  (`testAShortButAuthoredComponentBoxIsNotGrown`).

**A holder whose box resolves negative counts as degenerate** (B430, 2026-11-11). A negative box is
dropped from the scene, so the measurement found no holder at all and the axis stayed. mcgen v1.2's
`Pledit` is `h="-120" relath="1"` in a frame whose client is 117 tall at its 200 floor: -3, a white
panel with no list. `negativeHolderExtent` probes the canvas grown by `componentRoomExtent` on each
axis and calls the holder degenerate on the one whose growth brings it back. That holder lives in a
content group the skin's MAKI builds when the layout is first shown, after the window exists, so the
fit that finds it lands on a window that is already 350x200: `WasabiSceneRenderer.autoFitDidChange`
(set for auxiliary windows) carries it to `applyCanvasResize`.

It is then grown to give the component 250px, which reproduces stock Winamp Modern's own 354×280
visualization window rather than inventing a number. Across the corpus as it then stood — 69 skins, 590 rendered
layouts — **exactly one** holder meets all three, and the sweep diff is one PNG.

> **The fit that supplies it runs *before* `runtime.start()`, and that is the whole trap.** The
> content fit above deliberately waits for the scripts; this one must not, because **the window tiler
> asks every container for its size while the skin is still loading**. The first version of this fix
> hung off `fitCanvasToContentIfNeeded` and measured perfect in the render dump — `AVS/normal:
> 354x278` — while the running app showed `[place/tile] AVS {{0, 0}, {354, 30}}` and the user's
> screen was unchanged. **A render dump reads a window's size late and the app reads it early**, so a
> size fix verified only in the harness is not verified. Waiting buys nothing here anyway: the
> `<component>` is plain markup inside the layout, in the graph from the moment it is built, and its
> box is relative to the canvas alone.

#### The library window has a width floor of NullPlayer's, not the skin's

The Media Library holder hosts NullPlayer's own browser (`ClassicLibraryBrowserView`), which is
laid out for its own room, not for the skin's. A component that needs room declares it in
`WinampModernComponentRegistry.minimumHolderWidth(for:)` — only `.library`, at 440 skin px — and
`WasabiSceneRenderer.hostedComponentFloorWidth` turns that into a window width for any container
whose `component=` names it. The floor is applied in two places:

- `layoutMinimumSize`, **after** the declared/protective/script arbitration, so a drag, a restored
  frame and a script's `resize()` are all clamped to it — even when the script wrote its own
  `minimum_w`, because what fills the holder is NullPlayer's.
- `commitAutoFit`, the single tail both canvas fits go through, so the window *opens* at the floor
  before the tiler places it.

- **440 is measured, not derived.** At 344 (the Classic library window's floor) the tab labels
  overlap: the tab row is sized from bitmap glyph widths while the `.wal` style draws a wider font.
  At 440 the full labels fit at the default Text Size; a larger Text Size can still crowd them.
- **Only a holder that stretches gets a floor.** The width is `declared + 440 − holder`, which holds
  only for a `relatw` holder; the renderer re-resolves the holder at a wider canvas and gives a
  fixed-width one no floor, since widening the window around it would only widen the frame.
- **The floor does not depend on when it is first asked.** It counts hidden holders too, and is
  cached only after `runtime.hasStartedScripts`: a `Wasabi:*Frame`'s client group, where the holder
  usually lives, is instantiated by the skin's MAKI, and the component-room fit asks before start.
  Cached from that early answer, or from a moment a skin's own fade chain had the holder hidden, the
  floor was a race — EMP2's flipped 400/450 between runs, and five other libraries had none (B281's
  prerequisite, 2026-10-26).
- **The floor applies even when the declared size clears it.** Itemskin declares `MLibrary` 660×274
  and its own script shrinks it to the 330×137 minimum on open; a floor gated on the declared size
  never fired. Its glued frame window (`cont.clear.ml`) follows the content to the floor (493 wide).
- Anaheim Player 01 declares 260×180 with a 40px frame — the browser opened in a 220px hole; it now
  opens 480 wide.
