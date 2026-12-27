#!/usr/bin/env python3
"""What the corpus uses: how many skins hold each node type, action, icon (not raw path data), font and bundled file kind.

    python3 -I census.py [folder of .json and .plexampskin, the installed corpus by default]
"""
import collections, json, pathlib, sys, zipfile

folder = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path.home() / "Library/Application Support/NullPlayer/PlexampSkins"
tables = {k: collections.Counter() for k in ("nodes", "actions", "icons", "fonts", "top-level keys", "files")}
skins = bundles = 0


def walk(o, found):
    if isinstance(o, list):
        for v in o: walk(v, found)
    elif isinstance(o, dict):
        for key, table in (("type", "nodes"), ("action", "actions"), ("font", "fonts"), ("icon", "icons")):
            v = o.get(key)
            # An action's argument is the skin's own (`flip:about`): its kind is what counts.
            if isinstance(v, str) and v and v[0] not in "=$" and not (key == "icon" and " " in v):
                found[table].add(v.split(":")[0] + ":" if key == "action" and ":" in v else v)
        for v in o.values(): walk(v, found)


for path in sorted(folder.iterdir()):
    found = collections.defaultdict(set)
    if path.suffix == ".json":
        skin = json.loads(path.read_text())
    elif path.suffix == ".plexampskin":
        with zipfile.ZipFile(path) as z:
            names = [n for n in z.namelist() if not n.endswith("/")]
            skin = json.loads(z.read(next(n for n in names if n.split("/")[-1] == "skin.json")))
        bundles += 1
        found["files"] = {pathlib.PurePath(n).suffix.lower() for n in names}
    else:
        continue
    skins += 1
    # `settings` and `credits` hold `type`s and names that are no node's.
    walk({k: v for k, v in skin.items() if k not in ("settings", "credits", "fonts")}, found)
    found["top-level keys"] = set(skin)
    for table, values in found.items(): tables[table].update(values)

print(f"CENSUS skins={skins} bundles={bundles}")
for name, counts in tables.items():
    print(f"{name}: " + ", ".join(f"{k} {n}" for k, n in counts.most_common()))
