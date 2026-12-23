import AVFoundation
import AudioStreaming

/// Points AudioStreaming's hardware output unit at a Core Audio device.
///
/// AudioStreaming (1.4.4) renders its engine offline and plays the result through its own
/// `kAudioUnitSubType_DefaultOutput` unit, held in the internal `AudioPlayer.player`, and has no
/// output-device API, so a stream follows the macOS default output whatever the Output menu says.
/// Without the unit (see `AudioPlayer.outputUnit`) this logs and streams use the macOS default;
/// `StreamingAudioPlayer` routes again on `.playing`, in case a release creates the unit later.
enum StreamOutputRouting {
    static func route(_ player: AudioPlayer, to deviceID: AudioDeviceID) {
        guard let unit = player.outputUnit else {
            NSLog("StreamOutputRouting: AudioStreaming's output unit not found; streams use the macOS default output")
            return
        }

        var current = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        if AudioUnitGetProperty(unit.audioUnit, kAudioOutputUnitProperty_CurrentDevice,
                                kAudioUnitScope_Global, 0, &current, &size) == noErr,
           current == deviceID { return }

        var target = deviceID
        let status = AudioUnitSetProperty(unit.audioUnit, kAudioOutputUnitProperty_CurrentDevice,
                                          kAudioUnitScope_Global, 0, &target,
                                          UInt32(MemoryLayout<AudioDeviceID>.size))
        NSLog("StreamOutputRouting: Output device %u -> %u (status %d)", current, deviceID, status)
    }
}
