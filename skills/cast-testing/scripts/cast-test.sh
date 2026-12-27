#!/bin/bash
# Live CLI casting checks against a real Chromecast and DLNA TV on the LAN: the #645–#647 fixes
# and sidecar subtitles (M58). Opt-in: a Sonos room, and a Plex player such as Caldera or Plexamp (#1268).
# One PASS/FAIL line per check; exits 0 only if every check passed. Usage:
#
#   skills/cast-testing/scripts/cast-test.sh [--chromecast <name>] [--dlna <name>] [--sonos <room>] [--plex <player>]
#
# Defaults to the first Chromecast and the first DLNA TV discovered. Sonos runs only when a room is
# named: it plays a 60 s tone in that room. So does the Plex player: it plays music from the Plex
# server, at the player's own volume. Uses the already-built debug
# binary (build it first: `swift build --build-system native`); never builds, never kills the app.
# Puts video on both TVs: a corrupt file the Chromecast rejects, a 10 s clip on each, and the clip
# twice more on the Chromecast with SRT and VTT subtitles.
set -uo pipefail
cd "$(dirname "$0")/../../.."

BIN=.build/$(uname -m)-apple-macosx/debug/NullPlayer
OUT=tmp/cast-test
CC_NAME=""; DLNA_NAME=""; SONOS_ROOM=""; PLEX_PLAYER=""
while [ $# -gt 0 ]; do
  case "$1" in
    --chromecast) CC_NAME="$2"; shift 2 ;;
    --dlna) DLNA_NAME="$2"; shift 2 ;;
    --sonos) SONOS_ROOM="$2"; shift 2 ;;
    --plex) PLEX_PLAYER="$2"; shift 2 ;;
    *) echo "cast-test.sh: unknown option $1" >&2; exit 2 ;;
  esac
done

FAILS=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }

# run <log> <alarm-seconds> <stdin-script> <cli args...>; sets RC (142 = hung until the alarm).
run() {
  local log="$1" secs="$2" input="$3"; shift 3
  (eval "$input") | perl -e "alarm $secs; exec @ARGV" "$BIN" --cli --no-art --volume 0 "$@" >"$log" 2>&1
  RC=${PIPESTATUS[1]}
  tr '\r' '\n' <"$log" >"$log.txt"
}

# --- preflight -------------------------------------------------------------------------------
[ -x "$BIN" ] || { echo "FAIL  preflight: $BIN missing — swift build --build-system native"; exit 1; }
if lsof -nP -iTCP:8765 -sTCP:LISTEN >/dev/null 2>&1; then
  echo "FAIL  preflight: port 8765 is held (another NullPlayer is casting); stop it and retry"; exit 1
fi
mkdir -p "$OUT"
VIDEO=$(scripts/testdata.sh path video-short)
# 60 s, not audio-short: the CLI plays locally during room discovery (~4 s), so a 5 s clip ends before the first Sonos poll.
AUDIO=$(scripts/testdata.sh path audio-tagged)
[ -f "$VIDEO" ] && [ -f "$AUDIO" ] && scripts/testdata.sh path video-srt >/dev/null 2>&1 \
  && scripts/testdata.sh path video-vtt >/dev/null 2>&1 || { echo "FAIL  preflight: scripts/testdata.sh ensure"; exit 1; }
python3 -c "open('$OUT/corrupt.mp4','wb').write(b'NullPlayer cast-test corrupt media\n'*6000)"
printf 'not video\n' >"$OUT/sample.mpg"

