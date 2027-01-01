#!/bin/bash
# Captures Plexamp desktop wearing each corpus skin, the family's oracle (plexamp-skin-guide
# reference/harness.md § The oracle). Plexamp must have its full-screen player open, its Skins Folder set to
# ~/PlexampOracle and the skin "Oracle" worn; this script opens Plexamp if it is closed, rewrites that skin, and
# puts back what it held at the end.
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
APP="$("$HERE/plexamp_app.sh")" || exit 2   # the one copy: it is launched, and its version read
if ! pgrep -x Plexamp >/dev/null; then
  open "$APP" || { echo "ORACLE FAIL: no Plexamp in /Applications or ~/Applications"; exit 1; }
  for _ in $(seq 30); do pgrep -x Plexamp >/dev/null && [ -n "$("$TOOLS/winid" "$(pgrep -x Plexamp | head -1)")" ] && break; sleep 1; done
  sleep 5
fi
PID=$(pgrep -x Plexamp | head -1) || { echo "ORACLE FAIL: Plexamp did not start"; exit 1; }
[[ "$(ps -o comm= -p "$PID")" == "$APP/Contents/MacOS/"* ]] || { echo "ORACLE FAIL: the running Plexamp is not $APP: quit it and run again"; exit 1; }
[ -f "$ORACLE/skin.json" ] || { echo "ORACLE FAIL: no $ORACLE/skin.json (set Plexamp's Skins Folder to ~/PlexampOracle, wear Oracle)"; exit 1; }
winid() { "$TOOLS/winid" "$PID" | awk '$NF=="Plexamp"{print $1; exit}'; }
mode() { osascript -e "tell application \"System Events\" to tell process \"Plexamp\" to click menu item \"$1\" of menu 1 of menu bar item \"Window\" of menu bar 1" >/dev/null; }
size() { osascript -e "tell application \"System Events\" to tell process \"Plexamp\" to set position of window 1 to {200, 80}" \
                   -e "tell application \"System Events\" to tell process \"Plexamp\" to set size of window 1 to {$1, $2}" >/dev/null; }
curl -s -m 4 -H 'X-Plex-Client-Identifier: oracle' "http://127.0.0.1:32500/player/timeline/poll?wait=0&commandID=1" \
  | grep -o '<Timeline [^>]*type="music"[^>]*>' > "$OUT/state.txt" || true

# What the folder held goes back however this ends.
KEPT=$(mktemp -d); cp -R "$ORACLE/." "$KEPT/"
# The copy is removed only once the copy back has worked: a failed restore leaves it where it is.
restore() { find "$ORACLE" -mindepth 1 -delete && cp -R "$KEPT/." "$ORACLE/" && rm -rf "$KEPT" || { echo "ORACLE restore failed: what the folder held is in $KEPT" >&2; return 1; }; }
RESTORED=0
# A failed restore fails the run, and a nonzero status the run already had is kept.
trap 'rc=$?; [ "$RESTORED" = 1 ] || restore || [ "$rc" -ne 0 ] || rc=1; exit "$rc"' EXIT

