#!/bin/bash
# transport-check.sh [skin …]: press each representative skin's OWN Prev, Pause, Play and Next
# buttons (real clicks, not the MCP server) and read the player after each from playback-snapshot.sh.
# Prints `TRANSPORT <skin> <button> PASS|FAIL <state>` per press and exits 1 on any FAIL.
#
# Each skin's points are window-relative and were measured on 2026-12-17 from that family's own
# probe, never a screenshot: Classic `SkinElements.Transport.Positions`; Original and Metal
# `ModernSkinElements` (bottom-left origin, flipped); `.wal` `WINAMP_MODERN_RENDER_PROBE=main/normal`
# (Bento's 500x500 layout sits at the bottom of its 750x750 window); `.wmz` corona's
# `transports_map.bmp` mapping colours under `bgTransports`; Audion `AUDION_RENDER_PROBE`; Sonique
# `SoniqueSkinScene.hit` over the navigator canvas; AIMP `AIMP_RENDER_TARGETS` with
# `AIMP_RENDER_ITEM=AioBody`; Plexamp (2026-12-25) the laid-out scene's key frames (`PlexampSkinStage.lastScene`,
# its wheel's prev/toggle/next; pause and play are one toggle key). A window whose size is not the one measured fails rather than clicking
# a guess: re-measure that skin from its probe and update the row.
R=$(cd "$(dirname "$0")/../../.." && pwd)
WH=$R/skills/app-control/scripts/winhelper; SNAP=$R/skills/app-control/scripts/playback-snapshot.sh
OUT=${OUT:-/tmp/np-qual/transport}; mkdir -p "$OUT"

# skin | window WxH | prev | pause | play | next (points from the window's top-left)
TABLE='aquamp|344x145|34,121|91,121|63,121|149,121
modern:NeonWave|344x145|25,126|95,126|60,126|165,126
metal:Brushed Steel|344x145|25,126|95,126|60,126|165,126
2222-cPro__Bento|750x750|24,719|78,719|51,719|132,719
corona|596x468|341,319|285,319|285,319|366,319
audion:Black Bar|1600x13|37,6|67,6|67,6|82,6
sonique:BlueEyes|359x435|109,273|215,274|144,274|249,273
aimp:soot|817x700|687,670|737,670|737,670|787,670
plexamp:ipod-nano-4th-generation|390x760|94,612|195,713|195,713|296,612'

FAILED=0
st() { "$SNAP" "$1" 2>/dev/null | sed -n 's/^engine state=\([a-z]*\).* index=\([0-9]*\)\/.*/\1 \2/p'; }
check() { # <skin> <button> <ok> <state>
  local r=FAIL; [ "$3" = 1 ] && r=PASS || FAILED=1; echo "TRANSPORT $1 $2 $r $4"; }

echo "$TABLE" | while IFS='|' read -r SKIN SIZE PREV PAUSE PLAY NEXT; do
  [ $# -gt 0 ] && ! printf '%s\n' "$@" | grep -qxF "$SKIN" && continue
  LOG=$OUT/$(echo "$SKIN" | tr -c 'a-zA-Z0-9\n' _).log
  L=$("$R/skills/app-control/scripts/launch.sh" "$SKIN" --log "$LOG" 2>&1 </dev/null | tail -1)
  PID=$(echo "$L" | sed -n 's/.*pid \([0-9]*\).*/\1/p')
  [ -n "$PID" ] || { echo "TRANSPORT $SKIN launch FAIL $L"; FAILED=1; continue; }
  sleep 2
  read -r _ _ X Y W H _ < <("$WH" windows --pid "$PID" | awk -F'\t' 'index($8, "NullPlayer") == 1 && $2 == 0' | head -1)
  [ "${W}x$H" = "$SIZE" ] || { echo "TRANSPORT $SKIN window FAIL ${W}x$H, measured at $SIZE: re-measure"; FAILED=1; continue; }
  "$WH" raise "$PID" >/dev/null; "$WH" click $((X + W / 2)) $((Y + 3)) >/dev/null; sleep 0.5   # activates
  press() { "$WH" click $((X + ${1%,*})) $((Y + ${1#*,})) >/dev/null; sleep 1.2; st "$PID"; }
  read -r S0 I0 < <(st "$PID")
  read -r S1 I1 < <(press "$PREV");  [ "$I1" != "$I0" ]; check "$SKIN" prev  $(( ! $? )) "index $I0 -> $I1"
  read -r S2 I2 < <(press "$PAUSE"); [ "$S2" = paused ];  check "$SKIN" pause $(( ! $? )) "$S2"
  read -r S3 I3 < <(press "$PLAY");  [ "$S3" = playing ]; check "$SKIN" play  $(( ! $? )) "$S3"
  read -r S4 I4 < <(press "$NEXT");  [ "$I4" != "$I3" ]; check "$SKIN" next  $(( ! $? )) "index $I3 -> $I4"
done | tee "$OUT/transport.txt"
! grep -q ' FAIL ' "$OUT/transport.txt"
