#!/bin/bash
# The live UI flow of skills/merge-qualification § 3 on one skin, measured, one row per step:
#
#   ui-flow.sh <skin> <outdir> [--switch-to <skin>]     # the flow; a family switch last
#   ui-flow.sh --restore <outdir>                       # quit with Save State on, relaunch, compare
#
# <skin> is anything launch.sh takes. Rows go to <outdir>/steps.tsv and stdout:
#   STEP <id> <name> PASS|FAIL|INFO <evidence>
# State is read from the app (playback-snapshot.sh, the MCP server, `winhelper windows`, captures and
# the LIBRARY ROWS trace), never judged by eye. It plays music aloud and takes the mouse for the
# library double-click, so it first waits for the Mac to be idle, and stops if the user takes the
# mouse. Exit 1 if any step failed, 3 if it gave way to the user: that run proves nothing.
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
APP=${QUAL_APP_TREE:-$R}   # the tree whose debug build is tested; a baseline worktree replays a step on origin/main
WH=$R/skills/app-control/scripts/winhelper; SNAP=$R/skills/app-control/scripts/playback-snapshot.sh
[ -x "$WH" ] || "$R/skills/app-control/scripts/build.sh" >/dev/null
MODE=flow; SWITCH=
if [ "${1:-}" = --restore ]; then MODE=restore; OUT=${2:?outdir}; else
  SKIN=${1:?skin}; OUT=${2:?outdir}; [ "${3:-}" = --switch-to ] && SWITCH=${4:?skin}; fi
