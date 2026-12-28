# shellcheck shell=bash
# Driving the running app through its MCP server (`skills/mcp-server`) instead of clicking its
# menus with AppleScript. Source it after setting PID to the debug build you launched (app-control
# Rule zero): every call first checks that PID is the process listening on the MCP port, so the
# installed app is never driven by accident.
#
#   mcp <tool> ['<json>']        one call; prints the reply, fails on an error reply
#   mcp_rows <tool> [filter]     every row of a menu tool ("#ref [✓ ]path"), all pages
#   mcp_skin_rows                every installed skin: family submenu <TAB> skin name
#   mcp_pick_row <family> <skin> pick that skin; returns once it has loaded
#   mcp_is_current <family> <skin>  whether that skin row is the one ticked
#   mcp_family <family>          switch to the family ("Switch to ..." in its submenu)
#   mcp_current                  the skin ticked on screen: family submenu <TAB> skin name
#   mcp_window_show <name>       show that window (the `window` tool, by name)
#   mcp_windows_off              hide every window but the main one (settings are untouched)

MCP_CALL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../mcp-server/scripts" && pwd)/mcp-call.sh"
MCP_PORT="${NULLPLAYER_MCP_PORT:-$(defaults read "${NULLPLAYER_MCP_DOMAIN:-NullPlayer}" mcpServerPort 2>/dev/null || echo 8766)}"
export NULLPLAYER_MCP_PORT="$MCP_PORT"

# The JSON for one string argument, quoted safely.
mcp_arg() { python3 -c 'import json,sys; print(json.dumps({sys.argv[1]: sys.argv[2]}))' "$1" "$2"; }

mcp() {
  local listener reply i
  if [ -z "${PID:-}" ]; then echo "mcp: PID is unset; set it to the debug build you launched" >&2; return 2; fi
  # A fresh launch answers LAUNCH PASS before its server listens: wait for it, briefly.
  for i in $(seq 30); do
    listener=$(lsof -nP -iTCP:"$MCP_PORT" -sTCP:LISTEN -t 2>/dev/null | head -1)
    [ -n "$listener" ] && break; sleep 0.5
  done
  if [ "$listener" != "$PID" ]; then
    echo "mcp: port $MCP_PORT is served by pid '${listener:-nobody}', not the debug build PID=${PID:-unset}" >&2
    return 2
  fi
  # The 90 s bound is perl's alarm (stock macOS has no timeout(1)); exec keeps the timer on the call.
  reply=$(perl -e 'alarm shift; exec @ARGV or die "exec: $!\n"' 90 "$MCP_CALL" "$@") || { echo "mcp: $1 call failed" >&2; return 1; }
  printf '%s\n' "$reply"
  case "$reply" in ERROR:*) return 1 ;; esac
}

