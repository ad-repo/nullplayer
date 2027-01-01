#!/usr/bin/env python3
"""Where NullPlayer stands against the published Plexamp skin spec (skills/plexamp-compatibility/SKILL.md).

    compat.py drift               what the spec changed since the last review; exit 0 current, 1 drift
    compat.py gaps [--status S]   the names found in the spec: missing, unproven, covered or declined
    compat.py accept <version>    moves the reviewed version, once every newer entry has a decision
    compat.py qualify [level]     the verdict on an engine level, from --evidence; exit 0 qualified, 1 not
    compat.py selftest            the parsing, offline, on a made-up spec

--docs <folder> reads the spec from a folder instead of the site. Exit 2: the check could not be made
(no network, a table or section that is gone), which is never "no drift" or "no gaps". It finds names,
not meaning: a name in the engine's source may still do nothing. A node's own keys are read from prose, in code there only, so
some can be missed: read the node's row in skins.md as well.
"""
import argparse, datetime, hashlib, json, os, pathlib, re, subprocess, sys, tempfile, urllib.request

REPO = pathlib.Path(__file__).resolve().parents[3]
STATE = REPO / "skills/plexamp-compatibility/state.json"
GUIDE = REPO / "skills/plexamp-skin-guide/scripts"
ENGINE = [REPO / "Sources/NullPlayer/PlexampSkin", REPO / "Sources/NullPlayer/Windows/PlexampSkin"]
TASKS = [REPO / "tasks/PLEXAMP_TASKS.md", REPO / "docs/plexamp/backlog-archive.md"]
PROBES = GUIDE / "probes"
REFERENCE_TEST = REPO / "Tests/NullPlayerAppTests/PlexampReferenceSkinTests.swift"
FIXTURE = REPO / "Tests/NullPlayerAppTests/PlexampFixture.swift"
COPIES = pathlib.Path.home() / "Library/Application Support/NullPlayer/PlexampSkinGallery/docs"
SITE = "https://caldera.homes/music/skins/docs/"
DOCS = ("changes.md", "skins.md", "language.md")


class Unusable(Exception):
    """The check could not be made."""


# MARK: the spec

def read_docs(folder):
    docs = {}
    for name in DOCS:
        try:
            if folder:
                docs[name] = (pathlib.Path(folder) / name).read_bytes()
            else:
                request = urllib.request.Request(SITE + name, headers={"User-Agent": "curl/8"})
                docs[name] = urllib.request.urlopen(request, timeout=20).read()
        except OSError as error:
            raise Unusable(f"{name}: {error}")
    return docs


def number(version):
    return tuple(int(n) for n in version.split("."))


def entries(changes):
    """[(version, text)], newest first."""
    parts = re.split(r"^## (\d+\.\d+\.\d+)\b", changes, flags=re.M)
    found = list(zip(parts[1::2], (t.strip() for t in parts[2::2])))
    if not found:
        raise Unusable("changes.md has no `## <version>` entries")
    return found


def tables(text):
    """(section, header cells, row cells) of every table row."""
    section, header, previous = "", None, None
    for line in text.splitlines():
        if line.startswith("#"):
            section = line.strip("# ")
        if not line.startswith("|"):
            header = previous = None
            continue
        # A bar inside backticks (`cover | artist`) is no column.
        cells = [c.strip() for c in re.split(r"\|(?=(?:[^`]*`[^`]*`)*[^`]*$)", line)[1:-1]]
        if re.fullmatch(r"[|\s:-]+", line):
            header = previous
        elif header is not None:
            yield section, header, cells
        previous = cells


def ticked(cell):
    return [n for span in re.findall(r"`([^`]+)`", cell) for n in re.findall(r"^[A-Za-z_][\w.]*(?=$|\(|\[|:)", span)]


# Shader code, JS words and the values a property lists (`widget: poster seekbar`, `motion: horizontal`), not names.
SPEC_WORDS = {"let", "for", "in", "of", "uniform", "void", "out", "true", "false", "none", "sans", "serif", "mono", "system",
              "even", "poster", "seekbar", "titles", "titlesCentered", "buttons", "buttonsCompact", "controls", "controlsExtra",
              "grabber", "horizontal", "move", "swiped", "roomListener1", "roomListener4"}