mkdir -p "$OUT"; LOG=$OUT/app.log; FAILED=0
step() { printf 'STEP\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" | tee -a "$OUT/steps.tsv"; [ "$3" = FAIL ] && FAILED=1; return 0; }
snap() { "$SNAP" "$PID" 2>/dev/null; }
engine() { snap | sed -n 's/^engine state=//p' | head -1; }      # "<state> track='…' index=i/n time=t"
val() { sed -n "s/.*$1=\([^ ]*\).*/\1/p" | head -1; }
rows() { "$WH" windows --pid "$PID" 2>/dev/null; }
byid() { rows | awk -F'\t' -v id="$1" '$1==id {print $3, $4, $5, $6}'; }   # x y w h of one window
ids() { rows | cut -f1 | sort; }
mark() { wc -l < "$LOG" | tr -d ' '; }
show() { mcp window "$(python3 -c 'import json,sys; print(json.dumps({"name":sys.argv[1],"show":sys.argv[2]=="1"}))' "$1" "$2")" >/dev/null 2>&1; }
. "$R/skills/app-control/scripts/lib/mcp.sh"
yield() { step 0 user INFO "$1; the run is incomplete"; exit 3; }
# mouse <verb> <x> <y> …: winhelper's, unless the pointer has left the last point this script put it at
mouse() {
  local why; why=$("$WH" stopped $AT) && yield "$why"
  "$WH" "$@" >/dev/null && AT="${*: -2}"   # a refused click leaves the pointer where it was
}
for i in $(seq 13); do   # nobody at the Mac for 15 s, waiting 2 minutes at most
  IDLE=$(ioreg -c IOHIDSystem -d 4 | awk '/"HIDIdleTime"/ {printf "%d", $NF / 1e9; exit}')
  [ "${IDLE:-0}" -ge 15 ] && break; [ "$i" = 13 ] && yield "the Mac is in use"; sleep 10
done
# Where the pointer rests now: asked about a point it can't be at, winhelper names the one it is at.
AT=$("$WH" stopped -9999 -9999) || { step 0 winhelper FAIL "it does not run: $WH"; exit 1; }
case "$AT" in *"moved to "*) AT=${AT##*moved to }; AT=${AT/,/ } ;; *) yield "$AT" ;; esac

if [ "$MODE" = restore ]; then
  # Quit through the app's own Quit (⌘Q to the pid) with Save State on, relaunch, compare.
  "$APP/scripts/kill_build_run.sh" --debug --log "$LOG" -- -rememberStateEnabled YES >/dev/null 2>&1 </dev/null
  sleep 12; PID=$(pgrep -nf '/\.build/.*/NullPlayer( |$)')
  [ -n "$PID" ] || { step 12 restore FAIL "no app after launch"; exit 1; }
  S0=$(mcp_current 2>/dev/null | tr '\t' ' ')
  show Equalizer 1; sleep 1.5
  rows | cut -f3-8 | sort > "$OUT/before.tsv"
  "$WH" raise "$PID" >/dev/null; "$WH" key "$PID" 12 command >/dev/null
  for i in $(seq 50); do kill -0 "$PID" 2>/dev/null || break; sleep 0.2; done
  kill -0 "$PID" 2>/dev/null && { step 12 restore FAIL "⌘Q did not quit the app"; exit 1; }
  "$APP/scripts/kill_build_run.sh" --debug --log "$LOG.2" -- -rememberStateEnabled YES >/dev/null 2>&1 </dev/null
  sleep 12; PID=$(pgrep -nf '/\.build/.*/NullPlayer( |$)')
  S1=$(mcp_current 2>/dev/null | tr '\t' ' ')
  rows | cut -f3-8 | sort > "$OUT/after.tsv"
  if [ "$S0" = "$S1" ] && diff -q "$OUT/before.tsv" "$OUT/after.tsv" >/dev/null; then
    step 12 restore PASS "skin '$S1' and $(wc -l < "$OUT/after.tsv" | tr -d ' ') window frames identical after ⌘Q and relaunch"
  else step 12 restore FAIL "skin '$S0' -> '$S1'; frames: $(diff "$OUT/before.tsv" "$OUT/after.tsv" | grep '^[<>]' | tr '\t\n' ' ')"; fi
  exit $FAILED
fi

# 1 launch, with the library row trace on
L=$(LIBRARY_ROW_TRACE=1 "$APP/skills/app-control/scripts/launch.sh" "$SKIN" --log "$LOG" 2>&1 | tail -1)
case "$L" in LAUNCH\ PASS*) step 1 launch PASS "$L" ;; *) step 1 launch FAIL "$L"; exit 1 ;; esac
PID=$(echo "$L" | sed -n 's/.*pid \([0-9]*\).*/\1/p'); sleep 6
# The main window: what is left once every other window is hidden (the listing is front to back).
mcp_windows_off >/dev/null 2>&1; sleep 1; MAIN=$(rows | awk -F'\t' '$2==0 {print $1; exit}')

# 2 playback, read from the engine; sound from the measured mixer level
E=$(engine); [ "${E%% *}" = playing ] && step 2a playing PASS "$E" || step 2a playing FAIL "$E"
mcp transport '{"action":"pause"}' >/dev/null; sleep 1
E=$(engine); [ "${E%% *}" = paused ] && step 2b pause PASS "${E%% *}" || step 2b pause FAIL "$E"
mcp transport '{"action":"play"}' >/dev/null; sleep 1
T0=$(engine | val time); mcp set_playback '{"position":"+30"}' >/dev/null; sleep 1.5; T1=$(engine | val time)
python3 -c "import sys; sys.exit(0 if float(sys.argv[2])-float(sys.argv[1])>=25 else 1)" "$T0" "$T1" \
  && step 2c seek PASS "time $T0 -> $T1" || step 2c seek FAIL "time $T0 -> $T1"
I0=$(engine | val index); mcp transport '{"action":"next"}' >/dev/null; sleep 1.5
I1=$(engine | val index); mcp transport '{"action":"previous"}' >/dev/null; sleep 1.5; I2=$(engine | val index)
[ "${I1%%/*}" = "$(( ${I0%%/*} + 1 ))" ] && [ "${I2%%/*}" = "${I0%%/*}" ] \
  && step 2d next-prev PASS "index $I0 -> $I1 -> $I2" || step 2d next-prev FAIL "index $I0 -> $I1 -> $I2"
