#!/bin/bash
# What this machine can test, before a qualification plan is made (skills/merge-qualification § 1).
# One line per target, `HAVE <target> <detail>` or `MISSING <target> <detail>`. A check whose target
# is MISSING is recorded SKIPPED (no target), never PASS. Reads only: it lists devices and libraries
# through the debug binary's CLI (about 10 s, mostly the 5 s device discovery) and casts, plays and clicks nothing.
#
#   skills/merge-qualification/scripts/preflight.sh
set -u
cd "$(dirname "$0")/../../.."
BIN=.build/$(uname -m)-apple-macosx/debug/NullPlayer
WH=skills/app-control/scripts/winhelper
say() { printf '%s\t%s\t%s\n' "$1" "$2" "$3"; }
# count <json>: entries in a JSON array, 0 for anything else
count() { python3 -I -c 'import json,sys
try: d=json.load(sys.stdin); print(len(d) if isinstance(d,list) else 0)
except Exception: print(0)'; }

# Plexamp desktop is the Plexamp family's oracle (plexamp-skin-guide/reference/harness.md); it needs no build of ours.
P=$(skills/plexamp-skin-guide/scripts/plexamp_app.sh 2>/dev/null || true)
if [ -d "$P" ]; then
  # Plexamp logs each update check: its channel, and `<installed> -> <newer> available`.
  v=$(defaults read "$P/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo unknown)
  u=$(grep -h "Autoupdate:" "$HOME/Library/Logs/Plexamp/Plexamp.log" 2>/dev/null | tail -1)
  channel=$(sed -nE 's/.* ([a-z]+) channel.*/\1/p' <<<"$u"); new=$(sed -nE "s/.* $v -> ([^ ]+) available.*/\1/p" <<<"$u")
  [ -f "$HOME/PlexampOracle/oracle/skin.json" ] && s="Oracle skin set up" || s="no Oracle skin (harness.md § The oracle, One-time setup)"
  say HAVE oracle-plexamp "$v, ${channel:-unknown} channel, ${new:+update $new available, }$s, $P"
else say MISSING oracle-plexamp "no single Plexamp.app (/Applications, ~/Applications or PLEXAMP_APP): plexamp_app.sh"; fi

[ -x "$BIN" ] && say HAVE debug-build "$BIN" || { say MISSING debug-build "build with ./scripts/kill_build_run.sh --debug; nothing below can run"; exit 1; }
[ -x "$WH" ] || skills/app-control/scripts/build.sh >/dev/null

scales=$("$WH" screens | cut -f5 | sort -u | tr '\n' ' ')
for s in 1.0 2.0; do
  case " $scales" in *" $s "*) say HAVE "display-${s%.0}x" "scales on this machine: $scales" ;;
                     *) say MISSING "display-${s%.0}x" "scales on this machine: $scales" ;; esac
done

if osascript -e 'tell application "System Events" to count processes' >/dev/null 2>&1; then
  say HAVE accessibility "System Events answers: menus and windows can be driven"
else
  say MISSING accessibility "grant this terminal Accessibility; every live UI check needs it"
fi

devices=$("$BIN" --cli --list-devices --json 2>/dev/null)
for t in chromecast dlnaTV sonos plexPlayer; do
  names=$(printf '%s' "$devices" | python3 -I -c "import json,sys
try: print(', '.join(d['name'] for d in json.load(sys.stdin) if d.get('type')=='$t'))
except Exception: pass")
  [ -n "$names" ] && say HAVE "cast-$t" "$names" || say MISSING "cast-$t" "none discovered on the LAN"
done

for s in plex jellyfin emby subsonic; do
  n=$("$BIN" --cli --list-libraries --source "$s" --json 2>/dev/null | count)
  [ "$n" -gt 0 ] && say HAVE "server-$s" "$n libraries" || say MISSING "server-$s" "not configured or unreachable"
done

for o in SONIQUE AIMP; do
  v=${o}_WINE; w=${!v:-"$HOME/Applications/Wine Devel.app/Contents/Resources/wine/bin/wine"}
  [ -x "$w" ] && say HAVE "oracle-$(echo $o | tr A-Z a-z)" "$w" || say MISSING "oracle-$(echo $o | tr A-Z a-z)" "no Wine at $w"
done

command -v ffmpeg >/dev/null || [ -x /opt/homebrew/bin/ffmpeg ] \
  && say HAVE ffmpeg "scripts/testdata.sh can generate media" \
  || say MISSING ffmpeg "scripts/testdata.sh cannot generate media"
