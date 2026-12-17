# Slice: AIMP skin loading, containers and format readers

1. HIGH. No load-wide XML node budget. A hostile skin can exhaust memory.
   - AIMPSkinXML.swift:71-81 (NodeBudget), :88, :140, :186: the budget is per document.
   - AIMPSkinDocuments.swift:74-81 charges only declared inflated bytes (2 GiB per load).
   - AIMP skin Schema.xml can list up to 32,768 forms (AIMPSkin.swift:444-447), and each form is parsed. A ~2 MB inflated document can hold 1M nodes, so the load can build about 1e9 nodes.
   - Fix: one node counter shared by the whole load, held by AIMPSkinDocuments and passed into the readers, with a policy constant (e.g. about 4M nodes per load), charged on every parse. Test with a schema listing thousands of large forms.

2. MEDIUM. Dock-site frame chains are not bounded across frames.
   - AIMPSkinAIMP3+Shape.swift:140 (mostFrames 64) and :203-224. Each frame is depth-limited to 256 on its own, so a chain of 64 frames gives about 16K nested item() calls on the 16 MB worker stack (AIMPSkinWorker.swift:9). I did not measure the frame size.
   - Frame node visits are also unbounded across the 64 frames.
   - Fix: count item() visits against the same load-wide budget as finding 1, and cap the dock nesting depth explicitly.

3. MEDIUM. Controls are built from an index snapshot taken before hold() runs.
   - AIMPSkinMarkup+Index.swift:114 (`let tables = self`), :116-121 (compile), :130 (hold).
   - AIMPSkinAIMP3+Build.swift:40 (`Made(index: index)`), :47 (hold after).
   - AIMPSkinControl+Input.swift:254-255 (isDeclared) reads index.byName while building the control. byName is empty at that point, so a control name is never treated as declared at load. restyled() (AIMPSkinIndex.swift:382-385) rebuilds with the full index, so the same control can resolve differently after a script restyle.
   - Fix: have isDeclared use a name set built in the pre-pass (add control names to names), or build controls after hold() and resolve by id.

4. MEDIUM. descendants() is O(N x depth) in time.
   - AIMPSkinXML.swift:50 builds a new array at every level.
   - Called about 6 times per load: AIMPSkinMarkup+Index.swift:19-20, 34, 72, 140; AIMPSkin.swift:495 (role(of:), once per companion).
   - Fix: a single inout-accumulating walk, and compute the node list once and reuse it.

5. MEDIUM, structural. AIMPSkinIndex.init is a 136-line builder.
   - AIMPSkinMarkup+Index.swift:12-148. It runs about 12 separate passes over the node list, most filtering by tag, and fills about 40 tables.
   - Code-judo: one pass that switches on tag, or a separate AIMPSkinIndexBuilder so the index struct is plain data.

6. MEDIUM. The reader is chosen by absence, and the decision is repeated.
   - AIMPSkin.swift:314-319: `archive.format == .acsp ? .aimp2 : .aimp3` whenever main.ini exists and AIMPMainForm.xml does not. An .acs5 or .acs4 with main.ini and no form therefore goes to the AIMP 3 reader.
   - The same decision is repeated at :350, :353 (`!generation.isMarkup || ext != ".bmp"`, a double negative), :369, :391 and :392.
   - Fix: one explicit switch on archive.format that produces a per-generation rule set (image filter, frame check, reader), so the loop does not branch on the generation.

7. MEDIUM, structural. AIMPSkin.swift:276-413, load(data:), is 137 lines covering nine phases (archive, fonts, images, scripts, forms, budget, natural sizes, startStretching). Split into loadFonts, loadImages, readForms and finish. checkFrames is applied at :369 and again at :391.

