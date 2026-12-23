#!/bin/bash
# Each AIMP skin's main window in real AIMP 5.40 (the oracle, under Wine) beside NullPlayer's, both
# playing the same track for the same time, with a difference sheet.
#
# usage: aimp_visual_pair.sh <outdir> <skin file>...   file names as in NullPlayer's AIMPSkins folder
#
# Per skin: <outdir>/aimp/<skin>_<n>.png (every AIMP window), <outdir>/np/<skin>.png (NullPlayer's
# main window as launched: other windows are left alone, since a skin may draw its playlist inside the
# main window and hiding Playlist Editor blanks it), <outdir>/<skin>.png (AIMP | NullPlayer |
# difference, from aimp_visual_diff.py) and a row in <outdir>/results.tsv:
#   skin  format  status  size match  differing %  difference bbox
# aimp_visual_diff.py picks AIMP's main window (the one captioned with the track), crops it out of
# its capture and masks other AIMP windows lying over it. AIMP_PLAY (default: the first music test
# file; never a tone, which does not drive the visualizations, harness.md) is the track; both sides
# play it for SETTLE seconds (default 10) before the capture. Quits both players at the end. Needs
# ffprobe (the track's tags give AIMP's caption).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$HERE")
ORACLE=${AIMP_ORACLE:-"$HOME/Library/Application Support/NullPlayer/AIMPOracle"}
OAPP="$ORACLE/prefix/drive_c/AIMP"
SKINS="$HOME/Library/Application Support/NullPlayer/AIMPSkins"
WH="$REPO/skills/app-control/scripts/winhelper"
SETTLE=${SETTLE:-10}
TRACK=${AIMP_PLAY:-"$("$REPO/scripts/testdata.sh" path music)/01-hackbeat.mp3"}
[ $# -ge 2 ] || { sed -n '2,16p' "$0"; exit 2; }
[ -f "$TRACK" ] || { echo "no track $TRACK" >&2; exit 1; }
command -v ffprobe >/dev/null || { echo "needs ffprobe (brew install ffmpeg)" >&2; exit 1; }
# Wine's screen is the main display, in points: a window reaching past it is clipped in its capture.
SCREEN=$(swift -e 'import AppKit; let f = NSScreen.screens[0].frame; print("\(Int(f.width))x\(Int(f.height))")')
[[ $SCREEN =~ ^[0-9]+x[0-9]+$ ]] || { echo "could not read the screen size: '$SCREEN'" >&2; exit 1; }
out=$1; shift
PID=""  # only the process of the current NullPlayer launch, never one inherited from the caller
trap '[ -n "$PID" ] && kill "$PID" 2>/dev/null' EXIT  # the last skin's NullPlayer, however the run ends
mkdir -p "$out/aimp" "$out/np" "$ORACLE/sources" || exit 1
[ -f "$out/results.tsv" ] || printf 'skin\tformat\tstatus\tsize\tdiffering\tbbox\n' > "$out/results.tsv"
BAD=0   # rows that are not ok: the run exits non-zero for them
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${4:-}" "${5:-}" "${6:-}" >> "$out/results.tsv"; echo "$1: $3 ${4:-} ${5:-}"; [ "$3" = ok ] || BAD=$((BAD + 1)); }

for file in "$@"; do
  # The last skin's NullPlayer goes first: left open, it plays on beside AIMP's next skin.
  [ -n "$PID" ] && kill "$PID" 2>/dev/null; PID=""
  file=$(basename -- "$file"); base=${file%.*}; ext=${file##*.}
  [ -f "$SKINS/$file" ] || { row "$base" "$ext" no-skin-file; continue; }
  # The oracle's copy of the skin, and AIMP's .acs5 conversion of it, are reused only while the
  # installed file is the one they came from: a re-import replaces the file, and the reference follows.
  sum=$(shasum -a 256 "$SKINS/$file" | cut -d' ' -f1)
  seen="$ORACLE/sources/$file.sha256"
  if [ "$(cat "$seen" 2>/dev/null)" != "$sum" ]; then
    rm -f "$OAPP/Skins/$file" "$OAPP/Profile/Skins/$file" "$OAPP/Profile/Skins/$file.bak" "$OAPP/Profile/Skins/$base.acs5"
  fi
  # The oracle converts an older skin to .acs5 in Profile/Skins on first use.
  if [ -f "$OAPP/Skins/$file" ] || [ -f "$OAPP/Profile/Skins/$file" ]; then name=$file
  elif [ -f "$OAPP/Profile/Skins/$base.acs5" ]; then name=$base.acs5
  else cp "$SKINS/$file" "$OAPP/Skins/" || exit 1; name=$file; fi
  printf '%s\n' "$sum" > "$seen"

  # AIMP first. Its window list is kept beside the captures, for aimp_visual_diff.py and for audit.
  listing="$out/aimp/${name%.*}.txt"
  AIMP_PLAY="$TRACK" AIMP_SETTLE="$SETTLE" "$HERE/aimp_oracle.sh" "$out/aimp" "$name" > "$listing" 2>&1; aimp_st=$?
  "$HERE/aimp_oracle.sh" --quit >/dev/null 2>&1
  grep -q " at " "$listing" || { row "$base" "$ext" aimp-no-window; continue; }
  # The oracle exits 1 when any window failed to capture, even with another window listed, and the
  # listing then holds only the rest (a playlist that the main-window crop would take for main).
  [ "$aimp_st" -eq 0 ] || { row "$base" "$ext" aimp-capture-failed; continue; }

  # NullPlayer, on the same skin and track for the same time. The exact installed file is passed, so
  # launch.sh's check of which same-named file loads applies. Its process is recorded even when the
  # launch fails to confirm, so that it is stopped here rather than left running.
  launch=$(NULLPLAYER_PLAY="$TRACK" "$REPO/skills/app-control/scripts/launch.sh" "$SKINS/$file" 2>&1 | tail -1)
  PID=$(sed -n 's/.* pid \([0-9]*\) .*/\1/p' <<< "$launch")
  case "$launch" in "LAUNCH PASS:"*) ;; *) [ -n "$PID" ] && kill "$PID" 2>/dev/null; PID=""; row "$base" "$ext" np-launch-failed; continue ;; esac
  sleep "$SETTLE"
  id=$("$WH" windows --pid "$PID" | awk -F'\t' '$2 == 0 && $8 == "NullPlayer — AIMP" { print $1; exit }')
  [ -n "$id" ] || { row "$base" "$ext" np-no-main; continue; }
  "$WH" capture "$id" "$out/np/$base.png" --pid "$PID" >/dev/null 2>&1 || { row "$base" "$ext" np-capture-failed; continue; }
  res=$(python3 "$HERE/aimp_visual_diff.py" "$out/$base.png" "$listing" "$out/np/$base.png" \
    --track "$TRACK" --screen "$SCREEN" 2>&1); st=$?
  # A failed or unexpected run is a broken measurement, never a result: its output goes in the bbox column.
  if [ "$st" -ne 0 ]; then row "$base" "$ext" diff-error "" "" "$(tr '\t\n' '  ' <<< "$res" | cut -c1-200)"; continue; fi
  read -r status detail <<< "$res"
  measured='^ok (same|[0-9]+x[0-9]+/[0-9]+x[0-9]+) [0-9]+\.[0-9]+% (None|\(.*\))$'
  case "$status" in
    no-main|unaligned|covered|offscreen) row "$base" "$ext" "aimp-$status" "$detail" ;;
    *) if [[ $res =~ $measured ]]; then read -r size share bbox <<< "$detail"; row "$base" "$ext" ok "$size" "$share" "$bbox"
       else row "$base" "$ext" diff-error "" "" "$(tr '\t\n' '  ' <<< "$res" | cut -c1-200)"; fi ;;
  esac
done
"$HERE/aimp_oracle.sh" --quit >/dev/null 2>&1
if [ "$BAD" -gt 0 ]; then echo "$BAD row(s) not ok in $out/results.tsv" >&2; exit 1; fi
exit 0