# Keys of the prose's examples that are a package's, a `with`'s or a skin's own, and what only a phone, a TV or a party has.
PROSE_WORDS = {"already", "atlas", "board", "cells", "down", "error", "glyph", "key", "op", "options", "skin", "thud", "vals", "value", "marginTop",
               "focusRing", "grabber", "pool", "styleTv"}


def prose_keys(text):
    """Property names the prose gives in code: `"links": true`, `cursor: pointer | grab`. The tables name no more than some."""
    spans = re.findall(r"`([^`\n]+)`", re.sub(r"^```.*?^```", "", text, flags=re.S | re.M))
    found = {n for s in spans for n in re.findall(r'"([A-Za-z]\w*)"\s*:', s) + re.findall(r"^([a-z]\w*): [^ /]", s)}
    return sorted(found - PROSE_WORDS - (SPEC_WORDS - {"swiped"}))   # a repeat's own key too, not just a value


def properties(cell):
    """[(name, level text)]: the property names a node's own-properties cell lists, as backticked runs of plain words
    (`bars gap color`, `trimStart..trimEnd`) or with a value (`settle: 3`). The level is one given in the same clause: the
    cell's others belong to other properties. It is prose, so a name can be missed; shader code and values are left out."""
    found = []
    for span in re.finditer(r"`([^`]+)`", cell):
        run = re.sub(r"^(\w+): .*", r"\1", span[1])
        if re.fullmatch(r"[A-Za-z_]\w*(?:(?:\s+|\.\.)[A-Za-z_]\w*)*", run):
            after = re.match(r"(?:(?!\. |; (?!engine)).)*?(engine\s+level\s+\d+)", cell[span.end():])
            found += [(n, after[1] if after else "") for n in re.split(r"\.\.|\s+", run) if len(n) > 1 and n not in SPEC_WORDS]
    return found


def spec_names(docs):
    """{(kind, name): level or None}, by where the spec lists each."""
    skins, language = docs["skins.md"].decode(), docs["language.md"].decode()
    found = {}

    def add(kind, name, text):
        level = re.search(r"engine\s+level\s+(\d+)", text)
        found.setdefault((kind, name), int(level[1]) if level else None)

    for section, header, cells in tables(language):
        row = " ".join(cells)
        if section == "Inputs" and header[0] == "Input":
            for n in ticked(cells[0]): add("input", n, row)
        elif section == "The queue's entries" and header[0] == "Field":
            for n in ticked(cells[0]): add("input", "queue." + n, row)
        elif section == "Strings" and header[0] == "Member":
            for n in ticked(cells[0]): add("string", n, row)
    def under(at):
        """The level a bold heading gives what follows it: `**The library** (engine level 38)`."""
        heads = re.findall(r"^\*\*[^*\n]+\*\* (\(engine level \d+\))", skins[:at], re.M)
        return heads[-1] if heads else ""

    for n in re.findall(r"\bskin\.(?!json\b)([a-zA-Z]\w*)", language): add("function", n, "")
    keys = []
    for section, header, cells in tables(skins):
        if header[0] == "type":
            for n in ticked(cells[0]): add("node", n, " ".join(cells[:2]))
            for n, level in properties(cells[2] if len(cells) > 2 else ""):
                if ("input", n) not in found: add("prop", n, level)   # `volume`: a value the cell names, and already listed
        elif header[:2] == ["On", "Key"]:
            keys += ticked(cells[1])
            for n in ticked(cells[1]): add("key", n, cells[1] + under(skins.index("| On | Key |")))
    known = {n for _, n in found}
    for n in prose_keys(skins):
        if n not in known: add("prop", n, "")
    # The table itself, not the key kind: node properties would keep a kind-level check passing with it gone.
    if not keys: raise Unusable("the spec's On | Key table is gone or has changed shape")
    for paragraph in re.finditer(r"^Actions: .*(?:\n(?![\n|#]).*)*", skins, re.M):
        # The names stand in the first sentence, outside the brackets that explain them. Only the later lists
        # stand under a heading of their own level.
        level, plain = under(paragraph.start()) if any(k == "action" for k, _ in found) else "", paragraph[0]
        while (shorter := re.sub(r"\([^()]*\)", "", plain)) != plain: plain = shorter
        for span in re.findall(r"`([a-zA-Z][\w ]*)(?::[^`]*)?`", re.split(r"\.\s", plain)[0]):
            for n in span.split(): add("action", n, level)
    for kind in ("input", "string", "function", "node", "action"):
        if not any(k == kind for k, _ in found):
            raise Unusable(f"the spec's list of {kind} names is gone or has changed shape")
    # A name's level where its row gives none: the oldest entry with the name itself in backticks.
    history = entries(docs["changes.md"].decode())
    for (kind, name), level in found.items():
        if level is None:
            said = [v for v, text in history if re.search(rf"`(?:skin\.)?{re.escape(name)}(?:\([^`]*)?`", text)]
            found[kind, name] = number(said[-1])[1] if said else None
        if found[kind, name] is None and f"skin.{name}" in skins and kind == "function":
            at = re.search(r"\d+", under(skins.index(f"skin.{name}")))
            found[kind, name] = int(at[0]) if at else None
    return found


