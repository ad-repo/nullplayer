#!/bin/bash
#
# The AIMP demand index: scripts/aimp_feature_index.sh's features.tsv ranked by reach.
#
#   scripts/aimp_demand.sh <features.tsv> > demand.tsv
#   scripts/aimp_demand.sh <features.tsv> --check skills/aimp-skin-guide/reference/function-map.md
#
# demand.tsv: one row per (kind, feature, implemented) with the skins that use it (counted by
# sha256, so a skin added twice counts once), its uses across them, the skins that leave the feature
# unanswered in any state (`unanswered`, the same on each of its rows: a skin in two unanswered states
# counts once), and up to three sample skins (by file name). Ordered by skins, then kind and feature, so the output is a pure function of
# the index. AIMP has no tier manifest, unlike scripts/wal_demand.sh.
#
# --check fails when the function map has drifted from the index: a feature some skin uses that
# NullPlayer does not answer (implemented not `yes`; `hint` and `load` rows aside) has no row in
# the map, or a row the map calls `mapped` is not answered. A map name may end in `*`
# (`prvEqualizer.Band*`). See skills/aimp-skin-guide/reference/harness.md § Corpus measurement.

set -u -o pipefail

usage() { echo "usage: aimp_demand.sh <features.tsv> [--check <function-map.md>]" >&2; exit 2; }
[ $# -eq 1 ] || [ $# -eq 3 ] || usage
[ -f "$1" ] || { echo "aimp_demand: no index at $1 (scripts/aimp_feature_index.sh <dir>)" >&2; exit 1; }
[ $# -eq 1 ] || { [ "$2" = --check ] && [ -f "$3" ]; } || usage

python3 -I - "$@" <<'PYDEMAND'
import re, sys
from collections import defaultdict

index, check = sys.argv[1], (sys.argv[3] if len(sys.argv) > 3 else None)
skins, uses, names = defaultdict(set), defaultdict(int), defaultdict(set)
unanswered = defaultdict(set)  # (kind, feature) -> skins with it in a state other than yes
counted = set()
for line in list(open(index, encoding="utf-8"))[1:]:
    skin, digest, _, kind, feature, implemented, count = line.rstrip("\n").split("\t")
    key = (kind, feature, implemented)
    skins[key].add(digest)
    if implemented != "yes": unanswered[(kind, feature)].add(digest)
    # Two file names with one digest are one skin: its uses count once.
    if (key, digest) not in counted:
        counted.add((key, digest))
        uses[key] += int(count)
    names[key].add(skin)

if check is None:
    print("kind\tfeature\timplemented\tskins\tuses\tunanswered\tsamples")
    for key in sorted(skins, key=lambda k: (-len(skins[k]), k)):
        samples = ", ".join(sorted(names[key], key=str.lower)[:3])
        print("\t".join(key) + f"\t{len(skins[key])}\t{uses[key]}\t{len(unanswered[key[:2]])}\t{samples}")
    sys.exit(0)

# The map's table rows: | channel | AIMP name | reach | counterpart | status | oracle |. A cell may hold
# an escaped pipe (`\|`), which is not a separator.
rows = []
for line in open(check, encoding="utf-8"):
    cells = [cell.strip().strip("`").replace("\\|", "|")
             for cell in re.split(r"(?<!\\)\|", line.strip().strip("|"))]
    if line.startswith("|") and len(cells) >= 5 and cells[0] not in ("Channel", "") and not set(cells[0]) <= set("-:"):
        rows.append((cells[0], cells[1], cells[4]))

def mapped(kind, feature):
    # A name is literal, except a trailing `*` (`prvEqualizer.Band*`): brackets are not wildcards.
    return [status for channel, name, status in rows
            if channel == kind and (feature.startswith(name[:-1]) if name.endswith("*") else feature == name)]

problems = []
for kind, feature, implemented in sorted(skins):
    statuses = mapped(kind, feature)
    if implemented != "yes" and kind not in ("hint", "load") and not statuses:
        problems.append(f"unmapped: {kind} {feature} ({implemented}, {len(skins[(kind, feature, implemented)])} skins)")
    if implemented != "yes" and "mapped" in statuses:
        problems.append(f"mapped but not answered: {kind} {feature} ({implemented})")
for problem in problems:
    print(problem)
print(f"aimp_demand --check: {len(rows)} map rows, {len(problems)} problems")
sys.exit(1 if problems else 0)
PYDEMAND
