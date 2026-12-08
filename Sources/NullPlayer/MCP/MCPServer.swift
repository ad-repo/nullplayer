import FlyingFox
import Foundation

/// NullPlayer's MCP endpoint: Streamable HTTP at `http://127.0.0.1:<port>/mcp`, one JSON reply per
/// POST. Off unless the MCP Server switch is on (it is by default in a debug build) or the app was
/// launched with `--mcp-server`, which the `--mcp-stdio` bridge passes. Bound to loopback only — a separate listener from
/// `LocalMediaServer`, which binds every interface so cast devices can reach it.
@MainActor
final class MCPServer {
    static let shared = MCPServer()

    nonisolated static let enabledKey = "mcpServerEnabled"
    nonisolated static let portKey = "mcpServerPort"
    nonisolated static let launchArgument = "--mcp-server"
    nonisolated static let defaultPort: UInt16 = 8766

    /// The configured port. The bridge reads the same defaults domain, since it is the same binary.
    nonisolated static var port: UInt16 {
        let stored = UserDefaults.standard.integer(forKey: portKey)
        return (1...65535).contains(stored) ? UInt16(stored) : defaultPort
    }

    /// Off until switched on, except in a debug build, where agents drive the app with it
    /// (`app-control`); switching it off there sticks.
    static var isEnabledPreference: Bool {
        get {
            #if DEBUG
            let unset = true
            #else
            let unset = false
            #endif
            return UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? unset
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private var serverTask: Task<Void, Never>?

    var isRunning: Bool { serverTask != nil }

    /// Starts when the preference or the launch argument asks for it.
    func startIfWanted() {
        if Self.isEnabledPreference || CommandLine.arguments.contains(Self.launchArgument) { start() }
    }

    func start() {
        guard serverTask == nil else { return }
        // The Model Analysis Index is part of serving MCP: bring it up to date in the background.
        AnalysisIndexSync.start(force: false)
        let port = Self.port
        serverTask = Task {
            do {
                let server = HTTPServer(address: try sockaddr_in.inet(ip4: "127.0.0.1", port: port),
                                        // A cold search across every server can pass FlyingFox's 15 s
                                        // default; the stdio bridge waits 120 s, so match it.
                                        timeout: 120)
                await server.appendRoute("POST /mcp") { request in await Self.handle(request) }
                await server.appendRoute("/mcp") { _ in HTTPResponse(statusCode: .methodNotAllowed) }
                NSLog("MCPServer: listening on 127.0.0.1:%d", Int(port))
                try await server.run()
            } catch {
                NSLog("MCPServer: stopped: %@", error.localizedDescription)
            }
            // A cancelled task was stopped, and `start` may already have made its successor.
            if !Task.isCancelled { self.serverTask = nil }
        }
    }

    func stop() {
        serverTask?.cancel()
        serverTask = nil
    }

    nonisolated static func handle(_ request: HTTPRequest) async -> HTTPResponse {
        // A browser page on any site can POST to localhost; the MCP spec requires refusing a
        // foreign Origin (DNS rebinding). MCP clients send none.
        if let origin = request.headers[HTTPHeader("Origin")], !isLoopbackOrigin(origin) {
            return HTTPResponse(statusCode: .forbidden)
        }
        guard let body = try? await request.bodyData else { return HTTPResponse(statusCode: .badRequest) }
        guard let reply = await MCPProtocol.reply(to: body) else { return HTTPResponse(statusCode: .accepted) }
        return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json"], body: reply)
    }

    nonisolated static func isLoopbackOrigin(_ origin: String) -> Bool {
        guard let host = URL(string: origin)?.host?.lowercased() else { return false }
        return ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host)
    }
}