mcp_rows() {
  local tool=$1 filter=${2:-} offset=0 out
  while :; do
    out=$(mcp "$tool" "$(python3 -c 'import json,sys; a={"offset":int(sys.argv[1]),"limit":50}
if sys.argv[2]: a["filter"]=sys.argv[2]
print(json.dumps(a))' "$offset" "$filter")") || return 1
    printf '%s\n' "$out" | grep '^#'
    printf '%s\n' "$out" | grep -q ' more of ' || return 0
    offset=$((offset + 50))
  done
}

# The skin rows of `mcp_rows` output on stdin, as ref TAB family TAB skin. A skin row is
# "Family › Skin", or "Family › X › Skin" under a one-character alphabetical group. Any other shape,
# and any title in MCP_NON_SKIN (or MCP_CUBE_NON_SKIN under cPro-Cube, MCP_PLEXAMP_NON_SKIN under Plexamp 5), is a setting or a command (cPro-Cube › Face 1: ..., Modern ›
# Waveform Seeker, Modern › Color Themes › X). The one list the enumerator and the picks share.
MCP_NON_SKIN='^(Switch to |Load |Get More |Open |Import |Reimport |Download |Engine: |Skin Colors|Skin Settings|Spectrum Analyzer$|Waveform Seeker$|Restore Default Tabs$|Color Themes$|Views$|Mode$|Remove |No skins |Group Skins Alphabetically$|Reset Skin to Default$)'
# cPro-Cube's own settings: a skin named "Zen Mode" in any other family is still a skin.
MCP_CUBE_NON_SKIN='^(Idle Rotation|Zen Mode|Center on Screen)$'
# Plexamp 5's own settings: a skin named "Light Theme" in Classic is still a skin.
MCP_PLEXAMP_NON_SKIN='^(Queue Beside Player|Light Theme)$'
mcp_skin_items() {
  # $1 replaces the title pattern to leave out; '^$' leaves out nothing.
  awk -F' › ' -v OFS='\t' -v re="${1:-$MCP_NON_SKIN}" -v cre="${1:-$MCP_CUBE_NON_SKIN}" -v pre="${1:-$MCP_PLEXAMP_NON_SKIN}" '{
    ref = $0; sub(/ .*/, "", ref)
    line = $0; sub(/^#[0-9]+ (✓ )?/, "", line)
    n = split(line, p, " › ")
    if (n == 2 && p[2] !~ re && !(p[1] == "cPro-Cube" && p[2] ~ cre) && !(p[1] == "Plexamp 5" && p[2] ~ pre)) print ref, p[1], p[2]
    else if (n == 3 && length(p[2]) == 1) print ref, p[1], p[3]
  }'
}

mcp_skin_rows() {
  local rows
  rows=$(mcp_rows skin) || return 1
  printf '%s\n' "$rows" | mcp_skin_items | cut -f2-
}

mcp_current() {
  local rows
  rows=$(mcp_rows skin current) || return 1
  printf '%s\n' "$rows" | mcp_skin_items | cut -f2- | head -n 1
}

# Whether the skin row <family> › [X ›] <leaf> is the one ticked on screen. Checked after a pick of a
# family that MCPSkinLoad does not wait on (Classic, Original): its reply is no proof of a load.
mcp_is_current() {
  local rows
  rows=$(mcp_rows skin current) || return 1
  printf '%s\n' "$rows" | mcp_skin_items '^$' | awk -F'\t' -v f="$1" -v l="$2" '$2 == f && $3 == l { found = 1 } END { exit !found }'
}

# Fires the one skin row <family> › [X ›] <leaf>, by its ref. Filtered by the family, not the leaf: a
# leaf such as "On" is a keyword to MCP (the ticked rows). An exact pick takes no title exclusions, so
# "Open Air" (excluded from the enumeration by MCP_NON_SKIN's "Open ") still picks.
mcp_pick_row() {
  local family=$1 leaf=$2 rows ref
  rows=$(mcp_rows skin "$family") || return 1
  ref=$(printf '%s\n' "$rows" | mcp_skin_items '^$' | awk -F'\t' -v f="$family" -v l="$leaf" '$2 == f && $3 == l { print $1; exit }')
  [ -n "$ref" ] || { echo "mcp: no skin row $family › $leaf" >&2; return 1; }
  mcp skin "$(mcp_arg name "$ref")"
}

mcp_family() {
  local ref
  ref=$(mcp_rows skin "Switch to" | awk -v f="$1" '{ r = $1; sub(/^#[0-9]+ (✓ )?/, ""); if (index($0, f " › Switch to ") == 1) { print r; exit } }') || return 1
  [ -n "$ref" ] || { echo "mcp: no Switch to row in $1" >&2; return 1; }
  mcp skin "$(mcp_arg name "$ref")"
}

mcp_window_show() { mcp window "$(python3 -c 'import json,sys; print(json.dumps({"name": sys.argv[1], "show": True}))' "$1")"; }
mcp_windows_off() { mcp window '{"name":"all","show":false}'; }
