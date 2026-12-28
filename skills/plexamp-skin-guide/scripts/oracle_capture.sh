#!/bin/bash
# Captures Plexamp desktop wearing each corpus skin, the family's oracle (plexamp-skin-guide
# reference/harness.md § The oracle). Plexamp must be running with its full-screen player open, its
# Skins Folder set to ~/PlexampOracle and the skin "Oracle" worn; this script rewrites that skin.
#
#   oracle_capture.sh <outdir> [skin ...]     (default: every skin in the corpus folder)
#
# Writes <outdir>/<skin>@<size>.png for each size in SIZES (WxH: the Desktop window; "compact": the
# Compact window mode), and <outdir>/state.txt with the timeline the captures were taken at.
set -euo pipefail
OUT="${1:?usage: oracle_capture.sh <outdir> [skin ...]}"; shift || true
HERE="$(cd "$(dirname "$0")" && pwd)"
CORPUS="${PLEXAMP_ORACLE_CORPUS:-$HOME/Library/Application Support/NullPlayer/PlexampSkins}"   # another folder for probe skins
ORACLE="$HOME/PlexampOracle/oracle"
SIZES=(${PLEXAMP_ORACLE_SIZES:-960x640 1280x800 640x900})
TOOLS="${TMPDIR:-/tmp}/plexamp-oracle-tools"; mkdir -p "$TOOLS" "$OUT"
[ -x "$TOOLS/winid" ] || swiftc -O -o "$TOOLS/winid" "$HERE/plexamp_winid.swift"
PID=$(pgrep -x Plexamp | head -1) || { echo "ORACLE FAIL: Plexamp is not running"; exit 1; }
[ -f "$ORACLE/skin.json" ] || { echo "ORACLE FAIL: no $ORACLE/skin.json (set Plexamp's Skins Folder to ~/PlexampOracle, wear Oracle)"; exit 1; }
winid() { "$TOOLS/winid" "$PID" | awk '$NF=="Plexamp"{print $1; exit}'; }
mode() { osascript -e "tell application \"System Events\" to tell process \"Plexamp\" to click menu item \"$1\" of menu 1 of menu bar item \"Window\" of menu bar 1" >/dev/null; }
size() { osascript -e "tell application \"System Events\" to tell process \"Plexamp\" to set position of window 1 to {200, 80}" \
                   -e "tell application \"System Events\" to tell process \"Plexamp\" to set size of window 1 to {$1, $2}" >/dev/null; }
curl -s -m 4 -H 'X-Plex-Client-Identifier: oracle' "http://127.0.0.1:32500/player/timeline/poll?wait=0&commandID=1" \
  | grep -o '<Timeline [^>]*type="music"[^>]*>' > "$OUT/state.txt" || true

# The skin as Plexamp's folder takes it: skin.json named Oracle, a bundle's files beside it.
wear() {
  local src="$1"
  find "$ORACLE" -mindepth 1 -delete
  case "$src" in
    *.plexampskin) unzip -q -o "$src" -d "$ORACLE" ;;
    *) cp "$src" "$ORACLE/skin.json" ;;
  esac
  python3 -I -c 'import json,sys; p=sys.argv[1]; j=json.load(open(p)); j["name"]="Oracle"; json.dump(j,open(p,"w"))' "$ORACLE/skin.json"
  sleep 3
}

if [ $# -gt 0 ]; then SKINS=("$@"); else
  SKINS=(); while IFS= read -r f; do SKINS+=("$(basename "${f%.*}")"); done < <(find "$CORPUS" -maxdepth 1 -type f \( -iname '*.json' -o -iname '*.plexampskin' \) | sort)
fi
# Plexamp (Electron) paints nothing while its window is covered: a capture of it behind another app is a
# blank dark frame (2026-12-25). Bring it to the front first; this script never types into it.
osascript -e 'tell application "Plexamp" to activate' \
          -e 'tell application "System Events" to tell process "Plexamp" to set value of attribute "AXMinimized" of window 1 to false' >/dev/null; sleep 1
mode Desktop; sleep 2
n=0
for name in "${SKINS[@]}"; do
  src="$CORPUS/$name.plexampskin"; [ -f "$src" ] || src="$CORPUS/$name.json"
  [ -f "$src" ] || { echo "ORACLE SKIP $name: not in the corpus"; continue; }
  wear "$src"
  for s in "${SIZES[@]}"; do
    if [ "$s" = compact ]; then mode Compact; sleep 3; else size "${s%x*}" "${s#*x}"; sleep 2; fi
    screencapture -x -o -l "$(winid)" "$OUT/$name@$s.png"
    [ "$s" = compact ] && { mode Desktop; sleep 2; }
  done
  n=$((n + 1)); echo "ORACLE $name ok"
done
size 960 640
echo "ORACLE skins=$n sizes=${#SIZES[@]} out=$OUT"
