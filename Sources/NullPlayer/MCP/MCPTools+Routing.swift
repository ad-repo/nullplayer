import AppKit
import NullPlayerCore

/// devices, route: where the audio comes out — this Mac's outputs, or a Sonos, Chromecast or
/// DLNA device through `CastManager`.
extension MCPTools {
    static var routing: [MCPTool] { [devices, route] }

    /// A device or output as `devices` lists it: its bare name (what `route {to:}` matches), the
    /// label shown with its type and ✓, and what it is.
    struct DeviceRow {
        let name: String
        let label: String
        let target: MCPRefTarget
    }

    /// Every target, this Mac first, the current one marked. Waits up to 3 s for discovery the
    /// first time, since cast devices answer a moment after `startDiscovery`.
    @MainActor
    static func targets() async -> [DeviceRow] {
        let cast = CastManager.shared
        cast.startDiscovery()
        for _ in 0..<30 where cast.discoveredDevices.isEmpty {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let casting = cast.activeSession?.device.id
        let output = engine.currentOutputDeviceID
        var rows = [DeviceRow(name: "This Mac", label: "This Mac\(casting == nil ? " ✓" : "")", target: .thisMac)]
        rows += AudioOutputManager.shared.outputDevices.map {
            DeviceRow(name: $0.name, label: "output · \($0.name)\(casting == nil && $0.id == output ? " ✓" : "")", target: .output($0))
        }
        rows += cast.discoveredDevices.map {
            DeviceRow(name: $0.name, label: "\($0.type.rawValue) · \($0.name)\($0.id == casting ? " ✓" : "")", target: .cast($0))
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
        let names = all.map(\.name)
        guard let index = MCPMatch.best(to, in: names) else {
            let near = MCPMatch.suggestions(to, in: names)
            throw MCPToolError("No device \"\(to)\"." + (near.isEmpty ? " Call devices {} to list them." : " Did you mean: \(near.joined(separator: ", "))?"))
        }
        return (all[index].label, all[index].target)
    }

    static let devices = MCPTool(
        name: "devices",
        description: "Speakers, TVs and audio outputs to play on; ✓ marks the current one. Then route {to:...}. Example: devices {}",
        readOnly: true
    ) { args in
        try MCPRefs.list(await targets().map { ($0.label, $0.target) }, args: args, empty: "No outputs found.")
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
        case .thisMac, .output:
            if cast.activeSession != nil { await cast.stopCasting() }
            if case .output(let device) = picked.target {
                guard engine.setOutputDevice(device.id) else { throw MCPToolError("\(device.name) would not open.") }
            }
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
