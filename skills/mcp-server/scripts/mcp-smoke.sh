#!/bin/bash
# Read-only live check of the running app's MCP server: protocol, the HTTP guards, and one reply
# from every listing tool. Changes nothing. Prints PASS/FAIL per check; exits 1 on any failure.
#   skills/app-control/scripts/launch.sh <skin> -- --mcp-server
#   skills/mcp-server/scripts/mcp-smoke.sh
set -uo pipefail
cd "$(dirname "$0")"
PORT="${NULLPLAYER_MCP_PORT:-$(defaults read "${NULLPLAYER_MCP_DOMAIN:-NullPlayer}" mcpServerPort 2>/dev/null || echo 8766)}"
URL="http://127.0.0.1:$PORT/mcp"
FAILED=0
check() {  # check <name> <actual> <expected substring>
  if [[ "$2" == *"$3"* ]]; then echo "PASS $1"; else echo "FAIL $1: got '${2:0:200}'"; FAILED=1; fi
}
post() { curl -s -m 2 -o /dev/null -w '%{http_code}' "$URL" "$@"; }
# The server starts after launch.sh reports LAUNCH PASS: wait for it (up to 15 s), or every check misreads.
# -m 2 bounds each probe: a listener that accepts but never replies would otherwise block the wait.
deadline=$((SECONDS + 15))
until [ "$(post)" != 000 ] || [ "$SECONDS" -ge "$deadline" ]; do sleep 0.5; done
if [ "$(post)" = 000 ]; then echo "FAIL server not answering on $URL"; exit 1; fi

check "initialize" "$(./mcp-call.sh --method initialize '{"protocolVersion":"2025-06-18"}')" '"protocolVersion":"2025-06-18"'
check "15 tools" "$(./mcp-call.sh --method tools/list | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["result"]["tools"]))')" "15"
check "foreign Origin refused" "$(post -H 'Origin: https://evil.example' -d '{"jsonrpc":"2.0","id":1,"method":"ping"}')" "403"
check "GET refused" "$(curl -s -o /dev/null -w '%{http_code}' "$URL")" "405"
check "notification accepted" "$(post -d '{"jsonrpc":"2.0","method":"notifications/initialized"}')" "202"
check "now_playing" "$(./mcp-call.sh now_playing)" "vol "
check "queue" "$(./mcp-call.sh queue)" "shuffle "
check "browse sources" "$(./mcp-call.sh browse)" "#1 local"
check "eq lists presets" "$(./mcp-call.sh eq)" "Presets:"
check "devices" "$(./mcp-call.sh devices)" "#1 This Mac"
check "window list" "$(./mcp-call.sh window)" "Main Window"
check "skin list" "$(./mcp-call.sh skin '{"limit":3}')" "#1 "
check "visualization list" "$(./mcp-call.sh visualization '{"limit":3}')" "#1 "
check "option list" "$(./mcp-call.sh option '{"limit":3}')" "#1 "
check "empty set_playback explains" "$(./mcp-call.sh set_playback)" "ERROR: Pass at least one"
check "bad choice names the choices" "$(./mcp-call.sh transport '{"action":"dance"}')" "play, pause"
check "fuzzy tool name" "$(./mcp-call.sh now_playin)" "vol "
exit $FAILED
