/// AIMP's vocabulary for the Playback ▸ Effects: a skin's pins and knobs name each effect's provider.
extension SoundEffect {
    /// AIMP's name for this effect's provider (`prvEcho`), which a skin's pins and knobs use.
    var wireName: String {
        switch self {
        case .echo: "prvEcho"
        case .reverb: "prvReverb"
        case .flanger: "prvFlanger"
        case .chorus: "prvChorus"
        }
    }

    init?(wireName: String) {
        guard let effect = Self.allCases.first(where: { $0.wireName == wireName }) else { return nil }
        self = effect
    }
}
