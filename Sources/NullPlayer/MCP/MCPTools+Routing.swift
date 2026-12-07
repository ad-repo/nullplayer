import AppKit
import NullPlayerCore

/// devices, route: where the audio comes out — this Mac's outputs, or a Sonos, Chromecast or
/// DLNA device through `CastManager`.
extension MCPTools {
    static var routing: [MCPTool] { [devices, route] }

    /// Every target, this Mac first, the current one marked. Waits up to 3 s for discovery the
    /// first time, since cast devices answer a moment after `startDiscovery`.
    @MainActor
    static func targets() async -> [(label: String, target: MCPRefTarget)] {
        let cast = CastManager.shared
        cast.startDiscovery()
        for _ in 0..<30 where cast.discoveredDevices.isEmpty {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let casting = cast.activeSession?.device.id
        let output = engine.currentOutputDeviceID
        var rows: [(label: String, target: MCPRefTarget)] = [("This Mac\(casting == nil ? " ✓" : "")", .thisMac)]
        rows += AudioOutputManager.shared.outputDevices.map {
            ("output · \($0.name)\(casting == nil && $0.id == output ? " ✓" : "")", .output($0))
        }
        rows += cast.discoveredDevices.map {
            ("\($0.type.rawValue) · \($0.name)\($0.id == casting ? " ✓" : "")", .cast($0))
        }
        return rows
    }

    /// The device a model named: a name (fuzzy), a ref from devices {}, or "this mac".
    @MainActor
    static func target(named to: String) async throws -> (label: String, target: MCPRefTarget) {
        if let ref = Int(to.trimmingCharacters(in: CharacterSet(charactersIn: "# "))) {
            return try MCPRefs.target(ref)
        }
        if ["this mac", "mac", "local", "computer", "here", "this computer"].contains(MCPMatch.normalize(to)) {
            return ("This Mac", .thisMac)
        }
        let all = await targets()
        // Match the bare name, not the "type · name ✓" label.
        let names = all.map { $0.label.components(separatedBy: " · ").last!.replacingOccurrences(of: " ✓", with: "") }
        guard let index = MCPMatch.best(to, in: names) else {
            let near = MCPMatch.suggestions(to, in: names)
            throw MCPToolError("No device \"\(to)\"." + (near.isEmpty ? " Call devices {} to list them." : " Did you mean: \(near.joined(separator: ", "))?"))
        }
        return all[index]
    }

    static let devices = MCPTool(
        name: "devices",
        description: "Speakers, TVs and audio outputs to play on; ✓ marks the current one. Then route {to:...}. Example: devices {}",
        readOnly: true
    ) { args in
        try MCPText.page(await targets(), args: args, empty: "No outputs found.")
    }

    static let route = MCPTool(
        name: "route",
        description: "Send playback to a device or output by name or ref; \"this mac\" stops casting. Example: route {to:\"Living Room\"}",
        params: [
            .init(name: "to", kind: .string, description: "Device name, ref, or \"this mac\"", required: true),
            .init(name: "rooms", kind: .string, description: "Sonos only: more rooms to group, comma-separated"),
        ]
    ) { args in
        let to = try args.required("to", hint: "a device name from devices {}, or \"this mac\".")
        let picked = try await target(named: to)
        let cast = CastManager.shared
        var notes: [String] = []
        switch picked.target {
        case .thisMac:
            if cast.activeSession != nil { await cast.stopCasting() }
        case .output(let device):
            if cast.activeSession != nil { await cast.stopCasting() }
            guard engine.setOutputDevice(device.id) else { throw MCPToolError("\(device.name) would not open.") }
        case .cast(let device):
            guard engine.currentTrack != nil else {
                throw MCPToolError("Nothing is playing. Start something with play, then route to \(device.name).")
            }
            try await cast.castCurrentTrack(to: device)
            let rooms = args.string("rooms")?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
            notes = await cast.groupSonosRooms(rooms, onto: device)
            await settle { cast.isCasting }
        default:
            throw MCPToolError("\(picked.label) is not a device. Call devices {} and pass one of its rows.")
        }
        return (notes.map { "Note: \($0)" } + [statusLine()]).joined(separator: "\n")
    }
}
