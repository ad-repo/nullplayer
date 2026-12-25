#!/bin/bash
# Fetches the oracle captures (what real AIMP and Sonique drew) from the pinned release of the
# private data repo into ~/Library/Application Support/NullPlayer/, where the harnesses read them.
# Comparing needs only these; making new captures needs your own oracle install (each family's
# reference/harness.md). Needs `gh auth login` with access to the data repo.
#
# Usage: scripts/fetch_oracle_data.sh [--force]
#
# Own download code, not bootstrap.sh's: its helpers fetch public frameworks into Frameworks/ and
# fall back to a public URL, which a private data repo cannot serve.
# Extraction happens in a staging directory first, so a failed download or extraction leaves the
# install untouched. The marker goes before the copy, so a copy that fails part-way is fetched again
# on the next run (a file it left truncated then shows as a conflict, which --force replaces).
# An existing file that differs from the release's copy is never overwritten unless --force
# (identical ones, from an earlier release, are not conflicts); files a release drops are not
# removed, so they stay in place after an update.
#
# A new release: cut it in the data repo (its README says how), then update TAG and SUMS here.
set -euo pipefail

REPO="ad-repo/nullplayer-oracle-data"
TAG="2026-12-24"
SUMS="ab221c1b223ec8fc500edf6a926ad1b110f2db0714ac11e0f65a9bc0cbe9c56d  aimp-pairs.tar
11ab1e50e77ac95516400990994a7822148b00877eea6a54929d39160d320875  sonique-captures.tar"

DEST="$HOME/Library/Application Support/NullPlayer"
MARK="$DEST/.oracle-data-tag"

FORCE=false
if [[ "${1:-}" == "--force" ]]; then
    FORCE=true
fi

if [[ "$FORCE" == false && -f "$MARK" && "$(cat "$MARK")" == "$TAG" ]]; then
    echo "Oracle data $TAG already installed in $DEST (--force fetches it again)"
    exit 0
fi

if ! command -v gh &> /dev/null; then
    echo "Needs the GitHub CLI (gh): install it, then run gh auth login" >&2
    exit 1
fi
if ! gh auth status &> /dev/null; then
    echo "gh is not logged in to github.com; run gh auth login (the data repo is private)" >&2
    exit 1
fi

TMP=$(mktemp -d)
trap 'rm -r "$TMP"' EXIT

while read -r _ name; do
    gh release download "$TAG" -R "$REPO" -p "$name" -D "$TMP"
done <<<"$SUMS"
(cd "$TMP" && shasum -a 256 -c <<<"$SUMS")

STAGE="$TMP/stage"
mkdir "$STAGE"
while read -r _ name; do
    tar -xf "$TMP/$name" -C "$STAGE"
done <<<"$SUMS"

# The layout the harnesses read (aimp_visual_pair.sh, the sonique oracle sweep).
for dir in AIMPOracle/pairs SoniqueOracle/captures; do
    if [[ ! -d "$STAGE/$dir" ]]; then
        echo "Release $TAG has no $dir/ after extraction; the harnesses would not find it" >&2
        exit 1
    fi
done

conflicts=()
while IFS= read -r f; do
    if [[ -e "$DEST/$f" ]] && ! cmp -s "$STAGE/$f" "$DEST/$f"; then
        conflicts+=("$f")
    fi
done < <(cd "$STAGE" && find . -type f | sed 's|^\./||')
if (( ${#conflicts[@]} > 0 )) && [[ "$FORCE" == false ]]; then
    echo "Refusing to overwrite ${#conflicts[@]} file(s) in $DEST that differ from the release, e.g. ${conflicts[0]}" >&2
    echo "Move them aside, or rerun with --force to replace them with the release's copies." >&2
    exit 1
fi

mkdir -p "$DEST"
rm -f "$MARK"
cp -Rf "$STAGE/." "$DEST/"
echo "$TAG" > "$MARK"
echo "Oracle data $TAG installed in $DEST"