# MARK: the engine and the reference skins

def engine_names(folders=ENGINE):
    """{kind: names} as the engine's source spells them out: a node or an action where it is dispatched on
    (`lyrics` is an input as well), the rest anywhere, a record's members as `head.member`."""
    names, nodes, actions = set(), set(), set()
    records = {"PlexampSkinContent.swift": ("item", "queue"), "PlexampSkinStage.swift": ("nodes", "self"), "PlexampLyrics.swift": ("item",),
               "PlexampLibraryList.swift": ("item",), "PlexampPlays.swift": ("item", "queue"), "PlexampSkinInputs.swift": ("player",)}
    files = [p for folder in folders for p in sorted(folder.rglob("*.swift"))]
    if not files:
        raise Unusable(f"no engine source in {folders[0]}")
    for path in files:
        source = re.sub(r"^\s*//.*$", "", path.read_text(), flags=re.M)
        names.update(re.findall(r'"([A-Za-z_][\w.]*)"', source))
        cases = {n for line in re.findall(r"\bcase [^:\n]*", source) for n in re.findall(r'"(\w+)"', line)}
        if path.name == "PlexampRenderer.swift": nodes |= cases
        if path.name in ("PlexampAction.swift", "PlexampSkinLibrary+Places.swift"): actions |= cases
        nodes.update(re.findall(r'(?:\btype|"type"\] as\? String) == "(\w+)"', source))
        blocks = [((head,), body) for head, body in re.findall(r'\("(\w+)", \.record\(\[(.*?)\]\)', source, re.S)]
        if path.name in records:
            blocks += [(records[path.name], body) for body in re.findall(r"(?:\.record\(|\breturn )\[(.*?)\](?:\)|\.merging|\n)", source, re.S)]
        for heads, body in blocks:
            names.update(f"{h}.{m}" for h in heads for m in re.findall(r'"(\w+)":', body))
    return {"node": nodes, "action": actions, "": names}


def in_engine(kind, name, names):
    # `s.lower`: the s is any string.
    return (name.split(".")[-1] if kind == "string" else name) in names.get(kind, names[""])


def in_skins(kind, name, text):
    if kind == "node": return re.search(rf'"type":\s*"{name}"', text) is not None
    if kind == "action": return re.search(rf'"action":\s*"{name}[":]', text) is not None
    if kind == "function": return re.search(rf"\bskin\.{name}\b", text) is not None
    if kind == "key": return re.search(rf'"{re.escape(name)}":', text) is not None
    if kind == "string": return re.search(rf"\.{name.split('.')[-1]}\b", text) is not None
    if name.startswith("queue."): return re.search(rf"\bqueue\[[^\]]*\]\.{name[6:]}\b", text) is not None
    return re.search(rf"(?<![\w.]){re.escape(name)}(?![\w.])", text) is not None