mcp set_playback '{"volume":30}' >/dev/null; sleep 0.5
V=$(snap | sed -n 's/^engine volume=\([^ ]*\).*/\1/p'); mcp set_playback '{"volume":60}' >/dev/null
[ "$V" = 0.30 ] && step 2e volume PASS "volume=$V" || step 2e volume FAIL "volume=$V after setting 30"
sleep 1; LV=$(snap | sed -n 's/^level //p')
python3 -c "import re,sys; m=re.search(r'mainMixerPeak=([0-9.]+)', sys.argv[1]); sys.exit(0 if m and float(m.group(1))>0.001 else 1)" "$LV" \
  && step 2f sound PASS "$LV" || step 2f sound FAIL "$LV"

# 5 docking: open Playlist and Equalizer, drag the main window by its top edge (a real drag: an
# Accessibility move does not carry docked windows), the windows that touch it follow
show "Playlist Editor" 1; show Equalizer 1; sleep 1.5
rows > "$OUT/dock-before.tsv"; read -r MX MY MW MH <<< "$(byid "$MAIN")"
"$WH" raise "$PID" >/dev/null; mouse drag $((MX+MW/2)) $((MY+5)) $((MX+MW/2+30)) $((MY+25)) $((MX+MW/2+60)) $((MY+45)) 2>/dev/null
sleep 1; rows > "$OUT/dock-after.tsv"
python3 -I - "$OUT/dock-before.tsv" "$OUT/dock-after.tsv" "$MAIN" <<'EOF' > "$OUT/dock.txt"
import sys
def load(p): return {r[0]: (r[7], *map(int, r[2:6])) for r in (l.rstrip('\n').split('\t') for l in open(p)) if len(r) > 7 and r[1] == '0'}
b, a = load(sys.argv[1]), load(sys.argv[2]); m = sys.argv[3]; ids = [m] + [i for i in b if i != m]
mt, mx, my, mw, mh = b[m]; dx, dy = a[m][1] - mx, a[m][2] - my
if (dx, dy) == (0, 0): print("INFO", "main did not move from a drag at its top centre (no drag area there)"); sys.exit()
touch = lambda r: (abs(r[2] - (my + mh)) <= 2 or abs(r[2] + r[4] - my) <= 2) and r[1] < mx + mw and r[1] + r[3] > mx \
                  or (abs(r[1] - (mx + mw)) <= 2 or abs(r[1] + r[3] - mx) <= 2) and r[2] < my + mh and r[2] + r[4] > my
docked = [i for i in ids[1:] if touch(b[i])]
bad = [f"{b[i][0]} moved {a[i][1]-b[i][1]},{a[i][2]-b[i][2]}" for i in docked if i in a and (a[i][1]-b[i][1], a[i][2]-b[i][2]) != (dx, dy)]
print(("FAIL" if bad else "PASS") if docked else "INFO", f"main moved {dx},{dy}; docked: {', '.join(b[i][0] for i in docked) or 'none'}" + (f"; {'; '.join(bad)}" if bad else ""))
EOF
read -r V D < "$OUT/dock.txt"; step 5 docking "$V" "$D"
show "Playlist Editor" 0; show Equalizer 0

