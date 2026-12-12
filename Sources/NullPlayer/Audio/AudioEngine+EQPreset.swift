import Foundation
import NullPlayerCore

extension AudioEngine {
    /// Sets the bands from the classic ten's gains, each clamped to ±12 dB and remapped onto the
    /// engine's band layout: what a skin that thinks in Winamp's ten bands writes (WMP's
    /// `eq.gainLevels`, a preset it picks).
    func setClassicEQ(bands: [Float]) {
        let clamped = bands.map { max(-12, min(12, $0)) }
        let remapped = EQBandRemapper.remap(gains: clamped, from: .classic10, to: eqConfiguration)
        for (band, gain) in remapped.enumerated() { setEQBand(band, gain: gain) }
        NotificationCenter.default.post(name: .eqChangedOutsideEqualizer, object: self)
    }

    /// The built-in preset the EQ is set to, as `EQPreset.apply(to:)` sets it (within 0.05 dB); nil
    /// for a curve none makes. For a skin's preset read-out (AIMP's `prvEqualizer.Preset`).
    func matchingEQPreset() -> EQPreset? {
        let preamp = getPreamp()
        let gains = (0..<eqConfiguration.bandCount).map { getEQBand($0) }
        return EQPreset.allPresets.first { preset in
            abs(preamp - preset.clampedPreamp) < 0.05
                && zip(preset.engineBands(for: eqConfiguration), gains).allSatisfy { abs($0 - $1) < 0.05 }
        }
    }
}

extension EQPreset {
    /// The preamp clamped to ±12 dB, as the engine takes it.
    var clampedPreamp: Float { Float(max(-12, min(12, preamp))) }

    /// The bands clamped to ±12 dB and remapped from the classic ten onto `configuration`'s bands,
    /// as the engine holds them.
    func engineBands(for configuration: EQConfiguration) -> [Float] {
        EQBandRemapper.remap(gains: bands.map { max(-12, min(12, $0)) }, from: .classic10, to: configuration)
    }

    /// Sets `engine` to this preset: its preamp, clamped to ±12 dB, and its bands, read as the classic
    /// ten (`AudioEngine.setClassicEQ`). For a skin whose script or menu picks a preset by index (WMP's
    /// `eq.currentPreset`); turning the EQ on is the caller's.
    func apply(to engine: AudioEngine) {
        engine.setPreamp(clampedPreamp)
        engine.setClassicEQ(bands: bands)
    }
}

extension Notification.Name {
    /// Posted by the engine's whole-EQ setters (preamp, on/off, a classic curve, so presets, skin
    /// scripts and the MCP `eq` tool), so an open Equalizer window reloads its sliders from the
    /// engine (M106). Single-band drags do not post: the slider being dragged already shows them. An
    /// AIMP skin's band slider posts it itself (`AIMPSkinAudioEngineHost`), as the window's slider is not the one dragged.
    static let eqChangedOutsideEqualizer = Notification.Name("EQChangedOutsideEqualizer")
}