def reference_text(folder=PROBES):
    """What the reference skins (l<level>-<area>.json) say; the older probes only measured layout."""
    return "\n".join(p.read_text() for p in sorted(folder.glob("l[0-9]*-*.json")))


def corpus_use():
    """{(kind, name): skins}, from census.py; empty, and said so, without a corpus. It only ranks the gaps."""
    run = subprocess.run([sys.executable, "-I", GUIDE / "census.py"], capture_output=True, text=True)
    if run.returncode:
        print("COMPAT no corpus counts:", (run.stderr.strip().splitlines() or ["census.py failed"])[-1], file=sys.stderr)
        return {}
    use = {}
    for line in run.stdout.splitlines():
        label, _, rest = line.partition(": ")
        kind = {"nodes": "node", "actions": "action"}.get(label)
        for name, n in re.findall(r"(\S+?):? (\d+)(?:, |$)", rest) if kind else []:
            use[kind, name] = max(use.get((kind, name), 0), int(n))
    return use


# MARK: the commands

def load_state():
    return json.loads(STATE.read_text())


def save_state(state):
    """Written through a temp file, so a write that stops part way leaves the old file."""
    temp = STATE.with_name(STATE.name + ".tmp")
    temp.write_text(json.dumps(state, indent=2, ensure_ascii=False) + "\n")
    os.replace(temp, STATE)


def digests(docs):
    return {name: hashlib.sha256(data).hexdigest() for name, data in docs.items()}


def newer(docs, state):
    return [e for e in entries(docs["changes.md"].decode()) if number(e[0]) > number(state["reviewed"])]


def drift(docs, state):
    new = newer(docs, state)
    changed = [n for n, d in digests(docs).items() if d != state["docs"].get(n)]
    for version, text in reversed(new):
        print(f"## {version}\n\n{text}\n")
    print(f"{'DRIFT' if new or changed else 'CURRENT'} target={state['target']} reviewed={state['reviewed']} "
          f"live={entries(docs['changes.md'].decode())[0][0]} "
          f"entries={len(new)} changed={','.join(changed) or 'none'}")
    return 1 if new or changed else 0


def gap_rows(found, names, text, declined, use):
    for (kind, name), level in found.items():
        if f"{kind} {name}" in declined: status = "declined"
        elif not in_engine(kind, name, names): status = "missing"
        elif not in_skins(kind, name, text): status = "unproven"
        else: status = "covered"
        yield status, kind, level, use.get((kind, name)), name


def gaps(docs, state, only):
    rows = list(gap_rows(spec_names(docs), engine_names(), reference_text(), state["declined"], corpus_use()))
    order = ("missing", "unproven", "declined", "covered")
    rows.sort(key=lambda r: (order.index(r[0]), -(r[3] or 0), r[2] or 0, r[1], r[4]))
    print("status\tkind\tlevel\tcorpus skins\tname")
    for status, kind, level, skins, name in rows:
        if only in (None, status):
            print(f"{status}\t{kind}\t{level or '-'}\t{'-' if skins is None else skins}\t{name}")
    print("GAPS " + " ".join(f"{s}={sum(r[0] == s for r in rows)}" for s in order))
    return 0


def undecided(versions, decisions, tasks):
    """Why each version can't be accepted: a decision is a list of `P<n>` rows and `no effect: <reason>`."""
    problems = []
    for version in versions:
        said = decisions.get(version) or []
        if not said: problems.append(f"{version}: no decision")
        for d in said:
            if re.fullmatch(r"P\d+", d):
                if not re.search(rf"^\| {d} \|", tasks, re.M): problems.append(f"{version}: no row {d}")
            elif not re.fullmatch(r"no effect: \S.*", d): problems.append(f"{version}: `{d}` is neither a row nor `no effect: <reason>`")
    return problems


