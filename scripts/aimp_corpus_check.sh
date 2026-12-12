#!/bin/bash
# Checks the local AIMP corpus against docs/aimp/corpus-manifest.tsv. Every manifest row's skin file
# must be in AIMPSkins/ with the recorded sha256 (the skin file, not the catalog zip), and every file
# there must have a row. Prints the counts and exits 1 on any mismatch.
set -u
repo="$(cd "$(dirname "$0")/.." && pwd)"
root="${AIMP_SKINS:-$HOME/Library/Application Support/NullPlayer/AIMPSkins}"
manifest="$repo/docs/aimp/corpus-manifest.tsv"
[ -d "$root" ] || { echo "no corpus at $root" >&2; exit 1; }
[ -r "$manifest" ] || { echo "no manifest at $manifest" >&2; exit 1; }

ok=0; bad=0
while IFS=$'\t' read -r _id _title _ver _size _zip skin sha; do
    got=$(shasum -a 256 "$root/$skin" 2>/dev/null | cut -d' ' -f1)
    if [ "$got" = "$sha" ]; then ok=$((ok + 1)); else bad=$((bad + 1)); echo "MISMATCH $skin"; fi
done < <(tail -n +2 "$manifest")

extra=$(comm -13 <(tail -n +2 "$manifest" | cut -f6 | sort) <(ls -1A "$root" | sort))
while IFS= read -r f; do [ -n "$f" ] && { bad=$((bad + 1)); echo "NOT IN MANIFEST $f"; }; done <<<"$extra"

echo "corpus $root: $ok manifest rows match, $bad problems"
[ "$bad" -eq 0 ]
