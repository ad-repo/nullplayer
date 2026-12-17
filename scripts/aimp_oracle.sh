#!/bin/bash
# Open skins in real AIMP 5.40 (under Wine) and capture its windows.
#
# usage: aimp_oracle.sh <outdir> <skin file>...   skin file names as in the oracle's Skins folder
#        aimp_oracle.sh --quit
#
# Each skin starts AIMP afresh on that skin, in its first-run state (its Profile/Skins/<skin>.ini
# deleted), and writes <outdir>/<skin>_<n>.png, one per visible AIMP window, window-only (never the
# full screen). It prints a line for every AIMP window; Wine's 1 x 1 placeholders are listed with `-`
# for their number and not captured. A window hiding more than half
# of another (Redly's Skin options over its deck) is moved beside it first, so the one behind is
# captured whole. AIMP is left running on the last skin, for observation by hand.
# AIMP_PLAY=<file> plays that file in every skin (copied into the prefix, passed on AIMP's command
# line), as NULLPLAYER_PLAY does for NullPlayer, so both are captured on the same track.
# AIMP_SETTLE=<seconds> is the wait between the first window and the capture (default 3).
# AIMP_KEEP_STATE=1 keeps the skin's saved state (Profile/Skins/<skin>.ini) instead of starting it
# afresh: a window placed there by hand opens there (a library window over the deck moved aside).
# See skills/aimp-skin-guide/reference/harness.md § The oracle.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/lib/oracle.sh"
ORACLE=${AIMP_ORACLE:-"$HOME/Library/Application Support/NullPlayer/AIMPOracle"}
WINE=${AIMP_WINE:-"$HOME/Applications/Wine Devel.app/Contents/Resources/wine/bin/wine"}
export WINEPREFIX="$ORACLE/prefix" WINEDEBUG=-all
APP="$WINEPREFIX/drive_c/AIMP"
INI="$APP/Profile/AIMP.ini"
PLAY=${AIMP_PLAY:-}; SETTLE=${AIMP_SETTLE:-3}; TRACK=()
WINEWINS="$ORACLE/winewins"

quit() {
  "$(dirname "$WINE")/wineserver" -k 2>/dev/null
  for _ in $(seq 1 100); do pgrep -qf 'C:\\AIMP\\AIMP.exe' || return 0; nap 0.3; done
  echo "AIMP still running 30 s after wineserver -k; quit it by hand" >&2; return 1
}

[ -x "$WINE" ] || { echo "no Wine at $WINE (see reference/harness.md § The oracle)" >&2; exit 1; }
[ -f "$APP/AIMP.exe" ] || { echo "no AIMP install in $WINEPREFIX" >&2; exit 1; }
if [ "${1:-}" = --quit ]; then quit || exit 1; exit 0; fi
[ $# -ge 2 ] || { echo "usage: $0 <outdir> <skin file>... | --quit" >&2; exit 2; }
[ -f "$INI" ] || { echo "no $INI: run AIMP once and quit it from its close button" >&2; exit 1; }
# Rebuilt when the lister's source is newer, so a binary from before its pid filter is not used.
[ -x "$WINEWINS" ] && [ "$WINEWINS" -nt "$HERE/sonique_winewins.swift" ] || swiftc -O "$HERE/sonique_winewins.swift" -o "$WINEWINS" || exit 1

# AIMP's windows only: the Wine windows of the AIMP.exe processes (Sonique's, when it is up too, are not AIMP's).
aimp_windows() {
  local pids
  pids=$(pgrep -f 'C:\\AIMP\\AIMP.exe') || return 0
  "$WINEWINS" $pids
}

# A window listed in front of another and hiding more than half of it (the share the pairing calls
# `covered`) is moved beside it, by System Events (Wine follows a window the system moves): right of
# it where the screen has room, else left, else below. A window with no title cannot be named to
# System Events and stays. Wine's capture of a window takes in its related windows wherever they are,
# so moving one does not change what a capture box holds, only what is hidden. With AIMP_PLAY, the
# main window (the track's caption) is never moved off the screen (aimp_uncover.py --track).
uncover() {
  local pid screen sw sh x y title track=()
  pid=$(pgrep -f 'C:\\AIMP\\AIMP.exe' | head -1) || return 0
  [ -n "$PLAY" ] && track=(--track "$PLAY")
  # The main screen's size in points, as Wine lays its windows out: JavaScript for Automation reads
  # NSScreen, so no Swift compile per skin.
  screen=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); const f = $.NSScreen.screens.objectAtIndex(0).frame; [f.size.width, f.size.height].join(" ")' 2>/dev/null) \
    || { echo "could not read the screen size; AIMP windows left where they are" >&2; return 0; }
  read -r sw sh <<<"$screen"
  aimp_windows | python3 -I "$HERE/aimp_uncover.py" "$sw" "$sh" ${track[@]+"${track[@]}"} | while IFS=$'\t' read -r x y title; do
    # The title comes in as an argument, never in the script's text.
    osascript -e 'on run argv' \
      -e 'tell application "System Events" to tell (first process whose unix id is ((item 1 of argv) as integer)) to set position of (first window whose name is (item 4 of argv)) to {(item 2 of argv) as integer, (item 3 of argv) as integer}' \
      -e 'end run' -- "$pid" "$x" "$y" "$title" >/dev/null 2>&1 \
      || echo "could not move AIMP window \"$title\" off the one it covers" >&2
  done
  nap 1
}