def accept(docs, state, version):
    live = entries(docs["changes.md"].decode())
    if version not in [v for v, _ in live]:
        raise Unusable(f"the changelog has no {version}")
    if number(version) < number(state["reviewed"]):
        raise Unusable(f"{version} is older than the reviewed {state['reviewed']}")
    due = [v for v, _ in newer(docs, state) if number(v) <= number(version)]
    changed = digests(docs) != state["docs"]
    if not due and changed: due = [version + " docs"]   # edited with no changelog entry
    problems = undecided(due, state["decisions"], "\n".join(p.read_text() for p in TASKS))
    if problems:
        print("\n".join(problems) + f"\nACCEPT refused={len(problems)}")
        return 1
    state["reviewed"] = version
    if version == live[0][0]:
        state["docs"] = digests(docs)
        if COPIES.is_dir():
            for name, data in docs.items(): (COPIES / name).write_bytes(data)
    save_state(state)
    print(f"ACCEPT reviewed={version}")
    return 0


def evidence_problems(capture, test, skins, tests):
    """(Plexamp's version, what is wrong) in the output of oracle_capture.sh and of the reference tests. Each of `tests`
    must have passed in test.log: a skipped, failed or filtered-out one leaves its cells unchecked."""
    total = re.search(r"^ORACLE skins=\d+ .*\bplexamp=(\S+)", capture, re.M)
    problems = [] if total else ["capture.log has no `ORACLE skins=` line"]
    for skin in skins:
        bad = re.search(rf"^ORACLE (BLANK|REFUSED|RED|AWAY) {re.escape(skin)}@", capture, re.M)
        if bad: problems.append(f"{skin}: {bad[1]} in Plexamp")
        elif f"ORACLE {skin} captured" not in capture: problems.append(f"{skin}: not captured in Plexamp")
    results = {}
    for name, outcome in re.findall(r"^Test Case '(.*)' (passed|failed|skipped)", test, re.M):
        if "PlexampReferenceSkinTests" in name and (found := re.search(r"\b(test\w+)", name)): results[found[1]] = outcome
    missing = [t for t in tests if results.get(t) != "passed"]
    if not tests or missing: problems.append("test.log has no passed run of " + (", ".join(missing) or "any test"))
    return total[1] if total else None, problems


def open_bugs(ids, tasks, level):
    """(open bugs, those that say they block qualification, ids with no row): the backlog's rows that say
    `**Level <n> bug.**`, up to the level, and `ids`, the rows of the cells known to be wrong. A bug is listed with a
    verdict; only a blocking one fails it, or a wrong cell whose row is gone."""
    every = {r[1]: r[0] for r in re.finditer(r"^\| (P\d+) \|.*", tasks, re.M)}
    rows = {i: r for i, r in every.items()
            if i in ids or any(int(n) <= level for n in re.findall(r"\*\*Level (\d+) bug\.\*\*", r))}
    return (sorted(rows), sorted(i for i, r in rows.items() if "**Blocks qualification**" in r),
            sorted(set(ids) - set(rows)))


def qualify(docs, state, level, folder):
    """Everything the spec has up to a level is proven by a reference skin that is right here and in Plexamp."""
    logs = [pathlib.Path(folder) / n for n in ("capture.log", "test.log")]
    probes = {p.stem: p for p in sorted(PROBES.glob("l[0-9]*-*.json")) if int(re.match(r"l(\d+)", p.stem)[1]) <= level}
    try: capture, test = (p.read_text() for p in logs)
    except OSError as error: raise Unusable(error)
    engine = [p for f in ENGINE for p in f.rglob("*.swift")]
    for log, sources in zip(logs, (list(probes.values()), [*probes.values(), REFERENCE_TEST, FIXTURE, *engine])):
        late = [p.name for p in sources if p.stat().st_mtime > log.stat().st_mtime]
        if late: raise Unusable(f"{log.name} is older than {late[0]}: make it again")
    tests = re.findall(r"func (test\w+)\(", REFERENCE_TEST.read_text())
    plexamp, problems = evidence_problems(capture, test, probes, tests)
    if not any(s.startswith(f"l{level}-") for s in probes): problems.append(f"no reference skin of level {level}")
    # The engine level is the spec's minor version: the 0.35.x changes are level 35 (spec_names reads it the same way).
    if number(state["reviewed"])[1] < level: problems.append(f"the spec is reviewed only to {state['reviewed']}")
    # Only the reference skins up to this level may cover a name: a higher one was never checked against Plexamp here.
    covering = "\n".join(p.read_text() for p in probes.values())
    rows = list(gap_rows(spec_names(docs), engine_names(), covering, state["declined"], {}))
    due = {s: [r for r in rows if r[0] == s and (r[2] or 0) <= level] for s in ("missing", "unproven")}
    problems += [f"{len(names)} {s} at level {level} or below" for s, names in due.items() if names]
    # The known differences are the reference test's cells, keyed `l<level>-<area> <cell>`: each counts up to its level.
    known = {p for at, p in re.findall(r'"l(\d+)-[^"]*": "(P\d+)"', REFERENCE_TEST.read_text()) if int(at) <= level}
    bugs, blocking, unrowed = open_bugs(known, TASKS[0].read_text(), level)
    if unrowed: problems.append("no row in PLEXAMP_TASKS.md for " + ", ".join(unrowed))
    if blocking: problems.append("blocked by " + ", ".join(blocking))
    print("\n".join(problems))
    verdict = "no" if problems else "yes"
    current = load_state()   # another session may have written the file since this run loaded it: only this key changes
    current["qualified"][str(level)] = {"verdict": verdict, "plexamp": plexamp, "date": str(datetime.date.today()), "why not": problems, "open bugs": bugs}
    save_state(current)
    print(f"QUALIFY level={level} plexamp={plexamp} verdict={verdict} open={','.join(bugs) or 'none'}")
    return 1 if problems else 0


