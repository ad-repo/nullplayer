#!/bin/bash
# window-interaction-matrix.sh <skin> <out.tsv> [app args…]
#
# Opens, stretches and closes every Windows-menu window of one skin, then the main window, through
# real menu presses, drags and clicks on the debug build, with a track playing. Per window:
#   open             Windows-menu toggle; a new on-screen window, menu checked
#   close            at the opened size
#   reopen, stretch  drags br, bottom, right, left, top by 40 pt; each records resize/move/none. A
#                    window that does not stretch is a result, not a failure
#   close-stretched  the close again, at the stretched size
# The main window is stretched and closed last (in Classic that quits the app).
#
# A close click-searches the top-right corner, down to 40 pt (a stretched window can letterbox its
# art and move the close button down), likeliest point first and at most CLOSE_CLICKS presses
# (default 12). It is CLOSED only when the window is off screen, its Windows-menu item is unchecked
# and Accessibility does not report it minimized.
# Only opaque art is clicked or dragged (alpha >= 250 in the window's capture). A skin's shadow
# margin and anti-aliased rim are drawn faintly (Kenwood KX-800's corner: alpha 4 to 75), look
# like the desktop, and pass the window-rectangle guard, which is how this once clicked "the
# desktop" for minutes (2026-12-16). A grab point that is not opaque logs `drag-<edge> transparent`, and a
# corner with no opaque point is NOT-CLOSED without a click. Every press is logged to
# <out.tsv>.presses.tsv. Before every step the pointer is parked at 100,100 (a move, never a
# click) so no hover state rides into the next grab. A miss that shades, resizes or minimizes the window is logged as `<step>-miss` and undone.
#
# **To stop it, move the mouse or hold Escape.** Before every step it checks that the pointer is
# where it last left it (`winhelper stopped`). It stops on the first move, logs `STOPPED` and exits
# 3, so a loop over skins must stop on exit 3. A quit app ends the run (exit 1).
# NOT-CLOSED saves `noclose-<skin>-<window>-<step>.png` beside <out.tsv>; it is not by itself a
# defect: Original/Metal with Hide Title Bars on (`-hideTitleBars NO` shows them for one run) and
# some gloss-framed `.wmz`/`.wal` windows have no close target, and a synthetic click can miss a window
# a real one closes (B263: CPro_iPhone3gv2's host-chrome About logged a hitTest and no mouseDown).
#
# WINDOWS="Playlist Editor,Equalizer" runs only those Windows-menu items (`Main` for the main window).
# Every wait is a 0.1 s poll for the change it waits for, capped, not a fixed sleep.
#
# App args go to the launched app. TAG=<label> is appended to the skin column. The repo is the
# checkout this script lives in, so a worktree's copy measures that worktree's build.
# Rows: skin  window  step  result  detail. Stdout: one MATRIX line per skin.
set -u
[ $# -ge 2 ] || { sed -n '2,32p' "$0"; exit 2; }
SKIN=$1; OUT=$2; shift 2; APPARGS=("$@")
TAG=${TAG:-}
R=$(cd "$(dirname "$0")/../../.." && pwd)
WH=$R/skills/app-control/scripts/winhelper; MENU=$R/skills/app-control/scripts/menu.applescript
[ -x "$WH" ] || { echo "winhelper missing: run skills/app-control/scripts/build.sh"; exit 1; }
mkdir -p "$(dirname "$OUT")"; SHOTS=$(cd "$(dirname "$OUT")" && pwd)
[ -s "$OUT" ] || printf 'skin\twindow\tstep\tresult\tdetail\n' > "$OUT"
"$R/skills/app-control/scripts/launch.sh" "$SKIN" ${APPARGS[@]+-- "${APPARGS[@]}"} >/dev/null 2>&1 </dev/null \
  || { echo "MATRIX $SKIN$TAG: LAUNCH FAIL"; exit 1; }
PID=$(pgrep -nf '/\.build/.*/NullPlayer( |$)')   # what launch.sh started, never the installed app
SAFE=${SKIN//[^A-Za-z0-9]/_}$TAG

CLOSE_CLICKS=${CLOSE_CLICKS:-12}
PRESSES=$OUT.presses.tsv
[ -s "$PRESSES" ] || printf 'skin\twindow\tstep\tx\ty\tresult\n' > "$PRESSES"
emit() { printf '%s\t%s\t%s\t%s\t%s\n' "$SKIN$TAG" "$1" "$2" "$3" "${4:-}" >> "$OUT"; }
alive() { kill -0 "$PID" 2>/dev/null; }
# press <window> <step> <verb> <x> <y> [<x> <y>…]: one winhelper click or drag, logged with what
# winhelper said (a refused press posts nothing). LX,LY is where it leaves the pointer.
press() {
  local name=$1 step=$2 verb=$3 res; shift 3
  local ok=0
  res=$("$WH" "$verb" "$@" 2>&1 </dev/null) && res=posted || { ok=1; res="refused: ${res##*winhelper: }"; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$SKIN$TAG" "$name" "$step" "$1" "$2" "$res" >> "$PRESSES"
  [ "$ok" = 1 ] || { LX=${*: -2:1}; LY=${*: -1}; }
  return $ok
}
LX=; LY=
# The user's stop: the pointer is not where this script last left it, or Escape is held.
check_stop() {
  local why
  [ -n "$LX" ] && why=$("$WH" stopped "$LX" "$LY" </dev/null 2>/dev/null) || return 0
  emit - - STOPPED "$why"
  echo "MATRIX $SKIN$TAG: STOPPED ($why)"; exit 3
}
# poll <tenths> <command…>: run the command every 0.1 s until it succeeds, for at most that long.
# Every wait below is one of these, so a window that settles at once costs nothing.
poll() { local n=$1; shift; until "$@"; do [ $((n--)) -gt 0 ] || return 1; sleep 0.1; done; }
ids() { "$WH" windows --pid "$PID" </dev/null 2>/dev/null | awk '{print $1}' | sort; }
row() { "$WH" windows --pid "$PID" </dev/null 2>/dev/null | awk -F'\t' -v id="$1" '$1==id{print $3, $4, $5, $6}'; }
title() { "$WH" windows --pid "$PID" </dev/null 2>/dev/null | awk -F'\t' -v id="$1" '$1==id{print $8}'; }
raise() { check_stop; "$WH" move 100 100 >/dev/null 2>&1 </dev/null; LX=100; LY=100; "$WH" raise "$PID" >/dev/null 2>&1 </dev/null; }
# Every window but main, through the app's MCP server (settings that share the menu are untouched).
# A failed cleanup stops this skin: later toggles would read windows that were never closed as NO-WINDOW.
closeaux() {
  if ! ( . "$R/skills/app-control/scripts/lib/mcp.sh"; mcp_windows_off ) >/dev/null 2>&1 </dev/null; then
    emit - close close-failed "mcp_windows_off failed; the matrix stopped here"
    echo "MATRIX $SKIN$TAG: could not close the auxiliary windows; stopped"; exit 1
  fi
  [ -z "${BASE:-}" ] || poll 10 at_base
}
at_base() { [ "$(ids)" = "$BASE" ]; }
# tidy: closeaux, unless the last close left exactly the baseline (CLOSED, nothing else open).
tidy() { [ "${CLOSE_RESULT:-}" = CLOSED ] && at_base || closeaux; }
# checked <name>: 1 if the Windows-menu item is ticked, else 0. The MCP `windows` list reads the
# menu's own state in ~0.1 s; `menu.applescript windowitems` takes ~1 s.
checked() {
  ( . "$R/skills/app-control/scripts/lib/mcp.sh"; mcp windows '{"limit":50}' ) 2>/dev/null </dev/null \
    | awk -v n="$1" '{ t=$0; sub(/^#[0-9]+ /, "", t); if (t == "✓ " n) { print 1; f=1; exit } if (t == n) { print 0; f=1; exit } } END { if (!f) print "?" }'
}
# The title (track and skin text) goes in as argv, never into the script's source.
ax_minimized() {
  osascript - "$PID" "$1" "$2" 2>/dev/null </dev/null <<'OSA'
on run argv
  set p to (item 1 of argv) as integer
  set t to item 2 of argv
  tell application "System Events" to tell (first process whose unix id is p)
    if (item 3 of argv) is "get" then return (value of attribute "AXMinimized" of (every window whose name is t)) as text
    set value of attribute "AXMinimized" of (every window whose name is t) to false
  end tell
end run
OSA
}
minimized() { ax_minimized "$1" get | grep -q true; }
unminimize() { ax_minimized "$1" set >/dev/null; sleep 1; }

new_window() { [ -n "$(comm -13 <(echo "$before") <(ids))" ]; }
# open <menu index> <name>: toggles the item on, parks the new window at 200,200, echoes its id
open() {
  local before new; before=$(ids)
  osascript "$MENU" toggle "$PID" "$1" "$2" >/dev/null 2>&1 </dev/null
  poll 20 new_window
  new=$(comm -13 <(echo "$before") <(ids) | head -1)
  [ -n "$new" ] && "$WH" park "$PID" "$(title "$new")" 200 200 >/dev/null 2>&1 </dev/null
  echo "$new"
}

# drawn <id> <x,y>…: the window-relative points where the window paints opaque art (alpha >= 250),
# in the order given. A clear pixel passes the click to whatever is under it (Clock V2.76's 597x1024
# window is a dial in a clear rect), and a faint one (a shadow margin, an anti-aliased rim) looks
# like the desktop to whoever is watching. No point when the capture fails: nothing is
# pressed on a window this cannot see. The file name must not start with a dot: `screencapture`
# refuses to write one, and before 2026-12-17 every capture here failed that way and every point
# was clicked.
drawn() {
  local id=$1; shift
  "$WH" capture "$id" "$SHOTS/drawn.png" --pid "$PID" >/dev/null 2>&1 </dev/null \
    || { emit - - capture-failed "window $id: no capture, so nothing pressed"; return; }
  python3 -I - "$SHOTS/drawn.png" "$(row "$id" | awk '{print $3}')" "$@" <<'EOF'
import sys
from PIL import Image
image = Image.open(sys.argv[1]).convert("RGBA"); scale = image.width / float(sys.argv[2])
for point in sys.argv[3:]:
    x, y = (int(int(v) * scale) for v in point.split(","))
    if 0 <= x < image.width and 0 <= y < image.height and image.getpixel((x, y))[3] >= 250:
        print(point)
EOF
}

moved() { [ "$(row "$1")" != "$2" ]; }   # moved <id> <"x y w h">: the frame is not that one
# settled <id>: wait until the frame holds still for 0.1 s, at most 1.5 s. A closing window shrinks
# and fades before it goes (an AIMP-hosted Playlist: 488x333 -> 482x329), and a frame read
# mid-animation reads as a click that resized the window.
settled() { local a b i; a=$(row "$1"); for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do sleep 0.1; b=$(row "$1"); [ "$a" = "$b" ] && return; a=$b; done; }
# stretch <id> <name>
stretch() {
  local id=$1 name=$2 X Y W H X2 Y2 W2 H2 PX PY DX DY V
  for STEP in br bottom right left top; do
    raise; read -r X Y W H < <(row "$id"); [ -n "${X:-}" ] || { emit "$name" "drag-$STEP" LOST; return; }
    case $STEP in
      br)     PX=$((X+W-3)); PY=$((Y+H-3)); DX=40;  DY=40 ;;
      bottom) PX=$((X+W/2)); PY=$((Y+H-3)); DX=0;   DY=40 ;;
      right)  PX=$((X+W-2)); PY=$((Y+H/2)); DX=40;  DY=0 ;;
      left)   PX=$((X+3));   PY=$((Y+H/2)); DX=-40; DY=0 ;;
      top)    PX=$((X+W/2)); PY=$((Y+1));   DX=0;   DY=-40 ;;
    esac
    [ -n "$(drawn "$id" "$((PX-X)),$((PY-Y))")" ] \
      || { emit "$name" "drag-$STEP" transparent "grab point $PX $PY is not opaque; not dragged"; continue; }
    press "$name" "drag-$STEP" drag $PX $PY $((PX+DX/2)) $((PY+DY/2)) $((PX+DX)) $((PY+DY))
    poll 6 moved "$id" "$X $Y $W $H" && settled "$id"
    alive || { emit "$name" "drag-$STEP" APP-EXITED; return; }
    read -r X2 Y2 W2 H2 < <(row "$id")
    if [ -z "${X2:-}" ]; then V=GONE
    elif [ "$W2 $H2" != "$W $H" ]; then V=resize
    elif [ "$X2 $Y2" != "$X $Y" ]; then V=move
    else V=none; fi
    emit "$name" "drag-$STEP" "$V" "$X $Y $W $H -> ${X2:-} ${Y2:-} ${W2:-} ${H2:-}"
    [ "$V" = GONE ] && return
  done
}