8. MEDIUM. Inflation outside the load budget, with large transient copies.
   - AIMPSkinArchive.swift:83-93: main.ini and preview.bmp are inflated when the archive opens, not charged.
   - AIMPSkinArchive.swift:218-221: readZlibBody copies the whole body (`subdata`, up to 1 GiB), XORs it, then inflates it to up to 1 GiB. Peak is about 2 GiB before any budget applies.
   - AIMPSkinArchive+ACSP.swift:21: the ACSP body inflates with expected nil (1 GiB cap) and is never charged.
   - Fix: charge these inflations to documents.inflated, or cap the body's declared size by the load budget, and XOR into the inflated output in place rather than copying first.

9. MEDIUM-LOW. File names do not match their contents.
   - AIMPSkinAIMP3+Objects.swift holds the Shape spec builder (controls(in:), control(_:), aimpObject, playlistControls, automaticColour) and no object types.
   - AIMPSkinAIMP3+Shape.swift:4-108 holds the Layout, Shaped, Spec and Shape types.
   - Fix: rename or swap so each file's name says what it holds (types in +Shape, spec builder in +Controls).

10. LOW. Double optional storage. AIMPSkinDocuments.swift:21 (`parsed: [String: AIMPNode?]`) and :36-38 duplicate what `failures` already records. Store only successful parses, and let `failures` answer for the failed ones.

11. LOW. AIMPSkinDocuments.swift:57-63, throwing(), pops the last warning by diffing findings.count. Read the failure from `failures[entry.name]` directly. The load fails anyway, so the warning list does not need the pop.

12. LOW. Duplicated logic.
   - The `bind` helper is defined twice in AIMPSkinAIMP3+Objects.swift (:24 and :132).
   - listIsDark (:304) repeats the luminance formula that exists as luminance(red:green:blue:) (:318).
   - Companion name and hidden insertion is in AIMPSkinIndex.swift:243-247 and again in AIMPSkinAIMP3+Build.swift:19-23.
   - The "skin's own, else its resource's" lookup is repeated for maskFrame (AIMPSkinMarkup+Controls.swift:26-28), coverFrame (:198) and maskMode (:234). Make one helper.
   - naturalSizes and startStretching (AIMPSkin.swift:404-411) build the same key list twice.
   - AIMPSkinLanguage.swift:28-29 recomputes `first ?? "espanol-es"` three times.

13. LOW. AIMPFormRole.swift:57-65 (windowStand), :70-77 (opens) and :118-123 (isNullPlayers) are three exhaustive switches over the same 12 cases. A new role has to be added in three places.

14. LOW. AIMPSkinDialect.swift:51-56 derives booleans from proxies: sizesBySkinState and controlsOutliveItems use `mainINI != nil`, and listKeepsRoom and placedFormsTakeDeckHeight use isAIMP3. The true key is the format, so one switch on archive.format would own all eight flags.

15. LOW. Importer.
   - AIMPSkinImporter.swift:54-61: the non-zip path does not check the extension before commit. It relies on validation, so a file with a skin magic under another name would be installed.
   - AIMPSkinImporter.swift:128-129: `.inflatesPastDeclaredSize` maps to AM0002 (fileTooLarge), which is the wrong code.
   - AIMPSkinImporter.swift:62-68: the zip is staged (up to 4 GiB) and then installed (another copy). Check whether commitAll copies or moves; if it copies, peak disk use can reach about 8 GiB. Move from staging where possible.

16. LOW. AIMPSkinBytes.swift:106-164 holds AIMPSkinZlib, an unrelated inflater, under a header that says the file is the one reader. Move it to its own file. AIMPSkinArchive.swift:224-246 (xor) belongs with the bytes reader.

17. LOW. AIMPSkin.swift:287 maps the file with .alwaysMapped after a size check (TOCTOU). If the file is truncated while mapped, the load crashes with SIGBUS. Low, since the file is the user's own.

18. NIT. AIMPSkinMarkup+Index.swift:227 has an `init` that is not indented under its extension.

Not verified: text XML goes to Foundation's XMLParser (AIMPSkinXML.swift:171-231) for any document that is neither SXML nor BXML. Entity-expansion limits are assumed from libxml2 and were not tested.
