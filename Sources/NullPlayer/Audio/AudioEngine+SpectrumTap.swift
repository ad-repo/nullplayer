import AVFoundation
import Accelerate
import Foundation

extension AudioEngine {
    func setupSpectrumAnalyzer() {
        // Create FFT setup
        fftSetup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fftSize), .FORWARD)
        
        // Note: The tap will be installed when loading a track with the correct format
        // Initial tap installation is deferred until we have an actual audio file
    }
    
    /// Install or reinstall the spectrum analyzer tap with the given format
    func installSpectrumTap(format: AVAudioFormat?) {
        // Remove existing tap if any
        // Tap on mixerNode (not playerNode) to capture BOTH players during crossfade
        mixerNode.removeTap(onBus: 0)
        
        // Install new tap on mixerNode - captures combined audio from both player nodes
        // This ensures visualization works during crossfade and regardless of which player is active
        mixerNode.installTap(onBus: 0, bufferSize: AVAudioFrameCount(fftSize), format: nil) { [weak self] buffer, _ in
            self?.processAudioBuffer(buffer)
        }
    }
    
    #if DEBUG
    private static let tracesTap = ProcessInfo.processInfo.environment["WINAMP_MODERN_VIS_GAPS"] != nil
    private static let tapTraceLock = NSLock()
    private static var tapTraceCounts: [Int: Int] = [:]
    private static var tapTraceReported: CFAbsoluteTime = 0
    private static func traceTapBuffer(frames: Int) {
        guard tracesTap else { return }
        tapTraceLock.lock()
        tapTraceCounts[frames, default: 0] += 1
        let now = CFAbsoluteTimeGetCurrent()
        guard now - tapTraceReported >= 1 else { return tapTraceLock.unlock() }
        let elapsed = tapTraceReported > 0 ? now - tapTraceReported : 1
        let counts = tapTraceCounts
        tapTraceCounts.removeAll(keepingCapacity: true)
        tapTraceReported = now
        tapTraceLock.unlock()
        let total = counts.values.reduce(0, +)
        let short = counts.filter { $0.key < 2_048 }.values.reduce(0, +)
        let shape = counts.sorted { $0.key < $1.key }
            .map { "\($0.key)x\($0.value)" }.joined(separator: " ")
        NSLog("%@", "WM-VIS-GAP tap buffers=\(total) rate=\(Int(Double(total) / elapsed))/s "
              + "short(<2048)=\(short) frames=[\(shape)]")
    }
    #endif

    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard spectrumNeeded || waveformNeeded || stereoNeeded || fullStereoNeeded || magnitudesNeeded
              || beatsNeeded else { return }
        guard let channelData = buffer.floatChannelData else { return }

        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }
        #if DEBUG
        // `WINAMP_MODERN_VIS_GAPS` — what the mixer tap actually delivers, once a second: how many
        // buffers, the frame lengths among them, and how many were too short to publish full-rate
        // stereo. `installTap(bufferSize:)` is a *request*, not a contract, and a consumer that
        // needs a whole 2048 frames silently gets nothing from a shorter one.
        Self.traceTapBuffer(frames: frameCount)
        #endif
        let channelCount = Int(buffer.format.channelCount)
        let bufferSampleRate = buffer.format.sampleRate

        if waveformNeeded {
            enqueueWaveformSamplesAndPost(
                channelData: channelData,
                channelCount: channelCount,
                frameCount: frameCount,
                sampleRate: bufferSampleRate
            )
        }

        // Publish stereo PCM data when needed (independent of spectrum)
        if stereoNeeded && frameCount >= 512 {
            let pcmSize = 512
            let pcmStride = frameCount / pcmSize
            // Extract and downsample left and right channels
            if channelCount == 1 {
                // Mono: duplicate to both channels
                for i in 0..<pcmSize {
                    let sample = channelData[0][i * pcmStride]
                    stereoPcmLeft[i] = sample
                    stereoPcmRight[i] = sample
                }
            } else {
                // Stereo: separate channels
                for i in 0..<pcmSize {
                    stereoPcmLeft[i] = channelData[0][i * pcmStride]
                    stereoPcmRight[i] = channelData[1][i * pcmStride]
                }
            }

            // Post notification with left/right copies
            let leftCopy = Array(stereoPcmLeft)
            let rightCopy = Array(stereoPcmRight)
            NotificationCenter.default.post(
                name: .audioStereoPCMDataUpdated,
                object: self,
                userInfo: [
                    "left": leftCopy,
                    "right": rightCopy,
                    "sampleRate": bufferSampleRate
                ]
            )
        }

        // Publish full-rate (undecimated) stereo PCM data when needed
        if fullStereoNeeded && frameCount >= 2048 {
            // Extract exactly 2048 samples from the buffer
            let pcmSize = 2048
            if channelCount == 1 {
                // Mono: duplicate to both channels
                for i in 0..<pcmSize {
                    let sample = channelData[0][i]
                    fullStereoPcmLeft[i] = sample
                    fullStereoPcmRight[i] = sample
                }
            } else {
                // Stereo: separate channels
                for i in 0..<pcmSize {
                    fullStereoPcmLeft[i] = channelData[0][i]
                    fullStereoPcmRight[i] = channelData[1][i]
                }
            }

            // Post notification with left/right copies
            let leftCopy = Array(fullStereoPcmLeft)
            let rightCopy = Array(fullStereoPcmRight)
            NotificationCenter.default.post(
                name: .audioStereoPCMFullDataUpdated,
                object: self,
                userInfo: [
                    "left": leftCopy,
                    "right": rightCopy,
                    "sampleRate": bufferSampleRate
                ]
            )
        }

        // The FFT runs when spectrum OR raw magnitudes are demanded; the 75-band spectrum
        // work below is gated separately by `spectrumNeeded` so an octave-only (magnitudes)
        // consumer does not pay for it.
        // The BPM readout and beats hear every sample, ahead of the FFT's slice and throttle.
        if spectrumNeeded || magnitudesNeeded || beatsNeeded {
            bpmDetector.process(channels: channelData, channelCount: channelCount,
                                frameCount: frameCount, sampleRate: bufferSampleRate,
                                postBeats: beatsNeeded)
        }
        guard spectrumNeeded || magnitudesNeeded, frameCount >= fftSize, let fftSetup = fftSetup else { return }

        // Throttle updates to 60Hz max to prevent memory buildup
        let now = CFAbsoluteTimeGetCurrent()
        let shouldUpdate = now - lastSpectrumUpdateTime >= spectrumUpdateInterval
        guard shouldUpdate else { return }
        lastSpectrumUpdateTime = now

        // Get audio samples (mono mix if stereo) - use pre-allocated buffer
        if channelCount == 1 {
            memcpy(&fftSamples, channelData[0], fftSize * MemoryLayout<Float>.size)
        } else {
            // Mix stereo to mono
            for i in 0..<fftSize {
                fftSamples[i] = (channelData[0][i] + channelData[1][i]) / 2.0
            }
        }


        // Store raw PCM data for waveform visualization (before windowing)
        // Downsample to 512 samples for efficient storage and lowest latency
        let pcmSize = 512
        let pcmStride = fftSize / pcmSize
        for i in 0..<pcmSize {
            fftPcmSamples[i] = fftSamples[i * pcmStride]
        }

        // Post notification for low-latency visualization (direct from audio tap)
        // Copy to avoid data races since we reuse the buffer
        let pcmCopy = Array(fftPcmSamples)
        pcmUserInfo["pcm"] = pcmCopy
        pcmUserInfo["sampleRate"] = bufferSampleRate
        NotificationCenter.default.post(
            name: .audioPCMDataUpdated,
            object: self,
            userInfo: pcmUserInfo
        )

        // Also store in property for legacy access - coalesce dispatches
        if !pendingPcmUpdate {
            pendingPcmUpdate = true
            let pcmForMain = pcmCopy
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.pendingPcmUpdate = false
                self.pcmSampleRate = bufferSampleRate
                self.pcmData = pcmForMain
            }
        }

        // Apply Hann window - use pre-allocated buffers
        vDSP_hann_window(&fftWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        vDSP_vmul(fftSamples, 1, fftWindow, 1, &fftSamples, 1, vDSP_Length(fftSize))
        
        // Perform FFT - use pre-allocated buffers
        // Zero out imagIn (realIn gets samples)
        memset(&fftImagIn, 0, fftSize * MemoryLayout<Float>.size)
        memcpy(&fftRealIn, &fftSamples, fftSize * MemoryLayout<Float>.size)
        
        vDSP_DFT_Execute(fftSetup, &fftRealIn, &fftImagIn, &fftRealOut, &fftImagOut)
        
        // Calculate magnitudes - use pre-allocated buffer
        for i in 0..<fftSize / 2 {
            fftMagnitudes[i] = sqrt(fftRealOut[i] * fftRealOut[i] + fftImagOut[i] * fftImagOut[i])
        }

        // Post raw linear magnitudes for octave band analysis (gated by magnitudesNeeded)
        if magnitudesNeeded {
            let magnitudesCopy = Array(fftMagnitudes.prefix(fftSize / 2))
            NotificationCenter.default.post(
                name: .audioFFTMagnitudesUpdated,
                object: self,
                userInfo: [
                    "magnitudes": magnitudesCopy,
                    "sampleRate": buffer.format.sampleRate,
                    "fftSize": fftSize
                ]
            )
        }

        // Everything below is the 75-band spectrum path; skip it for magnitudes-only consumers.
        guard spectrumNeeded else { return }

        // Convert to dB and normalize - use pre-allocated buffer
        var one: Float = 1.0
        vDSP_vdbcon(fftMagnitudes, 1, &one, &fftLogMagnitudes, 1, vDSP_Length(fftSize / 2), 0)
        
        // Map to 75 bands (classic skin-style) using logarithmic frequency mapping
        // Zero out pre-allocated buffer
        let bandCount = 75
        memset(&fftNewSpectrum, 0, bandCount * MemoryLayout<Float>.size)
        
        let minFreq: Float = 20
        let maxFreq: Float = 20000
        let sampleRate = Float(buffer.format.sampleRate)
        let binWidth = sampleRate / Float(fftSize)
        let normMode = spectrumNormalizationMode
        
        for band in 0..<bandCount {
            // Calculate band edges and center frequency
            let startFreq = minFreq * pow(maxFreq / minFreq, Float(band) / Float(bandCount))
            let endFreq = minFreq * pow(maxFreq / minFreq, Float(band + 1) / Float(bandCount))
            let centerFreq = sqrt(startFreq * endFreq)
            
            if normMode == .accurate {
                // Accurate mode - sum total power across all bins in band, then convert to dB
                // High freq bands have more bins, so total power scales with bandwidth
                let startBin = max(1, Int(startFreq / binWidth))
                let endBin = max(startBin, min(fftSize / 2 - 1, Int(endFreq / binWidth)))
                
                // Peak aggregation per band (BeSpec approach).
                // RMS averaging dilutes treble: a high-freq band with 80 mostly-empty bins
                // averages to near zero. Peak picks the loudest component, giving treble
                // equal standing with bass.
                var peakMag: Float = 0
                for bin in startBin...endBin {
                    if fftMagnitudes[bin] > peakMag { peakMag = fftMagnitudes[bin] }
                }

                // BeSpec calibration: HANN_CORRECTION (2.0) × energy-preserving FFT scale (1/√N).
                let bespecFactor: Float = 2.0 / sqrt(Float(fftSize))
                let calibratedMag = peakMag * bespecFactor
                let dB = 20.0 * log10(max(calibratedMag, 1e-10))

                let ceiling: Float = 0.0
                let floor: Float = -20.0
                let normalized = (dB - floor) / (ceiling - floor)
                
                fftNewSpectrum[band] = max(0, min(1.0, normalized))
            } else {
                // Adaptive/Dynamic modes - interpolate at center frequency
                let exactBin = centerFreq / binWidth
                let lowerBin = max(0, Int(exactBin))
                let upperBin = min(lowerBin + 1, fftSize / 2 - 1)
                let fraction = exactBin - Float(lowerBin)
                let interpMag = fftMagnitudes[lowerBin] * (1.0 - fraction) + fftMagnitudes[upperBin] * fraction
                
                // Apply bandwidth scaling and frequency weighting
                let bandMagnitude = interpMag * spectrumBandwidthScales[band]
                fftNewSpectrum[band] = bandMagnitude * spectrumFrequencyWeights[band]
            }
        }
        
        // Apply normalization based on selected mode
        switch normMode {
        case .accurate:
            // dB scaling already applied above - no additional processing needed
            break
            
        case .adaptive:
            // Global adaptive normalization - adapts to overall loudness
            // Preserves relative levels between frequency regions
            var globalPeak: Float = 0
            for i in 0..<bandCount {
                globalPeak = max(globalPeak, fftNewSpectrum[i])
            }
            
            if globalPeak > 0 {
                // Update global adaptive peak (slow rise, slower decay)
                if globalPeak > spectrumGlobalPeak {
                    spectrumGlobalPeak = spectrumGlobalPeak * 0.92 + globalPeak * 0.08
                } else {
                    spectrumGlobalPeak = spectrumGlobalPeak * 0.995 + globalPeak * 0.005
                }
                
                // Target reference level based on adaptive peak
                let targetReferenceLevel = max(spectrumGlobalPeak * 0.5, globalPeak * 0.3)
                
                // Smooth the reference level to prevent pulsing from max() jumps
                spectrumGlobalReferenceLevel = spectrumGlobalReferenceLevel * 0.85 + targetReferenceLevel * 0.15
                let referenceLevel = max(spectrumGlobalReferenceLevel, 0.001)
                
                // Normalize all bands using global reference
                for i in 0..<bandCount {
                    let normalized = min(1.0, fftNewSpectrum[i] / referenceLevel)
                    fftNewSpectrum[i] = pow(normalized, 0.5)  // Square root curve for dynamics
                }
            }
            
        case .dynamic:
            // Per-region normalization - best visual appeal for music
            // Each frequency region (bass, mid, treble) normalizes independently
            let regionRanges = [(0, 25), (25, 50), (50, 75)]  // bass, mid, treble
            
            for (regionIndex, (start, end)) in regionRanges.enumerated() {
                // Find peak in this region
                var regionPeak: Float = 0.0
                for i in start..<end {
                    regionPeak = max(regionPeak, fftNewSpectrum[i])
                }
                
                guard regionPeak > 0 else { continue }
                
                // Update adaptive peak for this region
                if regionPeak > spectrumRegionPeaks[regionIndex] {
                    spectrumRegionPeaks[regionIndex] = spectrumRegionPeaks[regionIndex] * 0.92 + regionPeak * 0.08
                } else {
                    spectrumRegionPeaks[regionIndex] = spectrumRegionPeaks[regionIndex] * 0.995 + regionPeak * 0.005
                }
                
                // Target reference level for this region
                let targetReferenceLevel = max(spectrumRegionPeaks[regionIndex] * 0.5, regionPeak * 0.3)
                
                // Smooth the reference level to prevent pulsing from max() jumps
                spectrumRegionReferenceLevels[regionIndex] = spectrumRegionReferenceLevels[regionIndex] * 0.85 + targetReferenceLevel * 0.15
                let referenceLevel = max(spectrumRegionReferenceLevels[regionIndex], 0.001)
                
                // Normalize bands in this region
                for i in start..<end {
                    let normalized = min(1.0, fftNewSpectrum[i] / referenceLevel)
                    fftNewSpectrum[i] = pow(normalized, 0.5)  // Square root curve
                }
            }
        }
        
        // Smooth with previous values (decay) and update on main thread.
        // Keep only the latest frame while one main-queue update is pending.
        let spectrumCopy = Array(fftNewSpectrum)
        var shouldScheduleSpectrumUpdate = false
        spectrumUpdateLock.lock()
        pendingSpectrumFrame = spectrumCopy
        if !spectrumUpdateScheduled {
            spectrumUpdateScheduled = true
            shouldScheduleSpectrumUpdate = true
        }
        spectrumUpdateLock.unlock()

        if shouldScheduleSpectrumUpdate {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.spectrumUpdateLock.lock()
                let spectrumFrame = self.pendingSpectrumFrame
                self.pendingSpectrumFrame = nil
                self.spectrumUpdateScheduled = false
                self.spectrumUpdateLock.unlock()

                guard let spectrumFrame else { return }
                for i in 0..<bandCount {
                    // Fast attack, smooth decay for all modes
                    if spectrumFrame[i] > self.spectrumData[i] {
                        self.spectrumData[i] = spectrumFrame[i]
                    } else {
                        self.spectrumData[i] = self.spectrumData[i] * 0.90 + spectrumFrame[i] * 0.10
                    }
                }
                self.delegate?.audioEngineDidUpdateSpectrum(self.spectrumData)
                NotificationCenter.default.post(
                    name: .audioSpectrumDataUpdated,
                    object: self,
                    userInfo: ["spectrum": self.spectrumData]
                )
            }
        }
    }

    private func enqueueWaveformSamplesAndPost(
        channelData: UnsafePointer<UnsafeMutablePointer<Float>>,
        channelCount: Int,
        frameCount: Int,
        sampleRate: Double
    ) {
        guard channelCount > 0 else { return }
        for i in 0..<frameCount {
            let left = channelData[0][i]
            let right = channelCount > 1 ? channelData[1][i] : left
            appendWaveformSample(left: left, right: right)
        }
        postAvailableWaveformChunks(sampleRate: sampleRate)
    }

    private func appendWaveformSample(left: Float, right: Float) {
        if waveformRingCount == waveformLeftRing.count {
            waveformRingReadIndex = (waveformRingReadIndex + 1) % waveformLeftRing.count
            waveformRingCount -= 1
        }

        waveformLeftRing[waveformRingWriteIndex] = left
        waveformRightRing[waveformRingWriteIndex] = right
        waveformRingWriteIndex = (waveformRingWriteIndex + 1) % waveformLeftRing.count
        waveformRingCount += 1
    }

    private func postAvailableWaveformChunks(sampleRate: Double) {
        let chunkSize = waveformLeftU8.count
        while waveformRingCount >= chunkSize {
            var index = waveformRingReadIndex
            for i in 0..<chunkSize {
                let leftInt = Int((waveformLeftRing[index] * 127.0) + 128.0)
                let rightInt = Int((waveformRightRing[index] * 127.0) + 128.0)
                waveformLeftU8[i] = UInt8(clamping: leftInt)
                waveformRightU8[i] = UInt8(clamping: rightInt)
                index += 1
                if index == waveformLeftRing.count {
                    index = 0
                }
            }

            waveformRingReadIndex = index
            waveformRingCount -= chunkSize

            waveformUserInfo["left"] = waveformLeftU8
            waveformUserInfo["right"] = waveformRightU8
            waveformUserInfo["sampleRate"] = sampleRate
            NotificationCenter.default.post(
                name: .audioWaveform576DataUpdated,
                object: self,
                userInfo: waveformUserInfo
            )
        }
    }
}
