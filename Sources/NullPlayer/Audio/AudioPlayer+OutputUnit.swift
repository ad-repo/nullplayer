import AVFoundation
import AudioStreaming

extension AudioPlayer {
    /// AudioStreaming's hardware output unit, held in its internal `player` property and reached by
    /// reflection. Nil if a later AudioStreaming renames that property, or while it is still the bare
    /// placeholder: `init` creates the unit through a completion handler that has been measured to run
    /// synchronously, on the caller's thread, so the unit is there by the time `init` returns.
    var outputUnit: AVAudioUnit? {
        let unit = Mirror(reflecting: self).children.first { $0.label == "player" }?.value as? AVAudioUnit
        return unit?.audioComponentDescription.componentType == kAudioUnitType_Output ? unit : nil
    }
}
