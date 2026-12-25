#!/bin/zsh
# cube_looks.sh <pid> <out-dir> [log] [secs] — walks every installed cPro skin through the cPro-Cube, six at a time:
# puts a skin on each face from Skins ▸ cPro-Cube ▸ Face N, waits for it to load, then records the cube turning
# through all six faces (sckrec.swift, alpha ProRes) to <out-dir>/setNN.mov; <out-dir>/sets.txt lists each set's skins.
# MAX=<n> stops after n sets; SCALE (default 1) is the capture scale, 2 for retina. Hides the Viz Cube and shows the cube first. Drives only the debug build named by <pid>, by Accessibility and keys.
cd "${0:A:h}/../.."
PID=$1 OUT=$2 LOG=${3:-/tmp/np.log} SECS=${4:-12}
WH=skills/app-control/scripts/winhelper
REC=${SCKREC:-$OUT/.sckrec}
mkdir -p $OUT
[ -x $REC ] || swiftc -O marketing/tools/sckrec.swift -o $REC 2>/dev/null || { echo "sckrec build failed"; exit 1; }

ax() {  # ax <applescript body using `m`, the cPro-Cube menu, and argv> [args…]
  local body=$1; shift
  osascript - $PID "$@" <<EOF
on run argv
  tell application "System Events" to tell (first process whose unix id is (item 1 of argv as integer))
    set m to menu 1 of menu item "cPro-Cube" of menu 1 of menu bar item "Skins" of menu bar 1
    $body
  end tell
end run
EOF
}
winitem() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to click menu item \"$1\" of menu 1 of menu bar item \"Windows\" of menu bar 1" >/dev/null; }
wid() { $WH windows --pid $PID | awk -F'\t' -v t="$1" 'index($8, t) {print $1; exit}'; }

[ -n "$(wid 'Viz Cube')" ] && { winitem "Viz Cube"; sleep 1; }
[ -n "$(wid 'cPro-Cube')" ] || { winitem "Main Window"; sleep 2; }
[ -n "$(wid 'cPro-Cube')" ] || { echo "no cPro-Cube window"; exit 1; }

skins=("${(@f)$(ax 'set out to ""
    set names to name of every menu item of menu 1 of menu item 1 of m
    repeat with k from 1 to count of names
      set s to item k of names
      if s is not missing value then set out to out & s & linefeed
    end repeat
    return out')}")
skins=(${skins:#})
echo "${#skins} skins"
: > $OUT/sets.txt

n=0
for ((i = 1; i <= ${#skins}; i += 6)); do
  (( ${MAX:-0} && n >= MAX )) && break
  n=$((n + 1)); set=()
  for ((f = 0; f < 6; f++)); do set+=("${skins[$(( (i + f - 1) % ${#skins} + 1 ))]}"); done
  for ((f = 1; f <= 6; f++)); do
    s=${set[$f]}; before=$(grep -c -F "surfaces [$s.wal]" $LOG)
    [[ "$(ax 'return name of menu item (item 2 of argv as integer) of m' $f)" == "Face $f: $s" ]] && continue
    ax 'click menu item (item 3 of argv) of menu 1 of menu item (item 2 of argv as integer) of m' $f "$s" >/dev/null \
      || echo "set $n face $f: menu click failed for $s"
    for ((t = 0; t < 40; t++)); do (( $(grep -c -F "surfaces [$s.wal]" $LOG) > before )) && break; sleep 0.5; done
    (( t == 40 )) && echo "set $n face $f: no load line for $s (it may already have been on that face)"
  done
  sleep 2
  printf 'set%02d %s\n' $n "${(j:, :)set}" >> $OUT/sets.txt
  W=$(wid 'cPro-Cube')
  $REC $W $SECS $(printf '%s/set%02d.mov' $OUT $n) 50 ${SCALE:-1} & R=$!
  sleep 1.5; for k in 124 124 124 126 125 125 126; do $WH key $PID $k command >/dev/null; sleep 1.5; done
  wait $R
done
echo "done: $n sets in $OUT"