# 7 library browser, from the LIBRARY ROWS trace: a clicked tab is selected; a double-clicked row plays
M=$(mark); show "Library Browser" 1; sleep 3
LR=$(tail -n +"$M" "$LOG" | grep -o 'LIBRARY ROWS.*' | tail -1)
TAB=$(echo "$LR" | sed -n 's/.*tabs=\[[^|]*|\([^@|]*\)@\([0-9]*\),\([0-9]*\).*/\1 \2 \3/p')   # the second tab
if [ -z "$LR" ]; then step 7a library-tab INFO "no LIBRARY ROWS line: this family's browser has no trace"
elif [ -z "$TAB" ]; then step 7a library-tab INFO "trace has no tabs: $LR"
else
  read -r TN TX TY <<< "$TAB"; M=$(mark); "$WH" raise "$PID" >/dev/null
  mouse click "$TX" "$TY" 2>"$OUT/click.err" || { CR=$(cat "$OUT/click.err"); step 7a library-tab FAIL "tab '$TN' at $TX,$TY not clickable: ${CR##*winhelper: } (screens: $("$WH" screens | cut -f1-4 | tr '\t\n' ' ;'))"; TAB=; }
  sleep 2
  if [ -n "$TAB" ]; then
    if tail -n +"$M" "$LOG" | grep -o 'LIBRARY ROWS.*' | tail -1 | grep -q "|$TN\*@\|\[$TN\*@"; then
      step 7a library-tab PASS "clicked '$TN' at $TX,$TY; the trace shows it selected"
    else step 7a library-tab FAIL "clicked '$TN' at $TX,$TY; the trace does not show it selected"; fi
  fi
fi
ROW=$(tail -n +"$M" "$LOG" | grep 'LIBRARY ROWS' | tail -1 | sed -n 's/.*rows=\[\([^]|]*\).*/\1/p')
if [ -z "$ROW" ]; then step 7b library-row INFO "no list rows on screen ($(echo "$LR" | grep -o 'lens=[a-z]*'))"
else
  XY=${ROW##*@}; X=${XY%%,*}; Y=${XY##*,}; T0=$(engine)
  "$WH" raise "$PID" >/dev/null; mouse dblclick "$X" "$Y" 2>/dev/null; sleep 3; T1=$(engine)
  [ "$(echo "$T0" | val track)" != "$(echo "$T1" | val track)" ] && step 7b library-row PASS "double-click '${ROW%@*}' -> $(echo "$T1" | val track)" \
    || step 7b library-row FAIL "double-click '${ROW%@*}' at $X,$Y; track still $(echo "$T1" | val track)"
fi
show "Library Browser" 0

# 9 visualization moves, EQ preset applies
show "Spectrum Analyzer" 1; sleep 2; VID=$(rows | awk -F'\t' '$8 ~ /Spectrum|Analyzer/ {print $1; exit}')
if [ -n "$VID" ] && "$WH" capture "$VID" "$OUT/vis1.png" --pid "$PID" >/dev/null 2>&1; then
  sleep 3; "$WH" capture "$VID" "$OUT/vis2.png" --pid "$PID" >/dev/null 2>&1
  cmp -s "$OUT/vis1.png" "$OUT/vis2.png" && step 9a visualization FAIL "two captures 3 s apart are identical" || step 9a visualization PASS "captures 3 s apart differ"
else step 9a visualization FAIL "Spectrum Analyzer did not open or could not be captured"; fi
show "Spectrum Analyzer" 0
EQ=$(mcp eq '{"preset":"Rock"}' 2>&1 | head -1); case "$EQ" in ERROR*) step 9b eq FAIL "$EQ" ;; *) step 9b eq PASS "$EQ" ;; esac
mcp eq '{"preset":"Flat"}' >/dev/null 2>&1

# 10 video: a video file opens the video window and plays
VIDEO=$("$R/scripts/testdata.sh" path video-short 2>/dev/null)
B=$(ids); M=$(mark)
mcp play "$(python3 -c 'import json,sys; print(json.dumps({"query":sys.argv[1]}))' "$VIDEO")" >/dev/null 2>&1; sleep 4
NEW=$(comm -13 <(echo "$B") <(ids) | head -1); VW=$([ -n "$NEW" ] && rows | awk -F'\t' -v id="$NEW" '$1==id {print $8" "$5"x"$6}')
tail -n +"$M" "$LOG" | grep -q 'VideoPlayerView: Playing' && VP=1 || VP=0
[ -n "$VW" ] && [ "$VP" = 1 ] && step 10 video PASS "window '$VW' opened, VideoPlayerView: Playing" || step 10 video FAIL "new window '${VW:-none}', VideoPlayerView: Playing logged=$VP"
show "Video Player" 0; mcp transport '{"action":"stop"}' >/dev/null 2>&1; sleep 1
# a video window left open would sit over the main window in step 6b and read as a switch defect
[ -n "$NEW" ] && ids | grep -qx "$NEW" && step 10c video-close FAIL "the Video Player window ($NEW) stayed open after Windows ▸ Video Player off"