# The skin as Plexamp's folder takes it: skin.json named Oracle, a bundle's files beside it.
wear() {
  local src="$1"
  find "$ORACLE" -mindepth 1 -delete
  case "$src" in
    *.plexampskin) unzip -q -o "$src" -d "$ORACLE" ;;
    *) cp "$src" "$ORACLE/skin.json"; for d in sounds pictures; do [ ! -d "$CORPUS/$d" ] || cp -R "$CORPUS/$d" "$ORACLE/"; done ;;   # the reference skins' files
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
# What is wrong with a capture, nothing when it is good. BLANK: one colour all over, Plexamp was covered. REFUSED:
# Plexamp's own red words at the top, over the skin it wore before; the strip they are in goes to $2. RED: a
# reference skin's check failed. AWAY: under a tenth of it is $3, the background the skin must show, so Plexamp is on another
# page than its player (2027-01-01: 32 captures of its Settings page passed as skins).
judge() { python3 -I - "$1" "$2" "${3:-}" <<'PY'
import os, re, sys
from PIL import Image
image = Image.open(sys.argv[1]).convert("RGB")
if all(low == high for low, high in image.resize((64, 64)).getextrema()): print("BLANK"); sys.exit()
strip = image.crop((0, 0, image.width, min(120, image.height)))
if sum(p == (237, 116, 112) for p in strip.getdata()) > 100: strip.save(sys.argv[2]); print("REFUSED"); sys.exit()
if re.match(r"l\d+-", os.path.basename(sys.argv[1])):
    red = sum(r > 215 and g < 90 and b < 90 for r, g, b in image.getdata())
    if red > 500: print("RED"); sys.exit()
if sys.argv[3]:
    fill = tuple(bytes.fromhex(sys.argv[3][1:]))
    if sum(p == fill for p in image.getdata()) * 10 < image.width * image.height: print("AWAY")
PY
}
# The plain colour behind a reference skin (its root's, or its first child's); nothing for any other skin.
background() { case "$(basename "$1")" in l[0-9]*-*.json) python3 -I -c 'import json,sys; r=json.load(open(sys.argv[1]))["root"]; print(r.get("fill") or r["children"][0]["fill"])' "$1" ;; esac; }
# A skin of one colour first: on another page than the player, every capture would be of that page. Without `landscape` a wide
# window has Plexamp's own layout.
PLAIN=$(mktemp -d); echo '{"format":0,"name":"Oracle","author":{"name":"NullPlayer"},"landscape":"root","root":{"type":"box","fill":"#c000c0","style":{"flex":1}}}' > "$PLAIN/skin.json"
wear "$PLAIN/skin.json"; screencapture -x -o -l "$(winid)" "$PLAIN/shot.png"
# BLANK is good here: the colour fills the window.
python3 -I -c 'import sys; from PIL import Image; i=Image.open(sys.argv[1]).convert("RGB"); r,g,b=i.getpixel((i.width//2,i.height//2)); sys.exit(not (r>150 and g<60 and b>150))' "$PLAIN/shot.png" \
  || { echo "ORACLE FAIL: Plexamp doesn't show the skin Oracle: open its full-screen player and wear it ($PLAIN/shot.png)"; exit 1; }
rm -rf "$PLAIN"
n=0; bad=0
for name in "${SKINS[@]}"; do
  src="$CORPUS/$name.plexampskin"; [ -f "$src" ] || src="$CORPUS/$name.json"
  [ -f "$src" ] || { echo "ORACLE SKIP $name: not in the corpus"; continue; }
  wear "$src"
  refused=0
  for s in "${SIZES[@]}"; do
    if [ "$s" = compact ]; then mode Compact; sleep 3; else size "${s%x*}" "${s#*x}"; sleep 2; fi
    screencapture -x -o -l "$(winid)" "$OUT/$name@$s.png"
    verdict=$(judge "$OUT/$name@$s.png" "$TOOLS/refused.png" "$(background "$src")")
    [ -z "$verdict" ] || { bad=$((bad + 1)); echo "ORACLE $verdict $name@$s"; }
    if [ "$verdict" = REFUSED ]; then
      [ -x "$TOOLS/ocr" ] || swiftc -O -o "$TOOLS/ocr" "$HERE/../../../scripts/capture_ocr.swift"
      "$TOOLS/ocr" "$TOOLS/refused.png" | cut -f2 | sed 's/^/  Plexamp: /'
      refused=1
      [ "$s" = compact ] && { mode Desktop; sleep 2; }   # the next skin's Desktop capture must not be Compact
      break
    fi
    [ "$s" = compact ] && { mode Desktop; sleep 2; }
  done
  if [ "$refused" = 1 ]; then continue; fi   # not a capture: counted in bad, not in skins
  n=$((n + 1)); echo "ORACLE $name captured"
done
size 960 640
restore && RESTORED=1 || exit 1
echo "ORACLE skins=$n sizes=${#SIZES[@]} bad=$bad plexamp=$(defaults read "$APP/Contents/Info" CFBundleShortVersionString) out=$OUT"
[ "$bad" -eq 0 ]
