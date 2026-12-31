#!/bin/bash
# aimp_looks.sh <out-dir> <picks.txt> <track> [start_s] [secs] — records every AIMP skin named in picks.txt (one per line,
# as Skins ▸ AIMP lists it) playing <track>, all over the app's MCP server: plays the track on repeat, then per skin picks
# it (the reply comes once the skin has loaded), waits SETTLE s (default 1) for the meters and reels to run up, seeks to
# start_s (default 0) and sets VOLUME (default 80; a skin can mute on load), and records its deck window alone with its
# alpha (sckrec.swift) to <out-dir>/<skin>.mov. Every clip so starts at the same point of the track: its meters move to
# the promo's audio when that starts there too. Nothing is closed: the recording holds only the deck, so a skin's other windows can stay open
# (AIMP keeps each form's open state per skin). <out-dir>/clips.txt gets "file<TAB>WxH<TAB>late frames" per clip,
# fails.txt what was not recorded; a clip already in <out-dir> is kept, so a re-run takes only the rest.
# A deck wider than MAXW or taller than MAXH points (default: the main screen's visible area) is skipped as too big.
# FPS (default 30, the AIMP clock's rate) is the recording rate. WIDTH (default 400) is the clip's width in pixels: the size a deck is seen at in the video. Drives only the debug build named by NULLPLAYER_PID (default:
# the one NullPlayer running), launched with skills/app-control/scripts/launch.sh aimp:<skin> --no-play. NP_REPO (default:
# this repo) is the checkout whose app-control and MCP helpers to use: the debug build's own.
set -u
OUT=$1 PICKS=$2 TRACK=$3 START=${4:-0} SECS=${5:-4}
SCK="$(cd "$(dirname "$0")" && pwd)/sckrec.swift"
cd "${NP_REPO:-$(dirname "$0")/../..}"
PID="${NULLPLAYER_PID:-$(pgrep -x NullPlayer | head -1)}"
[ -n "$PID" ] || { echo "NullPlayer is not running"; exit 1; }
. skills/app-control/scripts/lib/mcp.sh
skills/app-control/scripts/build.sh >/dev/null
WH=skills/app-control/scripts/winhelper
REC=${SCKREC:-$OUT/.sckrec}
read -r _ _ SW SH _ < <($WH screens | head -1)
MAXW=${MAXW:-$SW} MAXH=${MAXH:-$SH}
mkdir -p "$OUT"
[ -x "$REC" ] || swiftc -O "$SCK" -o "$REC" 2>/dev/null || { echo "sckrec build failed"; exit 1; }

mcp play "$(mcp_arg query "$TRACK")" >/dev/null && mcp set_playback '{"repeat":true}' >/dev/null || { echo "could not play $TRACK"; exit 1; }

# The AIMP rows read once (ref, family, skin): re-reading 800 rows a page at a time costs 3.5 s a skin.
ROWS=$(mcp_rows skin AIMP | mcp_skin_items '^$') || { echo "could not read Skins ▸ AIMP"; exit 1; }

fail() { echo "$2 $1"; printf '%s\t%s\n' "$1" "$2" >> "$OUT/fails.txt"; }
while IFS= read -r skin; do
  [ -z "$skin" ] && continue
  f="$OUT/$(printf '%s' "$skin" | sed 's/[^A-Za-z0-9._-]\{1,\}/_/g').mov"
  [ -s "$f" ] && { echo "have $skin"; continue; }
  pgrep -x NullPlayer >/dev/null || { fail "$skin" app-dead; break; }
  # A skin that never loads would hold the pick for MCP's full 60-90 s: give up after PICKWAIT s (default 10).
  ref=$(printf '%s\n' "$ROWS" | awk -F'\t' -v l="$skin" '$3 == l { print $1; exit }')
  [ -n "$ref" ] || { fail "$skin" no-row; continue; }
  mcp skin "$(mcp_arg name "$ref")" >/dev/null 2>&1 & p=$!
  for _ in $(seq $((${PICKWAIT:-10} * 2))); do kill -0 $p 2>/dev/null || break; sleep 0.5; done
  if kill -0 $p 2>/dev/null; then pkill -P $p; kill $p 2>/dev/null; wait $p 2>/dev/null; fail "$skin" no-load; continue; fi
  wait $p || { fail "$skin" pick-fail; continue; }
  sleep "${SETTLE:-1}"
  mcp set_playback "{\"position\":$START,\"volume\":${VOLUME:-80}}" >/dev/null || { fail "$skin" seek-fail; continue; }
  read -r id w h < <($WH windows --pid "$PID" | awk -F'\t' '$2==0 && $8=="NullPlayer — AIMP" {print $1, $5, $6; exit}')
  [ -n "${id:-}" ] || { fail "$skin" no-deck; continue; }
  [ "$w" -le "$MAXW" ] && [ "$h" -le "$MAXH" ] || { fail "$skin" "too-big ${w}x${h}"; continue; }
  r=$("$REC" "$id" "$SECS" "$f" "${FPS:-30}" "$(awk -v W="${WIDTH:-400}" -v w="$w" 'BEGIN { print W / w }')") || { rm -f "$f"; fail "$skin" rec-fail; continue; }
  row=$(printf '%s' "$r" | sed -E 's/.* ([0-9]+x[0-9]+) [0-9]+ frames, ([0-9]+) late.*/\1\t\2/')
  printf '%s\t%s\n' "$(basename "$f")" "$row" >> "$OUT/clips.txt"
  echo "ok   $skin $row"
done < "$PICKS"
echo "done: $(wc -l < "$OUT/clips.txt" | tr -d ' ') clips in $OUT, fails in fails.txt"
