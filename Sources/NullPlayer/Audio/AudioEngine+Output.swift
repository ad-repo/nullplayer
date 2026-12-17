import AVFoundation
import CoreAudio
import AudioToolbox
import NullPlayerCore
import Foundation

extension AudioEngine {
    // MARK: - Volume Normalization
    
    /// Analyze audio file and apply normalization gain asynchronously.
    /// Uses a separate file handle so playback startup stays responsive.
    func analyzeAndApplyNormalization(file: AVAudioFile, generation: Int? = nil) {
        guard volumeNormalizationEnabled else {
            normalizationGain = 1.0
            applyNormalizationGain()
            return
        }

        let source = LocalAudioFile.analysisSource(of: file)
        let analysisURL = source.backingURL
        let sourceURL = source.sourceURL
        let expectedGeneration = generation ?? playbackGeneration
        normalizationGain = 1.0
        applyNormalizationGain()

        normalizationAnalysisToken &+= 1
        let token = normalizationAnalysisToken

        deferredIOQueue.async { [weak self, source] in
            guard let self else { return }
            NSLog("Normalization: starting analysis for '%@'", analysisURL.lastPathComponent)
            let analysisStart = CFAbsoluteTimeGetCurrent()
            do {
                var openElapsed: CFAbsoluteTime = 0
                let (peakDB, rmsDB) = try source.withFile { analysisFile in
                    openElapsed = CFAbsoluteTimeGetCurrent() - analysisStart
                    NSLog("Normalization: opened '%@' in %.3fs", analysisURL.lastPathComponent, openElapsed)
                    return self.analyzeAudioLevels(file: analysisFile)
                }
                let totalElapsed = CFAbsoluteTimeGetCurrent() - analysisStart
                NSLog("Normalization: analysis for '%@' complete in %.3fs total (open=%.3fs)", analysisURL.lastPathComponent, totalElapsed, openElapsed)
                let gain = self.calculateNormalizationGain(peakDB: peakDB, rmsDB: rmsDB)

                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    guard self.normalizationAnalysisToken == token,
                          self.volumeNormalizationEnabled,
                          self.playbackGeneration == expectedGeneration,
                          self.currentTrack?.url == sourceURL,
                          !self.isStreamingPlayback else { return }
                    self.normalizationGain = gain
                    self.applyNormalizationGain()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    guard self.normalizationAnalysisToken == token,
                          self.currentTrack?.url == sourceURL else { return }
                    NSLog("Normalization: analysis skipped for '%@': %@", analysisURL.lastPathComponent, error.localizedDescription.redactingSensitiveURLQueryItems)
                    self.normalizationGain = 1.0
                    self.applyNormalizationGain()
                }
            }
        }
    }

    private func calculateNormalizationGain(peakDB: Float, rmsDB: Float) -> Float {
        // Calculate gain needed to reach target loudness
        // Use RMS as a rough estimate of perceived loudness
        let gainNeededDB = targetLoudnessDB - rmsDB

        // Limit the gain to prevent excessive boost or cut
        // Max boost: +12 dB, Max cut: -12 dB
        let clampedGainDB = max(-12.0, min(12.0, gainNeededDB))

        // Also ensure we don't clip - reduce gain if peaks would exceed 0 dB
        let peakAfterGain = peakDB + clampedGainDB
        let finalGainDB: Float
        if peakAfterGain > -0.5 {
            // Would clip, reduce gain to leave 0.5 dB headroom
            finalGainDB = clampedGainDB - (peakAfterGain + 0.5)
        } else {
            finalGainDB = clampedGainDB
        }

        let gain = pow(10.0, finalGainDB / 20.0)
        NSLog("Normalization: peak=%.1fdB, rms=%.1fdB, gain=%.1fdB (%.2fx)",
              peakDB, rmsDB, finalGainDB, gain)
        return gain
    }
    
    /// Analyze audio file and return (peak dB, RMS dB)
    private func analyzeAudioLevels(file: AVAudioFile) -> (Float, Float) {
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(min(file.length, Int64(format.sampleRate * 30)))  // Analyze up to 30 seconds
        
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return (0, -20)  // Default values if analysis fails
        }
        
        // Save current position
        let savedPosition = file.framePosition
        file.framePosition = 0
        
        do {
            let readStart = CFAbsoluteTimeGetCurrent()
            try file.read(into: buffer)
            let readElapsed = CFAbsoluteTimeGetCurrent() - readStart
            NSLog("Normalization: read %d frames (%.1fs audio) from '%@' in %.3fs",
                  frameCount, Double(frameCount) / format.sampleRate,
                  file.url.lastPathComponent, readElapsed)
        } catch {
            file.framePosition = savedPosition
            return (0, -20)
        }
        
        // Restore position
        file.framePosition = savedPosition
        
        guard let channelData = buffer.floatChannelData else {
            return (0, -20)
        }
        
        let frameLength = Int(buffer.frameLength)
        let channelCount = Int(format.channelCount)
        
        var peak: Float = 0
        var sumSquares: Float = 0
        var sampleCount: Int = 0
        
        for channel in 0..<channelCount {
            for frame in 0..<frameLength {
                let sample = abs(channelData[channel][frame])
                peak = max(peak, sample)
                sumSquares += sample * sample
                sampleCount += 1
            }
        }
        
        let rms = sqrt(sumSquares / Float(max(1, sampleCount)))
        
        // Convert to dB (avoid log of 0)
        let peakDB = peak > 0 ? 20 * log10(peak) : -96
        let rmsDB = rms > 0 ? 20 * log10(rms) : -96
        
        return (peakDB, rmsDB)
    }
    
    /// Apply the current normalization gain to the player
    func applyNormalizationGain() {
        // Apply combined volume + normalization to mainMixerNode
        // This is AFTER the visualization tap, so spectrum is volume-independent
        let finalVolume = max(0, min(1, volume * normalizationGain * outputFades.gain))
        engine.mainMixerNode.outputVolume = finalVolume
        
        // Note: playerNode stays at unity (1.0) for volume-independent visualization
        // Note: For streaming, normalization is not applied (would require re-analysis)
    }
    
    // MARK: - Equalizer
    
    /// Set EQ band gain (-12 to +12 dB)
    func setEQBand(_ band: Int, gain: Float) {
        guard band >= 0 && band < activeEQConfiguration.bandCount else { return }
        let clampedGain = max(-12, min(12, gain))
        eqNode.bands[band].gain = clampedGain
        // Keep the canonical curve exact, so a later layout switch restores it without remapping.
        canonicalGains[activeEQConfiguration.name]?[band] = clampedGain
        // Sync to streaming player
        streamingPlayer?.setEQBand(band, gain: clampedGain)
    }

    /// Get EQ band gain
    func getEQBand(_ band: Int) -> Float {
        guard band >= 0 && band < activeEQConfiguration.bandCount else { return 0 }
        return eqNode.bands[band].gain
    }

    /// Replace every layout's gains with a saved session's and apply the active one. A layout the
    /// session never used is seeded from one it did, the same way `applyEQLayout` seeds it.
    func restoreEQGains(_ gainsByLayout: [String: [Float]]) {
        canonicalGains = [:]
        for layout in EQConfiguration.persistedLayouts {
            if let gains = gainsByLayout[layout.name], gains.count == layout.bandCount {
                canonicalGains[layout.name] = gains
            }
        }
        let active = activeEQConfiguration
        if let source = EQConfiguration.persistedLayouts.first(where: { canonicalGains[$0.name] != nil }) {
            seedGainsIfUnused(active, from: source)
        }
        programEQNode(for: active)
        syncEQToStreamingPlayer()
        if let crossfadeStreamingPlayer {
            syncEQToStreamingPlayer(crossfadeStreamingPlayer)
        }
    }
    
    /// Set preamp gain (-12 to +12 dB)
    func setPreamp(_ gain: Float) {
        let clampedGain = max(-12, min(12, gain))
        eqNode.globalGain = clampedGain
        // Sync to streaming player
        streamingPlayer?.setPreamp(clampedGain)
        NotificationCenter.default.post(name: .eqChangedOutsideEqualizer, object: self)
    }
    
    /// Get preamp gain
    func getPreamp() -> Float {
        return eqNode.globalGain
    }
    
    /// Enable/disable equalizer
    func setEQEnabled(_ enabled: Bool) {
        eqNode.bypass = !enabled
        // Sync to streaming player
        streamingPlayer?.setEQEnabled(enabled)
        NotificationCenter.default.post(name: .eqChangedOutsideEqualizer, object: self)
    }
    
    /// Check if equalizer is enabled
    func isEQEnabled() -> Bool {
        return !eqNode.bypass
    }
    
    // MARK: - Output Device
    
    /// Set the output device for audio playback
    /// - Parameter deviceID: The Core Audio device ID, or nil for system default
    /// - Returns: true if successful, false otherwise
    @discardableResult
    func setOutputDevice(_ deviceID: AudioDeviceID?) -> Bool {
        // Get the actual device ID to use
        let targetDeviceID: AudioDeviceID
        if let deviceID = deviceID {
            targetDeviceID = deviceID
        } else {
            // Use system default
            guard let defaultID = AudioOutputManager.shared.getDefaultOutputDeviceID() else {
                NSLog("AudioEngine: Failed to get default output device")
                return false
            }
            targetDeviceID = defaultID
        }
        
        // Get the audio unit from the output node
        guard let outputUnit = engine.outputNode.audioUnit else {
            NSLog("AudioEngine: Failed to get output audio unit")
            return false
        }
        
        // Set the output device on the audio unit
        var deviceIDCopy = targetDeviceID
        let status = AudioUnitSetProperty(
            outputUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceIDCopy,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        
        if status != noErr {
            NSLog("AudioEngine: Failed to set output device: %d", status)
            return false
        }
        
        currentOutputDeviceID = deviceID
        
        // Update the AudioOutputManager's selection
        AudioOutputManager.shared.selectDevice(deviceID)
        
        // Save device UID for restoration on next launch
        if let deviceID = deviceID,
           let device = AudioOutputManager.shared.outputDevices.first(where: { $0.id == deviceID }) {
            UserDefaults.standard.set(device.uid, forKey: "selectedOutputDeviceUID")
            NSLog("AudioEngine: Saved output device preference: %@ (%@)", device.name, device.uid)
        } else {
            // System default - clear the preference
            UserDefaults.standard.removeObject(forKey: "selectedOutputDeviceUID")
            NSLog("AudioEngine: Cleared output device preference (using system default)")
        }
        
        // The AVAudioEngineConfigurationChange notification will fire if the format changed,
        // and handleAudioConfigChange will rebuild the audio graph and resume playback
        
        return true
    }
    
    /// Get the current output device
    func getCurrentOutputDevice() -> AudioOutputDevice? {
        guard let deviceID = currentOutputDeviceID else { return nil }
        return AudioOutputManager.shared.outputDevices.first { $0.id == deviceID }
    }
}