# --- #647: discovery lists the friendly name and the stable id -------------------------------
perl -e 'alarm 30; exec @ARGV' "$BIN" --cli --list-devices --json </dev/null >"$OUT/devices.json" 2>/dev/null
DEVICES_PY=$(cat <<'EOF'
import json, re, shlex, sys
rows = json.load(open(sys.argv[1]))
want_cc, want_dlna, want_plex = sys.argv[2:5]
keys = {"name", "type", "id", "supportsVideo", "address", "port"}
assert all(keys <= r.keys() for r in rows), "row missing a field"
cc = [r for r in rows if r["type"] == "chromecast" and (not want_cc or r["name"] == want_cc)]
dl = [r for r in rows if r["type"] == "dlnaTV" and (not want_dlna or r["name"] == want_dlna)]
cc, dl = (cc[0] if cc else None), (dl[0] if dl else None)
if cc:
    # The service instance name ends in a 32-hex suffix; the TXT `fn` does not.
    assert not re.search(r"-[0-9a-f]{32}$", cc["name"]), "name is the service instance name"
    assert re.fullmatch(r"chromecast:[0-9a-f]{32}", cc["id"]), "id is not chromecast:<TXT id>"
print("CC_ID=" + shlex.quote(cc["id"] if cc else "-"))
print("CC_NAME=" + shlex.quote(cc["name"] if cc else "-"))
print("DLNA_NAME=" + shlex.quote(dl["name"] if dl else "-"))
px = [r for r in rows if r["type"] == "plexPlayer" and r["name"] == want_plex]
print("PLEX_AT=" + shlex.quote("%s:%s" % (px[0]["address"], px[0]["port"]) if px else "-"))
EOF
)
if python3 -c "$DEVICES_PY" "$OUT/devices.json" "$CC_NAME" "$DLNA_NAME" "$PLEX_PLAYER" >"$OUT/devices.env"; then
  . "$OUT/devices.env"
  pass "list-devices: every row has name/type/id/supportsVideo/address/port"
else
  fail "list-devices: see $OUT/devices.json"; CC_ID=-; DLNA_NAME=-; PLEX_AT=-
fi
[ "$CC_ID" != "-" ] && pass "list-devices: Chromecast '$CC_NAME' by its fn, id $CC_ID" \
  || fail "list-devices: no Chromecast discovered"
[ "$DLNA_NAME" != "-" ] || fail "list-devices: no DLNA TV discovered"

# --- #646: .mpg is video (how the CLI ends local playback: skills/cli/scripts/cli-end-test.sh) --
run "$OUT/mpg" 20 ':' --file "$OUT/sample.mpg"
[ "$RC" = 1 ] && grep -q 'requires --cast' "$OUT/mpg.txt" \
  && pass ".mpg routes to video (asks for --cast)" || fail ".mpg routing: rc=$RC, $OUT/mpg.txt"


if [ "$CC_ID" != "-" ]; then
  # --- #645: a rejected load exits 1; #647: --cast resolves by name, id, and bare id ----------
  for target in "$CC_NAME" "$CC_ID" "${CC_ID#chromecast:}"; do
    run "$OUT/reject" 60 'sleep 55' --file "$OUT/corrupt.mp4" --cast "$target"
    if [ "$RC" = 1 ] && grep -q 'could not play this video' "$OUT/reject.txt"; then
      pass "--cast '$target' resolves; the rejected video exits 1 with the receiver's error"
    else
      fail "--cast '$target' + corrupt video: rc=$RC, $OUT/reject.txt"
    fi
  done

  run "$OUT/cc-play" 60 'sleep 55' --file "$VIDEO" --cast "$CC_NAME" --verbose
  [ "$RC" = 0 ] && pass "Chromecast plays the 10 s clip and exits 0 at its end" \
    || fail "Chromecast good cast: rc=$RC, $OUT/cc-play.txt"
  grep -q 'LOAD carries text track' "$OUT/cc-play.txt" \
    && fail "a video with no sidecar sent a text track: $OUT/cc-play.txt" \
    || pass "a video with no sidecar casts with no text track"

  # --- M58: a sidecar .srt (converted) or .vtt rides the LOAD, and the receiver fetches it ------
  # The receiver fetches text tracks with CORS; whether it draws them only the TV shows.
  for fmt in srt vtt; do
    run "$OUT/cc-$fmt" 60 'sleep 55' --file "$(scripts/testdata.sh path video-$fmt)" --cast "$CC_NAME" --verbose
    if [ "$RC" = 0 ] && grep -q 'LOAD carries text track' "$OUT/cc-$fmt.txt" \
       && grep -qE 'allowing cross-origin GET /media/[^ ]*\.vtt' "$OUT/cc-$fmt.txt"; then
      pass "sidecar .$fmt: sent as a text track and fetched by the receiver with CORS"
    else
      fail "sidecar .$fmt: rc=$RC, $OUT/cc-$fmt.txt"
    fi
  done
