#!/bin/bash
# Reads the live Skins menu, through the app's MCP server, and emits the sweep list as TSV:
#   system <TAB> submenu <TAB> skin name <TAB> output label
# Enumerating the menu (rather than the skins folders) is what keeps this correct as skins are
# added or removed. The skin name is the menu item's title, trimmed: what `mcp_pick_row` picks by.
cd "$(dirname "$0")"
EXCLUDE_FILE="${1:-../exclude.txt}"
# The debug build you launched, never the installed app — see `app-control` Rule zero.
# A NullPlayer SwiftPM built: the installed app's executable is also `NullPlayer`.
PID="${NULLPLAYER_PID:-$(pgrep -f '/\.build/.*/NullPlayer( |$)' | head -1)}"
if [ -z "$PID" ]; then echo "FAIL  NullPlayer is not running"; exit 1; fi
if [ -z "${NULLPLAYER_PID:-}" ] && [ "$(pgrep -f '/\.build/.*/NullPlayer( |$)' | wc -l | tr -d ' ')" -gt 1 ]; then
  echo "FAIL  more than one NullPlayer is running; set NULLPLAYER_PID to the debug build you launched"; exit 1
fi
export NULLPLAYER_PID="$PID"
. ../../app-control/scripts/lib/mcp.sh

rows=$(mcp_skin_rows) || { echo "FAIL  could not read the Skins menu over MCP" >&2; exit 1; }
printf '%s\n' "$rows" | awk -F'\t' -v OFS='\t' '
  BEGIN { sys["Classic"] = "classic"; sys["Original"] = "original"; sys["Modern"] = "modern"; sys["Media Player"] = "wmp"
          sys["Audion Faces"] = "audion"; sys["Sonique"] = "sonique"; sys["AIMP"] = "aimp"; sys["Plexamp 5"] = "plexamp" }
  $1 in sys { label = $2; gsub(/[^A-Za-z0-9._-]+/, "-", label); gsub(/^-|-$/, "", label)
              print sys[$1], $1, $2, sys[$1] "_" label }' |
if [ -s "$EXCLUDE_FILE" ]; then grep -vFf "$EXCLUDE_FILE"; else cat; fi