# gone <id> <name> <menu name or -> <step> <title> <where>: verdict on a window no longer on screen.
# Returns 1 for a minimize (undone, so the search goes on); otherwise emits the verdict.
gone() {
  local c
  if minimized "$5"; then emit "$2" "$4-miss" minimized "$6 (undone)"; unminimize "$5"; return 1; fi
  c=n/a; [ "$3" = - ] || c=$(checked "$3")
  if [ "$c" = 1 ]; then emit "$2" "$4" HIDDEN-BUT-CHECKED "off screen $6 but menu still checked"; return 0; fi
  emit "$2" "$4" CLOSED "$6; off screen, not minimized, menu checked=$c"; CLOSE_RESULT=CLOSED
}

# close_search <id> <name> <menu name, or - for the main window> <step>
close_search() {
  local id=$1 name=$2 mname=$3 step=$4 t X Y W H X2 Y2 W2 H2 DX DY P n=0 points
  CLOSE_RESULT=
  t=$(title "$id")
  raise; read -r X Y W H < <(row "$id")
  # The grid, nearest the usual close button (12 pt in, 10 pt down) first, capped at CLOSE_CLICKS.
  points=$(for DY in 6 10 14 20 26 32 40; do for DX in 6 9 12 16 20 26; do
    echo "$(( (DX-12)*(DX-12) + (DY-10)*(DY-10) )) $((W-DX)),$DY"; done; done | sort -n | cut -d' ' -f2)
  for P in $([ -n "${X:-}" ] && drawn "$id" $points); do
    [ "$n" -lt "$CLOSE_CLICKS" ] || break
    DX=$((W-${P%,*})); DY=${P#*,}
    raise; read -r X Y W H < <(row "$id")
    if [ -z "${X:-}" ]; then gone "$id" "$name" "$mname" "$step" "$t" "after the last press" && return; continue; fi
    press "$name" "$step" click $((X+W-DX)) $((Y+DY)) && n=$((n+1))
    poll 10 moved "$id" "$X $Y $W $H" && settled "$id"
    alive || { emit "$name" "$step" CLOSED "app quit at -$DX,+$DY"; return; }
    read -r X2 Y2 W2 H2 < <(row "$id")
    if [ -z "${X2:-}" ]; then gone "$id" "$name" "$mname" "$step" "$t" "at -$DX,+$DY" && return; continue; fi
    if [ "$W2 $H2" != "$W $H" ]; then  # shade or maximize: the same click toggles it back
      emit "$name" "$step-miss" "size $W $H -> $W2 $H2" "at -$DX,+$DY (undone)"
      press "$name" "$step-undo" click $((X2+W2-DX)) $((Y2+DY)) && n=$((n+1))
      poll 10 moved "$id" "$X2 $Y2 $W2 $H2" && settled "$id"
    fi
  done
  "$WH" capture "$id" "$SHOTS/noclose-$SAFE-${name// /_}-$step.png" --pid "$PID" >/dev/null 2>&1 </dev/null
  emit "$name" "$step" NOT-CLOSED "no opaque corner point closed it in $n presses; see noclose-$SAFE-${name// /_}-$step.png"
}

raise; closeaux; sleep 1; BASE=$(ids)
# WINDOWS="Playlist Editor,Equalizer" runs only those Windows-menu items (Main for the main window).
wanted() { [ -z "${WINDOWS:-}" ] || case ",$WINDOWS," in *",$1,"*) ;; *) return 1 ;; esac; }
while IFS='|' read -r IDX NAME EN _; do
  [ "$EN" = 1 ] && wanted "$NAME" || continue
  alive || { emit "$NAME" open APP-EXITED; break; }
  NEW=$(open "$IDX" "$NAME")
  [ -n "$NEW" ] || { emit "$NAME" open NO-WINDOW "menu checked=$(checked "$NAME")"; closeaux; continue; }
  emit "$NAME" open OPENED "$(row "$NEW")"
  close_search "$NEW" "$NAME" "$NAME" close
  alive || break
  tidy
  NEW=$(open "$IDX" "$NAME")
  [ -n "$NEW" ] || { emit "$NAME" reopen NO-WINDOW "menu checked=$(checked "$NAME")"; closeaux; continue; }
  emit "$NAME" reopen OPENED "$(row "$NEW")"
  stretch "$NEW" "$NAME"
  [ -n "$(row "$NEW")" ] && close_search "$NEW" "$NAME" "$NAME" close-stretched
  alive && tidy
done < <(osascript "$MENU" windowitems "$PID" 2>/dev/null </dev/null)

if alive && wanted Main; then
  MAIN=$("$WH" windows --pid "$PID" </dev/null | awk -F'\t' 'NR==1{print $1}')
  if [ -n "$MAIN" ]; then
    "$WH" park "$PID" "$(title "$MAIN")" 200 200 >/dev/null 2>&1 </dev/null; sleep 0.5
    emit Main open OPENED "$(row "$MAIN")"
    stretch "$MAIN" Main
    [ -n "$(row "$MAIN")" ] && alive && close_search "$MAIN" Main - close-stretched
  fi
fi
alive && kill "$PID"

awk -F'\t' -v s="$SKIN$TAG" '$1==s && $3 ~ /^close(-stretched)?$/ { n[$4]++ }
  END { printf "MATRIX %s: %d closed, %d not-closed, %d hidden-but-checked\n", s, n["CLOSED"], n["NOT-CLOSED"], n["HIDDEN-BUT-CHECKED"] }' "$OUT"