fi

if [ "$DLNA_NAME" != "-" ]; then
  # --- #645: the 30 s start timeout is Chromecast-only; DLNA runs until q -------------------
  # DLNA reports no status, so whether the TV plays is read from its requests: `video-short` has
  # its moov index at the end, and a renderer that will play it range-requests past byte 0.
  run "$OUT/dlna" 60 'sleep 40; printf q; sleep 15' --file "$VIDEO" --cast "$DLNA_NAME" --cast-type dlna --verbose
  if [ "$RC" = 0 ] && ! grep -q 'did not start playing' "$OUT/dlna.txt"; then
    pass "DLNA cast runs past 30 s and quits on q"
  else
    fail "DLNA cast: rc=$RC, $OUT/dlna.txt"
  fi
  grep -qE 'LocalMediaServer: Serving range [1-9][0-9]*-' "$OUT/dlna.txt" \
    && pass "DLNA TV range-requests the index (it can play the file)" \
    || fail "DLNA TV never range-requested past byte 0 (format not supported?): $OUT/dlna.txt"
fi

if [ -n "$SONOS_ROOM" ]; then
  # --- the DLNA feature headers are answered only on request; a Sonos local-file cast still plays --
  run "$OUT/sonos" 40 'sleep 15; printf q; sleep 10' --file "$AUDIO" --cast "$SONOS_ROOM" --cast-type sonos --verbose
  if [ "$RC" = 0 ] && grep -q 'Sonos poll — state=PLAYING' "$OUT/sonos.txt"; then
    pass "Sonos '$SONOS_ROOM' plays a local file and quits on q"
  else
    fail "Sonos cast: rc=$RC, $OUT/sonos.txt"
  fi
  grep -q 'answering DLNA feature request' "$OUT/sonos.txt" \
    && echo "INFO  Sonos asked for DLNA feature headers (and got them)" \
    || echo "INFO  Sonos did not ask for DLNA feature headers"
fi

