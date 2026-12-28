import Foundation

/// Finds the Plex players on the LAN (Plexamp, Caldera) with GDM, Plex's own discovery: each player
/// answers a UDP search on port 32412 with its name, HTTP port and capabilities. The search runs on
/// the main thread; `devices` can be read from any.
final class PlexPlayerDiscovery {
    private static let port: UInt16 = 32412
    private static let searchAddresses = ["239.0.0.250", "255.255.255.255"]
    private static let search = Data("M-SEARCH * HTTP/1.0\r\n\r\n".utf8)
    /// UDP is lossy, so each `start()` asks several times before it gives up on a player.
    private static let searchTimes: [TimeInterval] = [0, 1, 2]
    private static let answerDeadline: TimeInterval = 3

    private let lock = NSLock()
    private var found: [CastDevice] = []
    private(set) var devices: [CastDevice] {
        get { lock.withLock { found } }
        set { lock.withLock { found = newValue } }
    }
    private var lastSeen: [String: Date] = [:]
    private var readSource: DispatchSourceRead?
    private var lastSearch = Date.distantPast

    /// Searches, again if it is already listening. A search still waiting for answers is not repeated.
    func start() {
        guard Thread.isMainThread else { return DispatchQueue.main.async { self.start() } }
        if readSource == nil {
            guard let source = openSocket() else { return }
            readSource = source
        } else if Date().timeIntervalSince(lastSearch) < Self.answerDeadline {
            return
        }
        search()
    }

    func stop() {
        guard Thread.isMainThread else { return DispatchQueue.main.async { self.stop() } }
        readSource?.cancel()
        readSource = nil
    }

    private func openSocket() -> DispatchSourceRead? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            NSLog("PlexPlayerDiscovery: could not open a socket: %d", errno)
            return nil
        }
        var broadcast: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.readReply(from: fd) }
        // Closed here and not after `cancel()`, which is asynchronous.
        source.setCancelHandler { close(fd) }
        source.resume()
        return source
    }

    private func search() {
        guard let source = readSource else { return }
        let started = Date()
        lastSearch = started
        for delay in Self.searchTimes {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak source] in
                guard let self, let source, self.readSource === source else { return }
                self.sendSearch(on: Int32(source.handle))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerDeadline) { [weak self, weak source] in
            guard let self, let source, self.readSource === source else { return }
            self.dropDevices(notSeenSince: started)
        }
    }

    /// A player that was quit says nothing; it only stops answering.
    private func dropDevices(notSeenSince start: Date) {
        let gone = devices.filter { lastSeen[$0.id] ?? .distantPast < start }
        guard !gone.isEmpty else { return }
        NSLog("PlexPlayerDiscovery: no answer from %@", gone.map(\.name).joined(separator: ", "))
        devices.removeAll(where: gone.contains)
        CastManager.postNotificationOnMain(name: CastManager.devicesDidChangeNotification)
    }

    private func sendSearch(on fd: Int32) {
        for address in Self.searchAddresses {
            var destination = sockaddr_in()
            destination.sin_family = sa_family_t(AF_INET)
            destination.sin_port = Self.port.bigEndian
            inet_pton(AF_INET, address, &destination.sin_addr)
            let sent = Self.search.withUnsafeBytes { bytes in
                withUnsafePointer(to: &destination) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if sent < 0 { NSLog("PlexPlayerDiscovery: search to %@ failed: %d", address, errno) }
        }
    }

    private func readReply(from fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 4096)
        var sender = sockaddr_in()
        var senderLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = withUnsafeMutablePointer(to: &sender) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(fd, &buffer, buffer.count, 0, $0, &senderLength)
            }
        }
        guard count > 0, let reply = String(bytes: buffer[0..<count], encoding: .utf8) else { return }
        var address = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &sender.sin_addr, &address, socklen_t(INET_ADDRSTRLEN))
        guard let device = Self.device(fromReply: reply, address: String(cString: address)) else { return }

        lastSeen[device.id] = Date()
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            // Equal ids compare equal, so the fields that can change are checked one by one.
            let known = devices[index]
            guard known.name != device.name || known.address != device.address || known.port != device.port else { return }
            devices[index] = device
        } else {
            NSLog("PlexPlayerDiscovery: found %@ (%@)", device.name, device.modelName ?? "unknown product")
            devices.append(device)
        }
        devices.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        CastManager.postNotificationOnMain(name: CastManager.devicesDidChangeNotification)
    }

    /// The player a GDM reply describes, or nil for one that can't be handed a play queue
    /// (a video app, an old Plexamp), which could be listed but never play.
    static func device(fromReply reply: String, address: String) -> CastDevice? {
        var headers: [String: String] = [:]
        for line in reply.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let capabilities = (headers["protocol-capabilities"] ?? "").split(separator: ",")
        guard headers["content-type"] == "plex/media-player",
              capabilities.contains("playqueues-creation"),
              let identifier = headers["resource-identifier"], !identifier.isEmpty,
              let port = headers["port"].flatMap(Int.init), (1...65535).contains(port) else { return nil }
        return CastDevice(id: "plexPlayer:\(identifier)", name: headers["name"] ?? address, type: .plexPlayer,
                          address: address, port: port, manufacturer: "Plex", modelName: headers["product"])
    }
}