# AIMP.ini is UTF-16LE with a BOM and CRLF ends; AIMP reads [Skins] Skin= at startup.
set_skin() {
  local body
  body=$(iconv -f UTF-16 -t UTF-8 "$INI" | SKIN=$1 awk '/^Skin=/ { print "Skin=" ENVIRON["SKIN"] "\r"; next } 1') || return 1
  grep -qxF "Skin=$1"$'\r' <<<"$body" || { echo "no Skin= line in $INI" >&2; return 1; }
  { printf '\xff\xfe'; printf '%s\n' "$body" | iconv -f UTF-8 -t UTF-16LE; } > "$INI.new" && mv "$INI.new" "$INI"
}

out=$1; shift; mkdir -p "$out" || exit 1
if [ -n "$PLAY" ]; then
  [ -f "$PLAY" ] || { echo "AIMP_PLAY: no file $PLAY" >&2; exit 1; }
  dest="$WINEPREFIX/drive_c/test/$(basename "$PLAY")"
  mkdir -p "$WINEPREFIX/drive_c/test" || exit 1
  [ "$PLAY" -ef "$dest" ] || cp -f "$PLAY" "$dest" || exit 1
  TRACK=("C:\\test\\$(basename "$PLAY")")
fi
failed=0
for skin in "$@"; do
  skin=$(basename -- "$skin"); base=${skin%.*}
  # AIMP converts an older skin to .acs5 on first use and moves it into Profile/Skins
  # (the original kept as .bak). A name AIMP can't find would open some other skin, which reads
  # as a real capture.
  [ -f "$APP/Skins/$skin" ] || [ -f "$APP/Profile/Skins/$skin" ] || { echo "$skin not in Skins or Profile/Skins" >&2; failed=1; continue; }
  quit || exit 1
  set_skin "$skin" || exit 1
  [ "${AIMP_KEEP_STATE:-}" = 1 ] || rm -f "$APP/Profile/Skins/$base.ini"
  # The whole job is redirected, not only Wine: the shell running `cd && wine` holds whatever
  # stdout it inherited until AIMP quits, so a caller's `$(aimp_oracle.sh ...)` never returned.
  (cd "$APP" && exec "$WINE" 'C:\AIMP\AIMP.exe' ${TRACK[@]+"${TRACK[@]}"}) </dev/null >/dev/null 2>&1 &
  for _ in $(seq 1 60); do aimp_windows | awk '$4>=100 && $5>=60' | grep -q . && break; nap 1; done
  nap "$SETTLE"  # scripts, animations and the track's first seconds settle
  uncover
  n=0
  while read -r id x y w h title; do
    [ "$w" -ge 2 ] && [ "$h" -ge 2 ] || { echo "$base - $w x $h at $x,$y $title"; continue; }
    # A capture counts only when screencapture wrote it.
    if screencapture -x -o -l "$id" "$out/${base}_$n.png"; then
      echo "$base $n $w x $h at $x,$y $title"; n=$((n + 1))
    else
      echo "$base: screencapture failed for window $id" >&2; failed=1
    fi
  done < <(aimp_windows)
  [ "$n" -gt 0 ] || { echo "$base no window" >&2; failed=1; }
done
exit "$failed"
