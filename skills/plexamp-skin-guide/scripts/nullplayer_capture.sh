#!/bin/bash
# The NullPlayer side of the oracle comparison: the running debug build (launch.sh plexamp:<skin>) wears
# each corpus skin through the MCP server, its window sized as oracle_capture.sh sizes Plexamp's, and
# each frame is captured to <outdir>/<skin>@<WxH>.png, the oracle's names.
#
#   nullplayer_capture.sh <outdir> [skin ...]
set -euo pipefail
OUT="${1:?usage: nullplayer_capture.sh <outdir> [skin ...]}"; shift || true
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
CORPUS="$HOME/Library/Application Support/NullPlayer/PlexampSkins"
SIZES=(${PLEXAMP_ORACLE_SIZES:-960x640 1280x800 640x900})
MCP="$ROOT/skills/mcp-server/scripts/mcp-call.sh"; WH="$ROOT/skills/app-control/scripts/winhelper"
PID=$(pgrep -f "debug/NullPlayer" | head -1) || { echo "CAPTURE FAIL: the debug build is not running"; exit 1; }
mkdir -p "$OUT"
size() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to set position of window \"NullPlayer — Plexamp\" to {200, 80}" \
                   -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to set size of window \"NullPlayer — Plexamp\" to {$1, $2}" >/dev/null; }
if [ $# -gt 0 ]; then SKINS=("$@"); else
  SKINS=(); while IFS= read -r f; do SKINS+=("$(basename "${f%.*}")"); done < <(find "$CORPUS" -maxdepth 1 -type f \( -iname '*.json' -o -iname '*.plexampskin' \) | sort)
fi
n=0
for name in "${SKINS[@]}"; do
  letter=$(printf '%s' "${name:0:1}" | tr '[:lower:]' '[:upper:]')
  # The reply names what was picked: a loose match (the nano's own "Click wheel" setting, for `wheel`) is no pick.
  "$MCP" skin "{\"name\":\"Plexamp 5 › $letter › $name\"}" | grep -qF "› $letter › $name ✓" || { echo "CAPTURE SKIP $name: not picked"; continue; }
  sleep 1
  for s in "${SIZES[@]}"; do
    size "${s%x*}" "${s#*x}"; sleep 1.5
    id=$("$WH" windows --pid "$PID" | awk -F'\t' '$8=="NullPlayer — Plexamp"{print $1; exit}')
    "$WH" capture "$id" "$OUT/$name@$s.png" --pid "$PID" >/dev/null
  done
  n=$((n + 1)); echo "CAPTURE $name ok"
done
echo "CAPTURE skins=$n sizes=${#SIZES[@]} out=$OUT"
