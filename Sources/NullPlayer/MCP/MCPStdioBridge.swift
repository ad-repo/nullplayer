import AppKit

/// `NullPlayer --mcp-stdio`: the MCP stdio transport, for clients that launch a command instead of
/// connecting to a URL. It relays each newline-delimited JSON-RPC message to the running app's
/// `MCPServer` and prints the reply, starting the app (in the background, with `--mcp-server`) if
/// nothing answers. No AppKit app runs in this process; it holds no player state of its own.
enum MCPStdioBridge {
    static let argument = "--mcp-stdio"

    static func run() -> Never {
        let endpoint = URL(string: "http://127.0.0.1:\(MCPServer.port)/mcp")!
        var launched = false
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            var outcome = post(line, to: endpoint)
            // Start the app once, and only when it is not running: a running app that does not
            // answer has the server switched off, and a second instance would not help.
            if case .unreachable = outcome, !launched, !appIsRunning() {
                launched = true
                launchApp()
                for _ in 0..<40 {
                    Thread.sleep(forTimeInterval: 0.5)
                    outcome = post(line, to: endpoint)
                    if case .unreachable = outcome { continue }
                    break
                }
            }
            switch outcome {
            case .reply(let data): write(data)
            case .noReply: break
            case .unreachable:
                relayError(line, "NullPlayer's MCP server is not answering on 127.0.0.1:\(MCPServer.port). "
                    + "Open NullPlayer and turn on nullPlayer › MCP Server.")
            case .failed(let status):
                relayError(line, "Something on 127.0.0.1:\(MCPServer.port) answered HTTP \(status), not NullPlayer's "
                    + "MCP server. Another app may hold the port; change mcpServerPort in nullPlayer › MCP Server.")
            }
        }
        exit(0)
    }

    enum Outcome {
        case reply(Data)
        case noReply
        case unreachable
        /// The endpoint answered with a non-2xx status.
        case failed(Int)
    }

    /// What an HTTP answer means for the client: a body to pass on, nothing (a notification's 202),
    /// or a failure the client must hear about rather than wait on.
    static func outcome(status: Int, body: Data?) -> Outcome {
        switch status {
        case 200 where body?.isEmpty == false: return .reply(body!)
        case 200..<300: return .noReply
        default: return .failed(status)
        }
    }

    static func post(_ line: String, to endpoint: URL) -> Outcome {
        var request = URLRequest(url: endpoint, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = Data(line.utf8)
        var outcome = Outcome.unreachable
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if let status = (response as? HTTPURLResponse)?.statusCode { outcome = Self.outcome(status: status, body: data) }
            done.signal()
        }.resume()
        done.wait()
        return outcome
    }

    /// A request (one with an id) gets a JSON-RPC error saying why it got no answer; a notification
    /// gets nothing.
    static func relayError(_ line: String, _ message: String) {
        guard let id = requestID(line) else { return }
        let error: [String: Any] = ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": message]]
        if let data = try? JSONSerialization.data(withJSONObject: error) { write(data) }
    }

    /// Starts the app this binary belongs to: the bundle when it runs from one, else (a debug
    /// build) the bare executable, detached.
    static func launchApp() {
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.arguments = [MCPServer.launchArgument]
            NSWorkspace.shared.openApplication(at: bundle, configuration: config)
        } else {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
            process.arguments = [MCPServer.launchArgument]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
        }
    }

    static func appIsRunning() -> Bool {
        let me = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().standardizedFileURL
        let pid = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.contains {
            $0.processIdentifier != pid && $0.executableURL?.resolvingSymlinksInPath().standardizedFileURL == me
        }
    }

    static func requestID(_ line: String) -> Any? {
        let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
        guard let id = message?["id"], !(id is NSNull) else { return nil }
        return id
    }

    static func write(_ data: Data) {
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}
