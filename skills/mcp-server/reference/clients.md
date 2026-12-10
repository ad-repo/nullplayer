# Connecting an MCP client

Every client needs one of two things:

- **stdio** (works everywhere, starts NullPlayer in the background if it is closed):
  command `/Applications/NullPlayer.app/Contents/MacOS/NullPlayer`, args `["--mcp-stdio"]`.
- **HTTP** (NullPlayer must already be running with nullPlayer ▸ MCP Server on):
  `http://127.0.0.1:8766/mcp`, Streamable HTTP. No auth header; only this Mac can connect.

Prefer stdio. For a **debug build** use `<worktree>/.build/arm64-apple-macosx/debug/NullPlayer`
as the command: a debug build has the server on by default and its own settings (`SKILL.md` §
*Turning it on*). Paste the path on one line. A terminal that wraps a long path can copy a newline
into it, and the client then fails with `ChildProcess.spawn … NotFound`.

Formats checked against each client's docs on 2026-12-07; OpenCode against a working setup.

## Claude Code

```bash
claude mcp add nullplayer -- /Applications/NullPlayer.app/Contents/MacOS/NullPlayer --mcp-stdio
# or HTTP
claude mcp add --transport http nullplayer http://127.0.0.1:8766/mcp
```

`claude mcp list` shows whether it connected.

## Claude Desktop

`~/Library/Application Support/Claude/claude_desktop_config.json`, then restart Claude Desktop:

```json
{ "mcpServers": { "nullplayer": {
  "command": "/Applications/NullPlayer.app/Contents/MacOS/NullPlayer", "args": ["--mcp-stdio"] } } }
```

Use stdio here: Desktop's own config file takes a command, not a URL.

## OpenCode

`~/.config/opencode/opencode.jsonc`:

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": { "servers": { "nullplayer": {
    "type": "local",
    "command": ["/Applications/NullPlayer.app/Contents/MacOS/NullPlayer", "--mcp-stdio"],
    "codemode": false
  } } }
}
```

- **`"codemode": false`.** By default OpenCode hides MCP tools behind a code-writing `execute`
  tool. A cheap model then writes JavaScript to call ours, which is slower and fails more often.
- **HTTP:** `"type": "remote", "url": "http://127.0.0.1:8766/mcp", "oauth": false`.
- **Usage limit:** OpenCode's free default model (`big-pickle`) has a usage limit. When it is
  used up, every run fails with "Free usage limit reached"; connect a provider or switch model.

## Cursor

`~/.cursor/mcp.json` (or `.cursor/mcp.json` in a project):

```json
{ "mcpServers": { "nullplayer": {
  "command": "/Applications/NullPlayer.app/Contents/MacOS/NullPlayer", "args": ["--mcp-stdio"] } } }
```

HTTP: `{ "url": "http://127.0.0.1:8766/mcp" }` in place of command and args.

## VS Code (Copilot)

User scope `~/.copilot/mcp-config.json`, or `.mcp.json` at a workspace root:

```json
{ "mcpServers": { "nullplayer": { "type": "stdio",
  "command": "/Applications/NullPlayer.app/Contents/MacOS/NullPlayer", "args": ["--mcp-stdio"] } } }
```

- **HTTP:** `{ "type": "http", "url": "http://127.0.0.1:8766/mcp" }`.
- **The older `.vscode/mcp.json`** uses a top-level `servers` key with the same entries. VS Code
  calls it deprecated.

## OpenAI Codex CLI

```bash
codex mcp add nullplayer -- /Applications/NullPlayer.app/Contents/MacOS/NullPlayer --mcp-stdio
```

or `~/.codex/config.toml`:

```toml
[mcp_servers.nullplayer]
command = "/Applications/NullPlayer.app/Contents/MacOS/NullPlayer"
args = ["--mcp-stdio"]
# HTTP instead: url = "http://127.0.0.1:8766/mcp"
```

## Gemini CLI

`~/.gemini/settings.json` (or `.gemini/settings.json` in a project):

```json
{ "mcpServers": { "nullplayer": {
  "command": "/Applications/NullPlayer.app/Contents/MacOS/NullPlayer", "args": ["--mcp-stdio"] } } }
```

- **HTTP:** use **`httpUrl`**, not `url`: `{ "httpUrl": "http://127.0.0.1:8766/mcp" }`.
  In Gemini CLI, `url` means the old SSE transport, which NullPlayer does not serve.
- **Or one command:** `gemini mcp add --transport http nullplayer http://127.0.0.1:8766/mcp`.

## Zed

Settings file (`zed: open settings file`), or Settings ▸ AI ▸ MCP Servers ▸ Add Server:

```json
{ "context_servers": { "nullplayer": {
  "command": "/Applications/NullPlayer.app/Contents/MacOS/NullPlayer", "args": ["--mcp-stdio"], "env": {} } } }
```

HTTP: `{ "url": "http://127.0.0.1:8766/mcp" }`.

## LM Studio (local models)

Program tab ▸ Install ▸ Edit `mcp.json`. LM Studio uses Cursor's notation:

```json
{ "mcpServers": { "nullplayer": {
  "command": "/Applications/NullPlayer.app/Contents/MacOS/NullPlayer", "args": ["--mcp-stdio"] } } }
```

- **HTTP:** `{ "url": "http://127.0.0.1:8766/mcp" }`, from LM Studio 0.3.17.
- **Which model:** pick one that supports tool use. The tools are built for 7–8B models (`SKILL.md`
  § *The cheap-model rules*).

## Any other client

Windsurf, Goose and others: look for "add MCP server" and give it the stdio command and args above,
or the URL with transport "Streamable HTTP" / "http". If it offers only SSE, use stdio.

## When it does not connect

| Symptom | Cause |
|---|---|
| `spawn … NotFound` / ENOENT | The command path is wrong, often a newline from a wrapped copy |
| "turn on nullPlayer › MCP Server" | The app is running with the server off (release default) |
| Connection refused on the URL | App not running, or server off; use stdio to auto-launch |
| 403 | The request carried a non-loopback `Origin` header |
| Two clients see one another's `#N` rows | The ref list is shared by all clients (`SKILL.md` § *Known limits*) |

Check the server by hand: `skills/mcp-server/scripts/mcp-call.sh now_playing`.
