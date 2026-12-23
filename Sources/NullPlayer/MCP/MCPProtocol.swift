import Foundation

/// The MCP JSON-RPC methods NullPlayer answers, independent of transport: `MCPServer` feeds it
/// HTTP bodies, and through it the `--mcp-stdio` bridge. Tools only — no resources, prompts or
/// subscriptions; see `skills/mcp-server` for why.
@MainActor
enum MCPProtocol {
    static let supportedVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    /// Read by the model once, at connect: the shortest route to each common ask.
    static let instructions = """
        NullPlayer music player. Every tool reply ends with the player's state, so you rarely need now_playing.
        Play anything: play {query:"artist, album, song, playlist or station"}. To choose, search first, then play {ref:N}.
        A song by an artist: search {query:"song", artist:"name"} lists every copy with its album in one call.
        Names are fuzzy; numbered rows (#N) from the last list can be passed as ref, several at once ("1-5", "all").
        The queue is the Playlist window. A named playlist: queue {action:"save", name:"…", ref:"all"} saves the last list on its server.
        Speakers and TVs: devices, then route {to:"name"}; route {to:"this mac"} carries on here from the same point.
        Look and feel: skin, window, visualization and option list choices with no arguments; filter:"current" shows what is on.
        Sound: effects {preset:"Rock"} for the EQ; effects {effect:"reverb", mix:40} for echo, reverb, flanger or chorus.
        Recommendations: one browse {kind:"taste"}, suggest from your own knowledge, then play {query} directly (no search needed).
        Artists they'd like but lack: browse {kind:"taste"}, pick 20+ artists from your knowledge, then one browse {kind:"missing", names:"A, B, …"}.
        From their own shelves: browse {kind:"unplayed", genre:"…", decade:"1970s"} lists owned albums never played.
        Random picks: skin {name:"random", filter:"Face 2"} (cPro-Cube faces are skins, not visualizations).
        """

    static var tools: [MCPTool] { MCPTools.all }

    /// The reply to one JSON-RPC message, or nil for a notification (which gets no reply).
    static func reply(to body: Data) async -> Data? {
        guard let message = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let method = message["method"] as? String else {
            return encode(["jsonrpc": "2.0", "id": NSNull(),
                           "error": ["code": -32700, "message": "Expected one JSON-RPC request object"]])
        }
        guard let id = message["id"], !(id is NSNull) else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        switch await result(method: method, params: params) {
        case .success(let result):
            return encode(["jsonrpc": "2.0", "id": id, "result": result])
        case .failure(let error):
            return encode(["jsonrpc": "2.0", "id": id, "error": ["code": error.code, "message": error.message]])
        }
    }

    struct RPCError: Error {
        let code: Int
        let message: String
    }

    static func result(method: String, params: [String: Any]) async -> Result<[String: Any], RPCError> {
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String
            return .success([
                "protocolVersion": supportedVersions.contains(asked ?? "") ? asked! : supportedVersions[0],
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "nullplayer", "version": BundleHelper.appVersion],
                "instructions": instructions,
            ])
        case "ping":
            return .success([:])
        case "tools/list":
            return .success(["tools": tools.map(\.listing)])
        case "tools/call":
            guard let name = params["name"] as? String else {
                return .failure(RPCError(code: -32602, message: "tools/call needs a tool name"))
            }
            let (text, isError) = await call(name, arguments: params["arguments"] as? [String: Any] ?? [:])
            return .success(["content": [["type": "text", "text": text]], "isError": isError])
        default:
            return .failure(RPCError(code: -32601, message: "Method not found: \(method)"))
        }
    }

    /// A tool's old name, for clients that learned it: `eq` became `effects` when the sound effects joined it.
    private static let renamed = ["eq": "effects"]

    /// Runs a tool. Every failure becomes readable text for the model, never a protocol error.
    static func call(_ name: String, arguments: [String: Any]) async -> (text: String, isError: Bool) {
        let all = tools
        let target = renamed[MCPMatch.normalize(name)] ?? name
        guard let tool = all.first(where: { $0.name == target })
            ?? MCPMatch.best(name, in: all.map(\.name), threshold: 0.8).map({ all[$0] }) else {
            return ("Unknown tool \"\(name)\". Tools: \(all.map(\.name).joined(separator: ", "))", true)
        }
        do {
            return (try await tool.run(MCPArgs(arguments)), false)
        } catch let error as MCPToolError {
            return (error.message, true)
        } catch let error as SourceQueryError {
            return (MCPTools.describe(error), true)
        } catch {
            return (error.localizedDescription.redactingSensitiveURLQueryItems, true)
        }
    }

    private static func encode(_ object: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
    }
}
