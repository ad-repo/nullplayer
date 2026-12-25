#!/bin/bash
# Fetches the oracle captures (what real AIMP and Sonique drew) from the pinned release of the
# private data repo into ~/Library/Application Support/NullPlayer/, where the harnesses read them.
# Comparing needs only these; making new captures needs your own oracle install (each family's
# reference/harness.md). Needs `gh auth login` with access to the data repo.
#
# Usage: scripts/fetch_oracle_data.sh [--force]
#
# A new release: cut it in the data repo (its README says how), then update TAG and SUMS here.
set -euo pipefail

REPO="ad-repo/nullplayer-oracle-data"
TAG="2026-12-24"
SUMS="ab221c1b223ec8fc500edf6a926ad1b110f2db0714ac11e0f65a9bc0cbe9c56d  aimp-pairs.tar
faae656ab0e594cd1ffd32b87fafa682b5581cf7837c960a7fe9230b2bc0d1e6  aimp-sources.tar
11ab1e50e77ac95516400990994a7822148b00877eea6a54929d39160d320875  sonique-captures.tar"

DEST="$HOME/Library/Application Support/NullPlayer"
MARK="$DEST/.oracle-data-tag"

if [[ "${1:-}" != "--force" && -f "$MARK" && "$(cat "$MARK")" == "$TAG" ]]; then
    echo "Oracle data $TAG already installed in $DEST (--force fetches it again)"
    exit 0
fi

TMP=$(mktemp -d)
trap 'rm -r "$TMP"' EXIT
for f in $(awk '{print $2}' <<<"$SUMS"); do
    gh release download "$TAG" -R "$REPO" -p "$f" -D "$TMP"
done
(cd "$TMP" && shasum -a 256 -c <<<"$SUMS")
mkdir -p "$DEST"
for f in $(awk '{print $2}' <<<"$SUMS"); do
    tar -xf "$TMP/$f" -C "$DEST"
done
echo "$TAG" > "$MARK"
echo "Oracle data $TAG installed in $DEST"