def selftest():
    changes = "# Changes\n\n## 0.41.0 (x)\n\n- `player.still` is new.\n\n## 0.35.2 (x)\n\n- a fix\n\n## 0.35.0 (x)\n\n- `album.rating`\n"
    language = ("## Inputs\n\n| Input | Type | What |\n|---|---|---|\n| `playing`, `track.title` | bool | |\n"
                "| `album.rating` | int | |\n| `player.still` | bool | |\n\n## The engine's functions\n\n`skin.ease(a, b)`\n\n"
                "## Strings\n\n| Member | Gives | |\n|---|---|---|\n| `s.lower()` | string | |\n")
    skins = ("| type | draws | its own properties |\n| --- | --- | --- |\n| `box` | nothing | |\n| `lyrics` | words (engine level 36) | |\n"
             "| `path` | a shape | `trimStart..trimEnd`; `settle: 3` holds; `sung` (words; engine level 36) |\n\n| On | Key | |\n|---|---|---|\n| the skin | `lists` | |\n\n"
             "Actions: `toggle prev` (held, `toggle` stops (`never`)), `rate:<n>`\nand `open`.\n\nMore.\n")
    docs = {"changes.md": changes.encode(), "language.md": language.encode(), "skins.md": skins.encode()}
    found = spec_names(docs)
    assert found["node", "lyrics"] == 36 and found["input", "player.still"] == 41 and found["input", "playing"] is None
    assert {n for k, n in found if k == "action"} == {"toggle", "prev", "rate", "open"}, found
    with tempfile.TemporaryDirectory() as folder:
        (pathlib.Path(folder) / "PlexampRenderer.swift").write_text('switch n.type {\ncase "box", "art":\n}\n')
        (pathlib.Path(folder) / "PlexampAction.swift").write_text('switch text {\ncase "toggle": x\n}\n')
        (pathlib.Path(folder) / "Inputs.swift").write_text(
            '("track", .record(["title": .string("")]))\n// "player.still"\nlet x = ["playing", "rating", "album", "lyrics", "lower", "ease", "prev"]\n')
        (pathlib.Path(folder) / "PlexampPlays.swift").write_text('return ["plays": .int(count),\n "lastPlayed": .int(0)]\n}')
        (pathlib.Path(folder) / "PlexampLibraryList.swift").write_text('return .record([\n"year": .int(1),\n].merging(plays ? x : [:]) { $1 })')
        (pathlib.Path(folder) / "PlexampSkinExpansion.swift").write_text('let keys = node["type"] as? String == "poster" ? a : b')
        names = engine_names([pathlib.Path(folder)])
        assert {"item.plays", "queue.lastPlayed", "item.year"} <= names[""] and "poster" in names["node"], names
    text = '{"type": "box", "fill": "=playing ? skin.ease(1.0, 2.0) : 0.0"}'
    status = {n: s for s, _, _, _, n in gap_rows(found, names, text, {"action open": "ours"}, {})}
    assert status == {"playing": "covered", "track.title": "unproven", "album.rating": "missing", "player.still": "missing",
                      "ease": "covered", "s.lower": "unproven", "box": "covered", "lyrics": "missing",
                      "toggle": "unproven", "prev": "missing", "rate": "missing", "open": "declined",
                      "path": "missing", "trimStart": "missing", "trimEnd": "missing", "settle": "missing", "sung": "missing",
                      "lists": "missing"}, status
    assert found["prop", "sung"] == 36 and found["prop", "settle"] is None
    assert [v for v, _ in newer(docs, {"reviewed": "0.35.0"})] == ["0.41.0", "0.35.2"]
    assert undecided(["0.41.0", "0.35.2"], {"0.41.0": ["P7", "no effect: x"]}, "| P7 | row |") == ["0.35.2: no decision"]
    assert undecided(["1.0.0"], {"1.0.0": ["P8", "later"]}, "| P7 | row |") != []
    assert open_bugs({"P1", "P3"}, "| P1 | a |\n| P2 | b. **Level 3 bug.** **Blocks qualification** |\n| P4 | c. **Level 5 bug.** |\n| P5 | d |\n", 4) == (["P1", "P2"], ["P2"], ["P3"])
    good = "ORACLE l1-a captured\nORACLE skins=1 sizes=1 bad=0 plexamp=5.1.0-beta.6 out=x"
    ran = ("Test Case '-[NullPlayerAppTests.PlexampReferenceSkinTests testA]' passed (0.1 seconds).\n"
           "Test Case '-[NullPlayerAppTests.PlexampReferenceSkinTests testB]' passed (0.2 seconds).\n")
    tests = ["testA", "testB"]
    assert evidence_problems(good, ran, ["l1-a"], tests) == ("5.1.0-beta.6", [])
    for capture, test in ((good.replace(" captured", ""), ran), ("ORACLE RED l1-a@960x640\n" + good, ran), ("ORACLE AWAY l1-a@960x640\n" + good, ran), ("", ran),
                          (good, ran.replace("testB]' passed", "testB]' skipped")),   # a skipped cell is unchecked
                          (good, ran.split("\n")[0]),                                  # a filtered run: testB never ran
                          (good, ran.replace("testA]' passed", "testA]' failed")), (good, "")):
        assert evidence_problems(capture, test, ["l1-a"], tests)[1], (capture, test)
    for gone in ("## Inputs", "Actions:", "| On | Key |"):
        broken = {k: v.replace(gone.encode(), b"Reworded") for k, v in docs.items()}
        try: spec_names(broken)
        except Unusable: continue
        raise AssertionError(f"{gone} gone, and nothing said so")
    print("SELFTEST ok")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("drift", "gaps", "accept", "qualify", "selftest"))
    parser.add_argument("version", nargs="?", help="accept: a spec version; qualify: an engine level, else the target")
    parser.add_argument("--docs", help="a folder holding " + ", ".join(DOCS))
    parser.add_argument("--status", choices=("missing", "unproven", "covered", "declined"))
    parser.add_argument("--evidence", help="qualify: a folder holding capture.log and test.log")
    options = parser.parse_args()
    if options.command == "accept" and not options.version: parser.error("accept takes a version")
    if options.command == "qualify" and not options.evidence: parser.error("qualify takes --evidence")
    if options.command == "selftest": return selftest()
    try:
        docs, state = read_docs(options.docs), load_state()
        if options.command == "drift": return drift(docs, state)
        if options.command == "gaps": return gaps(docs, state, options.status)
        if options.command == "qualify":
            level = options.version or state["target"]
            if not str(level).isdigit(): raise Unusable(f"the level is a number, not {level!r}")
            return qualify(docs, state, int(level), options.evidence)
        return accept(docs, state, options.version)
    except Unusable as error:
        print(f"COMPAT could not check: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