# 11 radio
mcp play '{"query":"groove salad"}' > "$OUT/radio.txt" 2>&1; sleep 8
NP=$(mcp now_playing 2>&1 | head -2 | tr '\n' ' ')
echo "$NP" | grep -qi 'groove\|soma' && step 11 radio PASS "$NP" || step 11 radio FAIL "$NP"
MUSIC=$(ls "$("$R/scripts/testdata.sh" path music)"/*.mp3 | head -1)   # back to music, never a relaunch
mcp play "$(python3 -c 'import json,sys; print(json.dumps({"query":sys.argv[1]}))' "$MUSIC")" >/dev/null 2>&1

# 6 family switch with a docked window and the library shown: the deck holds one size, and no
# window sits on top of it
if [ -n "$SWITCH" ]; then
  show "Spectrum Analyzer" 1; show "Library Browser" 1; sleep 2
  C0=$(mcp_current | tr '\t' ' ')
  P=$(mcp skin "$(python3 -c 'import json,sys; print(json.dumps({"name":sys.argv[1]}))' "$SWITCH")" 2>&1 | head -1); sleep 3
  C1=$(mcp_current | tr '\t' ' ')
  # a name the Skins menu doesn't hold changes nothing, and 6a/6b would then pass on the old skin
  case "$P" in ERROR*) SW=0 ;; *) [ "$C1" != "$C0" ] && SW=1 || SW=0 ;; esac
  if [ "$SW" = 0 ]; then
    step 6 switch FAIL "'$SWITCH' did not switch: $P; skin still '$C1' (a menu name, e.g. 'Original › Brushed Steel')"
  else
  # the main window is titled "NullPlayer" or "NullPlayer — <family>"; "NullPlayer Analyzer" and the like are not it
  for i in $(seq 50); do rows | awk -F'\t' '($8 == "NullPlayer" || index($8, "NullPlayer — ") == 1) {print $5"\t"$6; exit}'; sleep 0.1; done | sort | uniq -c > "$OUT/switch-sizes.txt"
  N=$(wc -l < "$OUT/switch-sizes.txt" | tr -d ' ')
  [ "$N" = 1 ] && step 6a switch-size PASS "$P; main $(awk '{print $2"x"$3}' "$OUT/switch-sizes.txt") over 5 s" \
    || step 6a switch-size FAIL "$P; main took $N sizes over 5 s: $(tr '\n\t' '; ' < "$OUT/switch-sizes.txt")"
  # 20 pt of overlap is allowed: an AIMP deck's frame includes its shadow margin (Soot 5 pt,
  # Kenwood KX-800 16 pt), and a window docks at the visible edge inside it (A118). A118 itself
  # was 96 pt.
  O=$(rows | awk -F'\t' '($8 == "NullPlayer" || index($8, "NullPlayer — ") == 1) && !x {x=$3;y=$4;w=$5;h=$6} {r[NR]=$0} END {for (i in r) {split(r[i],f,"\t"); if (!(f[8] == "NullPlayer" || index(f[8], "NullPlayer — ") == 1) && f[2]==0 && f[3]<x+w-20 && f[3]+f[5]>x+20 && f[4]<y+h-20 && f[4]+f[6]>y+20) print f[8]" at "f[3]","f[4]" "f[5]"x"f[6]}}' | tr '\n' ';')
  [ -z "$O" ] && step 6b switch-overlap PASS "no window over the new main window" || step 6b switch-overlap FAIL "over the main window: $O"
  fi
fi
exit $FAILED
