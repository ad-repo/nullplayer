import Foundation

extension CastManager {
    /// Joins Sonos rooms, by name, onto `coordinator`, which is already casting. Best effort: a room
    /// that fails must not tear down the working cast, so each failure comes back as a warning.
    /// Names are deduped without case and the coordinator's own name is dropped.
    func groupSonosRooms(_ names: [String], onto coordinator: CastDevice) async -> [String] {
        var seen = Set([coordinator.name.lowercased()])
        let rooms = names.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        guard !rooms.isEmpty else { return [] }
        guard coordinator.type == .sonos else {
            return ["multi-room grouping is only supported for Sonos; ignoring \(rooms.joined(separator: ", "))"]
        }
        let sonosDevices = discoveredDevices.filter { $0.type == .sonos }
        var warnings: [String] = []
        for roomName in rooms {
            guard let room = sonosDevices.first(where: { $0.name.caseInsensitiveCompare(roomName) == .orderedSame }) else {
                warnings.append("Sonos room '\(roomName)' not found")
                continue
            }
            do {
                try await joinSonosToGroup(zoneUDN: room.id, coordinatorUDN: coordinator.id)
            } catch {
                warnings.append("failed to group '\(roomName)': \(error.localizedDescription.redactingSensitiveURLQueryItems)")
            }
        }
        return warnings
    }
}
