#!/bin/bash
#
# Static feature index of the AIMP skin corpus: what each skin asks of the player, read without
# running it, and whether NullPlayer answers it. One `swift test` writes it; this script checks it.
#
#   scripts/aimp_feature_index.sh <outdir> [--corpus <dir>] [--allow-dirty]
#
# Output: <outdir>/features.tsv — skin, sha256, load_ms, kind, feature, implemented, count (uses
# in that skin); the run's log in <outdir>/test.log. Kinds and what `implemented` reads are in
# skills/aimp-skin-guide/reference/harness.md § Corpus measurement; scripts/aimp_demand.sh ranks it.
#
# Follows scripts/wal_feature_index.sh: a run is a build, so it refuses a dirty tree without
# --allow-dirty, and fails if any archive is missing its `load` row, so no skin is skipped silently.

set -u -o pipefail
cd "$(dirname "$0")/.."
source scripts/lib/swiftpm.sh
source scripts/lib/wal_corpus.sh

usage() { echo "usage: aimp_feature_index.sh <outdir> [--corpus <dir>] [--allow-dirty]" >&2; exit 2; }

out="" corpus="$HOME/Library/Application Support/NullPlayer/AIMPSkins" allow_dirty=0
while [ $# -gt 0 ]; do
    case "$1" in
        --allow-dirty) allow_dirty=1; shift ;;
        --corpus) [ $# -ge 2 ] || usage; corpus="$2"; shift 2 ;;
        -*) echo "unknown option: $1" >&2; usage ;;
        *) [ -n "$out" ] && usage; out="$1"; shift ;;
    esac
done
[ -n "$out" ] || usage
[ -d "$corpus" ] || { echo "aimp_feature_index: no corpus at $corpus" >&2; exit 1; }

wal_require_clean_tree aimp_feature_index "$allow_dirty" || exit 1

mkdir -p "$out" && out=$(cd "$out" && pwd) || { echo "aimp_feature_index: cannot use $out as the output directory" >&2; exit 1; }
rm -f "$out/features.tsv"
echo "aimp_feature_index: $corpus -> $out (rev $(git rev-parse --short HEAD 2>/dev/null || echo unknown))"

started=$(date +%s)
# Redirect, do not pipe.
AIMP_CORPUS_PATH="$corpus" AIMP_FEATURES_OUT="$out/features.tsv" \
    swift test ${SWIFTPM_ARGS[@]+"${SWIFTPM_ARGS[@]}"} --filter AIMPStaticDemandTests > "$out/test.log" 2>&1
status=$?
# A failed test process is a failed run even with a complete TSV. An archive that fails to load is a
# `load failed` row, not a failed process.
if [ "$status" -ne 0 ] || [ ! -s "$out/features.tsv" ]; then
    echo "aimp_feature_index: swift test exit $status, features.tsv $([ -s "$out/features.tsv" ] && echo present || echo missing); see $out/test.log" >&2
    tail -30 "$out/test.log" >&2
    exit 1
fi

# The extensions are AIMPSkinImporter.fileExtensions, the one list: read from its source, not copied here.
exts=$(sed -n 's/^    static let fileExtensions = \[\(.*\)\]$/\1/p' Sources/NullPlayer/AIMPSkin/AIMPSkinImporter.swift | tr -d ' "')
[ -n "$exts" ] || { echo "aimp_feature_index: no fileExtensions in AIMPSkinImporter.swift" >&2; exit 1; }

python3 -I - "$corpus" "$out/features.tsv" "$(( $(date +%s) - started ))" "$exts" <<'PYCHECK'
import os, re, sys

corpus, features, seconds, exts = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4].split(",")
# The test's own selection (AIMPCorpusLoadTests.installedSkins): AIMPSkinImporter.fileExtensions, any case,
# regular files, hidden ones skipped, and a name needs its extension after a dot.
archives = {name for name in os.listdir(corpus)
            if not name.startswith(".") and "." in name and name.rsplit(".", 1)[-1].lower() in exts
            and os.path.isfile(os.path.join(corpus, name))}
loads, slowest = {}, {}
for line in list(open(features, encoding="utf-8"))[1:]:
    skin, _, ms, kind, feature, _, _ = line.rstrip("\n").split("\t")
    # The test escapes a backslash, tab and newline in the name (`\\`, `\t`, `\n`).
    skin = re.sub(r"\\(.)", lambda m: {"t": "\t", "n": "\n"}.get(m.group(1), m.group(1)), skin)
    slowest[skin] = int(ms)
    if kind == "load":
        loads[skin] = feature
missing = sorted(archives - set(loads), key=str.lower)
if missing:
    sys.exit(f"aimp_feature_index: {len(missing)} archives have no load row: " + ", ".join(missing[:10]))
failed = sorted(skin for skin, outcome in loads.items() if outcome == "failed")
top = sorted(slowest.items(), key=lambda item: -item[1])[:5]
print(f"aimp_feature_index: {len(archives)} archives, {len(archives) - len(failed)} loaded, {len(failed)} failed "
      f"({', '.join(failed)}); {seconds} s; slowest " + ", ".join(f"{skin} {ms} ms" for skin, ms in top))
PYCHECK
