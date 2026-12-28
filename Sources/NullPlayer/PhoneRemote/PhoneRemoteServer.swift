import FlyingFox
import Foundation

/// Serves the phone remote: one web page, and the small JSON API it calls, on every network interface so a
/// phone at home can reach it. Off until switched on. A listener of its own: `LocalMediaServer` runs only
/// while casting and has no key, and `MCPServer` stays reachable from this Mac alone.
@MainActor
final class PhoneRemoteServer {
    static let shared = PhoneRemoteServer()

    nonisolated static let enabledKey = "phoneRemoteEnabled"
    nonisolated static let portKey = "phoneRemotePort"
    nonisolated static let pairingKeyKey = "phoneRemotePairingKey"
    nonisolated static let defaultPort: UInt16 = 8767

    private var server: HTTPServer?
    private var serverTask: Task<Void, Never>?

    var isRunning: Bool { server != nil }

    /// The menu's switch, kept across launches. On without `isRunning` when the port could not be had.
    var isAllowed = UserDefaults.standard.bool(forKey: PhoneRemoteServer.enabledKey) {
        didSet {
            switchChanges += 1
            UserDefaults.standard.set(isAllowed, forKey: Self.enabledKey)
        }
    }

    /// Counts the switch's changes. A start that ends after one was asked for by an earlier switching on, and
    /// its result is not the switch's any more: `isAllowed` can be on again for the start after it.
    private(set) var switchChanges = 0

    static var port: UInt16 {
        let stored = UserDefaults.standard.integer(forKey: portKey)
        return (1...65535).contains(stored) ? UInt16(stored) : defaultPort
    }

    // MARK: - Pairing

    /// The key the QR code carries. Every request for the player's state or a command must show it.
    static var pairingKey: String {
        if let key = UserDefaults.standard.string(forKey: pairingKeyKey), !key.isEmpty { return key }
        return renewPairingKey()
    }

    /// A new key: every phone paired so far is refused until it scans the new code.
    @discardableResult
    static func renewPairingKey() -> String {
        let key = (0..<4).map { _ in String(format: "%08x", UInt32.random(in: .min ... .max)) }.joined()
        UserDefaults.standard.set(key, forKey: pairingKeyKey)
        return key
    }

    /// What the QR code says. The key is the fragment, which a browser keeps to itself: it is in no request
    /// line. It stays in the address, so a bookmark or a Home Screen icon is paired too.
    static var pairingURL: URL? {
        guard let address = NetworkInterfaceResolver.discoverLocalIPv4Address() else { return nil }
        return URL(string: "http://\(address):\(port)/#\(pairingKey)")
    }

    // MARK: - Running

    func startIfWanted() {
        guard isAllowed else { return }
        Task {
            do { try await start() } catch {
                NSLog("PhoneRemoteServer: could not start: %@", error.localizedDescription)
            }
        }
    }

    /// Returns once the page can be opened; throws when the port cannot be had. Does nothing once started, or
    /// while the switch is off: a start is asked for in a `Task`, and the switch can go off before it runs.
    func start() async throws {
        guard isAllowed, server == nil else { return }
        let port = Self.port
        let server = HTTPServer(address: try sockaddr_in.inet(ip4: "0.0.0.0", port: port),
                                // A cold search of every server can pass FlyingFox's 15 s, as it can for `MCPServer`.
                                timeout: 60,
                                handler: ClosureHTTPHandler { await PhoneRemoteAPI.respond(to: $0, key: Self.pairingKey) })
        // Set before the first `await`, so a second call meanwhile finds it.
        self.server = server
        let listening = Task { try await server.waitUntilListening(timeout: 3) }
        var failure: Error?
        serverTask = Task {
            do { try await server.run() } catch {
                failure = error
                if !Task.isCancelled { NSLog("PhoneRemoteServer: stopped: %@", error.localizedDescription) }
            }
            // A taken port ends the run at once; nothing is left to wait for.
            listening.cancel()
            // A stopped server may already have a successor.
            if self.server === server { self.server = nil }
        }
        do {
            try await listening.value
            NSLog("PhoneRemoteServer: listening on port %d", Int(port))
        } catch {
            if self.server === server { stop() }
            // A run that failed also ended the wait, whose own error says only that.
            throw failure ?? error
        }
    }

    func stop() {
        serverTask?.cancel()
        serverTask = nil
        server = nil
    }
}
