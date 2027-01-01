import AudioToolbox
import Foundation

/// The sounds a skin's keys and dials make (skins.md § *Skin files*: `sound`, `soundUp`, `soundEnd`), each a short WAV in its
/// package, played over the music as the Mac plays its own interface sounds: at their volume, and off with them.
@MainActor
final class PlexampSkinSounds {
    /// The listener's Skin Sounds setting, on by default.
    nonisolated static let key = "plexampSkinSounds"
    /// Each sound made ready, by its path in the skin, and the paths that couldn't be made ready.
    private var sounds: [String: SystemSoundID] = [:]
    private var unplayable: Set<String> = []
    private static let limit = 1_024 * 1_024
    var playSound: (SystemSoundID) -> Void = { AudioServicesPlaySystemSound($0) }

    var package: PlexampSkinPackage? {
        didSet { letGo() }
    }

    isolated deinit { letGo() }

    private func letGo() {
        for id in sounds.values { AudioServicesDisposeSystemSoundID(id) }
        sounds = [:]
        unplayable = []
    }

    /// Plays the file `node` names by `property`, if it names one.
    func play(_ property: String, of node: PlexampNode) {
        guard UserDefaults.standard.bool(forKey: Self.key), let path = node.properties[property] as? String, !path.isEmpty else { return }
        let id: SystemSoundID
        if let made = sounds[path] { id = made } else if !unplayable.contains(path), let made = ready(path) {
            sounds[path] = made
            id = made
        } else {
            unplayable.insert(path)
            return
        }
        playSound(id)
    }

    /// System sounds are made from a file, and a skin's may be in a bundle: a copy is there only while it is read.
    private func ready(_ path: String) -> SystemSoundID? {
        guard let data = try? package?.file(path, limit: Self.limit) else { return nil }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("plexamp-sound-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: copy) }
        var id: SystemSoundID = 0
        guard (try? data.write(to: copy)) != nil, AudioServicesCreateSystemSoundID(copy as CFURL, &id) == kAudioServicesNoError else { return nil }
        return id
    }
}
