#!/bin/bash
# Call one MCP tool on the running app and print its text reply (or the raw JSON-RPC reply for
# a method). Usage:
#   skills/mcp-server/scripts/mcp-call.sh <tool> ['<json arguments>']     e.g. play '{"query":"kid a"}'
#   skills/mcp-server/scripts/mcp-call.sh --method tools/list
# Port: $NULLPLAYER_MCP_PORT, else mcpServerPort from the defaults domain $NULLPLAYER_MCP_DOMAIN
# (default NullPlayer, the debug build; a release build is com.nullplayer.app), else 8766.
set -euo pipefail
PORT="${NULLPLAYER_MCP_PORT:-$(defaults read "${NULLPLAYER_MCP_DOMAIN:-NullPlayer}" mcpServerPort 2>/dev/null || echo 8766)}"
URL="http://127.0.0.1:$PORT/mcp"
EMPTY="{}"
if [ "${1:-}" = "--method" ]; then
  curl -sS "$URL" -H 'Content-Type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"$2\",\"params\":${3:-$EMPTY}}"
  echo
  exit
fi
TOOL="${1:?usage: mcp-call.sh <tool> ['<json args>']}"
EMPTY="{}"
ARGS="${2:-$EMPTY}"
curl -sS "$URL" -H 'Content-Type: application/json' \
  -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"$TOOL\",\"arguments\":$ARGS}}" |
  python3 -c 'import json,sys; r=json.load(sys.stdin)["result"]; print(("ERROR: " if r.get("isError") else "")+r["content"][0]["text"])'