if [ -n "$PLEX_PLAYER" ]; then
  # --- #1268: another Plex player is handed the queue and leads; NullPlayer follows --------------
  # Read from the player itself, not from NullPlayer: `<state> <song> <queue> <seconds> <length>`.
  plex_now() {
    curl -s -m 4 "http://$PLEX_AT/player/timeline/poll?wait=0&commandID=1" | python3 -I -c '
import re, sys
line = re.search(r"<Timeline [^>]*type=\"music\"[^>]*", sys.stdin.read())
a = dict(re.findall(r" (\w+)=\"([^\"]*)\"", line.group(0))) if line else {}
print(a.get("state", "none"), a.get("ratingKey", "-"), a.get("playQueueID", "-"),
      int(a.get("time", 0)) // 1000, int(a.get("duration", 0)) // 1000)'
  }
  plex_stop() { curl -s -m 4 --retry 2 "http://$PLEX_AT/player/playback/stop?type=music&commandID=1000" >/dev/null; }
  plex_mark() { echo "$1 $(plex_now)" >>"$OUT/plex.marks"; }
  # The keys for the run below, on stdout: next, seek to the last seconds, let the song end, pause, quit.
  plex_keys() {
    local i state song now queue at length
    for i in $(seq 40); do [ "$(plex_now | cut -d' ' -f1)" = playing ] && break; sleep 0.5; done
    sleep 2; plex_mark started
    printf '>'; sleep 4; plex_mark next
    read -r state song queue at length < <(plex_now)
    # One seek (10 s) at a time: NullPlayer counts the next from where the player answered the last.
    for i in $(seq 60); do
      read -r state now queue at length < <(plex_now)
      [ "$now" = "$song" ] && [ $((length - at)) -gt 18 ] || break
      printf '\033[C'; sleep 0.5
    done
    for i in $(seq 60); do [ "$(plex_now | cut -d' ' -f2)" != "$song" ] && break; sleep 0.5; done
    sleep 3; plex_mark ended
    printf ' '; sleep 2; plex_mark paused
    printf q; sleep 4
  }
  if [ "$PLEX_AT" = "-" ]; then
    fail "list-devices: no Plex player '$PLEX_PLAYER' discovered"
  elif state=$(plex_now | cut -d' ' -f1); [ "$state" != stopped ]; then
    fail "Plex player: '$PLEX_PLAYER' is not stopped but '$state' (none: no answer), maybe someone's; stop it and retry"
  elif IFS=$'\t' read -r PLEX_ARTIST PLEX_ALBUM < <(scripts/testdata.sh plex-album); [ -z "${PLEX_ALBUM:-}" ]; then
    fail "Plex player: no album to play (scripts/testdata.sh plex-album)"
  else
    pass "list-devices: Plex player '$PLEX_PLAYER' at $PLEX_AT"

    # A run that hung or was cut short must not leave music on: the player has the queue and plays on.
    trap plex_stop EXIT; trap 'exit 1' INT TERM HUP
    : >"$OUT/plex.marks"
    run "$OUT/plex" 120 plex_keys --source plex --artist "$PLEX_ARTIST" --album "$PLEX_ALBUM" \
      --cast "$PLEX_PLAYER" --cast-type plex --verbose
    plex_mark quit
    seen="$OUT/plex.marks, $OUT/plex.txt"
    # at <mark> <column>: 2 state, 3 song, 4 queue
    at() { awk -v m="$1" -v c="$2" '$1 == m { print $c }' "$OUT/plex.marks"; }
    [ "$(at started 2)" = playing ] && pass "Plex player plays '$PLEX_ALBUM' by '$PLEX_ARTIST'" \
      || fail "Plex player never played: $seen"
    [ "$(at next 2)" = playing ] && [ "$(at next 3)" != "$(at started 3)" ] \
      && pass "Plex player: Next puts the next song on" || fail "Plex player: Next: $seen"
    [ "$(at ended 2)" = playing ] && [ "$(at ended 3)" != "$(at next 3)" ] && [ "$(at ended 4)" = "$(at next 4)" ] \
      && [ "$(at next 4)" != - ] && pass "Plex player goes on by itself at a song's end, in the queue it was sent" \
      || fail "Plex player at a song's end: $seen"
    # One title per song it was on: the cast's first, the one after Next, the one the player went to.
    [ "$(grep -o 'startCastPlayback from=.* track=.*' "$OUT/plex.txt" | sed 's/.* track=//' | sort -u | wc -l)" -eq 3 ] \
      && pass "NullPlayer follows the player to that song" || fail "NullPlayer did not follow the player: $seen"
    [ "$(at paused 2)" = paused ] && pass "Plex player pauses" || fail "Plex player: pause: $seen"
    [ "$RC" = 0 ] && [ "$(at quit 2)" = stopped ] && pass "quitting on q stops the Plex player and exits 0" \
      || fail "Plex player: quit: rc=$RC, $seen"
    [ "$(at quit 2)" = stopped ] && trap - EXIT INT TERM HUP

    # Neither of these may reach the player: it can only play what is on a Plex server.
    run "$OUT/plex-local" 40 'sleep 15; printf q; sleep 5' --file "$AUDIO" --cast "$PLEX_PLAYER" --cast-type plex
    if grep -qF 'Plex players can only play music from a Plex server' "$OUT/plex-local.txt" \
       && [ "$(plex_now | cut -d' ' -f1)" = stopped ]; then
      pass "Plex player: a local file is refused, and the player is left alone"
    else
      fail "Plex player + local file: rc=$RC, $OUT/plex-local.txt"
    fi
    run "$OUT/plex-video" 40 'sleep 20' --file "$VIDEO" --cast "$PLEX_PLAYER" --cast-type plex
    [ "$RC" = 1 ] && grep -qF "'$PLEX_PLAYER' not found" "$OUT/plex-video.txt" \
      && pass "Plex player: is no target for a video (exits 1)" \
      || fail "Plex player + video: rc=$RC, $OUT/plex-video.txt"
  fi
fi

echo "$([ $FAILS = 0 ] && echo PASS || echo FAIL)  cast-test: $FAILS failed (logs in $OUT)"
[ $FAILS = 0 ]
