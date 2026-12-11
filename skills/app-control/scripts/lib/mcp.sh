# shellcheck shell=bash
# Driving the running app through its MCP server (`skills/mcp-server`) instead of clicking its
# menus with AppleScript. Source it after setting PID to the debug build you launched (app-control
# Rule zero): every call first checks that PID is the process listening on the MCP port, so the
# installed app is never driven by accident.
#
#   mcp <tool> ['<json>']        one call; prints the reply, fails on an error reply
#   mcp_rows <tool> [filter]     every row of a menu tool ("#ref [✓ ]path"), all pages
#   mcp_skin_rows                every installed skin: family submenu <TAB> skin name
#   mcp_skin <family> <skin>     pick that skin; returns once it has loaded
#   mcp_family <family>          switch to the family ("Switch to ..." in its submenu)
#   mcp_current                  the skin ticked on screen: family submenu <TAB> skin name
#   mcp_windows_off              hide every window but the main one (settings are untouched)

MCP_CALL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../mcp-server/scripts" && pwd)/mcp-call.sh"
MCP_PORT="${NULLPLAYER_MCP_PORT:-$(defaults read "${NULLPLAYER_MCP_DOMAIN:-NullPlayer}" mcpServerPort 2>/dev/null || echo 8766)}"
export NULLPLAYER_MCP_PORT="$MCP_PORT"

# The JSON for one string argument, quoted safely.
mcp_arg() { python3 -c 'import json,sys; print(json.dumps({sys.argv[1]: sys.argv[2]}))' "$1" "$2"; }

mcp() {
  local listener reply i
  # A fresh launch answers LAUNCH PASS before its server listens: wait for it, briefly.
  for i in $(seq 30); do
    listener=$(lsof -nP -iTCP:"$MCP_PORT" -sTCP:LISTEN -t 2>/dev/null | head -1)
    [ -n "$listener" ] && break; sleep 0.5
  done
  if [ -z "${PID:-}" ] || [ "$listener" != "$PID" ]; then
    echo "mcp: port $MCP_PORT is served by pid '${listener:-nobody}', not the debug build PID=${PID:-unset}" >&2
    return 2
  fi
  reply=$(timeout 90 "$MCP_CALL" "$@") || { echo "mcp: $1 call failed" >&2; return 1; }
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

# A skin row is "Family › Skin", or "Family › X › Skin" under a one-character alphabetical group;
# any other shape is a setting (cPro-Cube › Face 1: ..., Modern › Spectrum Analyzer › ...).
MCP_NON_SKIN='^(Switch to |Group Skins Alphabetically$|Reset Skin to Default$)'
mcp_skin_rows() {
  local rows
  rows=$(mcp_rows skin) || return 1
  printf '%s\n' "$rows" | sed -E 's/^#[0-9]+ (✓ )?//' | awk -F' › ' -v OFS='\t' -v re="$MCP_NON_SKIN" '
    NF == 2 && $2 !~ re { print $1, $2 }
    NF == 3 && length($2) == 1 { print $1, $3 }'
}

mcp_current() {
  local rows
  rows=$(mcp_rows skin current) || return 1
  printf '%s\n' "$rows" | sed -E 's/^#[0-9]+ ✓ //' | awk -F' › ' -v OFS='\t' -v re="$MCP_NON_SKIN" '
    NF == 2 && $2 !~ re { print $1, $2; exit }
    NF == 3 && length($2) == 1 { print $1, $3; exit }'
}

# Fires the one row whose path is exactly <family> › [X ›] <leaf>, by its ref.
mcp_pick_row() {
  local family=$1 leaf=$2 ref
  ref=$(mcp_rows skin "$leaf" | awk -v f="$family" -v l="$leaf" '{
    ref = $1; sub(/^#[0-9]+ (✓ )?/, "")
    n = split($0, p, " › ")
    if (p[1] == f && p[n] == l && (n == 2 || (n == 3 && length(p[2]) == 1))) { print ref; exit }
  }') || return 1
  [ -n "$ref" ] || { echo "mcp: no skin row $family › $leaf" >&2; return 1; }
  mcp skin "$(mcp_arg name "$ref")"
}

mcp_skin() { mcp_pick_row "$1" "$2"; }

mcp_family() {
  local ref
  ref=$(mcp_rows skin "Switch to" | awk -v f="$1" '{ r = $1; sub(/^#[0-9]+ (✓ )?/, ""); if (index($0, f " › Switch to ") == 1) { print r; exit } }') || return 1
  [ -n "$ref" ] || { echo "mcp: no Switch to row in $1" >&2; return 1; }
  mcp skin "$(mcp_arg name "$ref")"
}

mcp_windows_off() { mcp window '{"name":"all","show":false}'; }
