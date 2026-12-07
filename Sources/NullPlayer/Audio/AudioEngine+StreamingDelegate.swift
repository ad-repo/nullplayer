import AVFoundation
import AppKit
import Accelerate
import CoreAudio
import AudioToolbox
import AudioStreaming
import NullPlayerCore
import ObjCExceptionCatcher

// MARK: - StreamingAudioPlayerDelegate

extension AudioEngine: StreamingAudioPlayerDelegate {
    func streamingPlayerDidChangeState(_ state: AudioPlayerState) {
        // The player reports on a later main-queue turn than the call that caused it. By then a
        // local track or a film may own playback (`isStreamingPlayback` is cleared), and a report
        // from the stream left behind is not the engine's state: switching from a stream to a
        // local file left the engine stopped while the file played.
        guard isStreamingPlayback else { return }

        // During crossfade, ignore stopped/error from the outgoing player
        // to prevent corrupting playback state mid-crossfade
        if isCrossfading {
            switch state {
            case .stopped, .error:
                NSLog("AudioEngine: Ignoring streaming state %@ during crossfade", String(describing: state))
                return
            default:
                break
            }
        }
        
        // Map AudioStreaming state to our PlaybackState
        switch state {
        case .playing:
            streamingPlaybackConfirmed = true
            self.state = .playing
            playbackStartDate = Date()
            suspendedLocalPlaybackClockForSleep = false
            isSeekingStreaming = false  // Clear seeking flag on successful playback
        case .paused:
            streamingPlaybackConfirmed = false
            self.state = .paused
        case .stopped:
            guard !isLoadingNewStreamingTrack else {
                NSLog("AudioEngine: Ignoring streaming stopped state during track switch")
                return
            }
            streamingPlaybackConfirmed = false
            self.state = .stopped
            isSeekingStreaming = false
            // Cancel any pending reset work item
            streamingSeekResetWorkItem?.cancel()
            streamingSeekResetWorkItem = nil
        case .error:
            NSLog("AudioEngine: Streaming player entered error state")
            streamingPlaybackConfirmed = false
            // Signal the error BEFORE flipping to .stopped so observers can tell
            // this apart from a natural end-of-playlist stop (the didSet on `state`
            // fires audioEngineDidChangeState(.stopped) synchronously below).
            delegate?.audioEngineDidEncounterPlaybackError()
            self.state = .stopped
            isSeekingStreaming = false
            // Cancel any pending seeks and reset work items
            streamingSeekWorkItem?.cancel()
            streamingSeekWorkItem = nil
            streamingSeekResetWorkItem?.cancel()
            streamingSeekResetWorkItem = nil
        default:
            // bufferingStart, bufferingEnd, ready, etc. - don't change our state
            break
        }
    }
    
    func streamingPlayerDidFinishPlaying() {
        // Handle track completion - advance to next track
        // Note: We call trackDidFinish() directly instead of handlePlaybackComplete()
        // because the streaming player's state change callback (.stopped) fires BEFORE
        // this callback, so self.state is already .stopped by the time we get here.
        //
        // IMPORTANT: When loading a new track, the old track's EOF callback fires
        // even though we intentionally stopped it. The isLoadingNewStreamingTrack flag
        // is set before stopping and cleared after the new track starts.
        guard !isLoadingNewStreamingTrack else {
            NSLog("AudioEngine: Ignoring EOF during track switch")
            return
        }
        
        // During crossfade, the outgoing streaming player fires EOF - ignore it
        // (the crossfade handles the transition via completeStreamingCrossfade)
        guard !isCrossfading else {
            NSLog("AudioEngine: Ignoring streaming EOF during crossfade")
            return
        }
        
        // For radio streams, don't advance - let RadioManager handle reconnection
        if RadioManager.shared.isActive {
            NSLog("AudioEngine: Radio stream ended - delegating to RadioManager for reconnect")
            RadioManager.shared.streamDidDisconnect(error: nil)
            return
        }
        
        NSLog("AudioEngine: Streaming track finished, advancing playlist")
        trackDidFinish()
    }
    
    func streamingPlayerDidUpdateSpectrum(_ levels: [Float]) {
        // Forward spectrum data from streaming player to delegate
        spectrumData = levels
        delegate?.audioEngineDidUpdateSpectrum(levels)
        NotificationCenter.default.post(
            name: .audioSpectrumDataUpdated,
            object: self,
            userInfo: ["spectrum": levels]
        )
    }
    
    func streamingPlayerDidUpdatePCM(_ samples: [Float]) {
        // Forward PCM data from streaming player for projectM visualization
        // Copy samples into pcmData, adjusting size as needed
        let copyCount = min(samples.count, pcmData.count)
        for i in 0..<copyCount {
            pcmData[i] = samples[i]
        }
        // Zero out remainder if samples is smaller
        for i in copyCount..<pcmData.count {
            pcmData[i] = 0
        }

        // Post notification for low-latency visualization
        // Use pcmData (not samples) to ensure consistency with stored property
        pcmUserInfo["pcm"] = pcmData
        pcmUserInfo["sampleRate"] = pcmSampleRate
        NotificationCenter.default.post(
            name: .audioPCMDataUpdated,
            object: self,
            userInfo: pcmUserInfo
        )
    }

    func streamingPlayerDidUpdateStereoPCM(left: [Float], right: [Float], sampleRate: Double) {
        // Forward stereo PCM data from streaming player for analysis
        NotificationCenter.default.post(
            name: .audioStereoPCMDataUpdated,
            object: self,
            userInfo: [
                "left": left,
                "right": right,
                "sampleRate": sampleRate
            ]
        )
    }

    func streamingPlayerDidUpdateFullStereoPCM(left: [Float], right: [Float], sampleRate: Double) {
        // Forward full-rate stereo PCM data from streaming player for analysis
        NotificationCenter.default.post(
            name: .audioStereoPCMFullDataUpdated,
            object: self,
            userInfo: [
                "left": left,
                "right": right,
                "sampleRate": sampleRate
            ]
        )
    }

    func streamingPlayerDidDetectFormat(sampleRate: Int, channels: Int) {
        // The first audio buffer, not `.playing`, is what proves a stream connected: AudioStreaming
        // reports `.playing` for an address that never answers. Counted there, a queue of dead
        // streams reset the failure streak on each one and a repeating queue never ended, and a
        // dead station reset `RadioManager`'s reconnect count on each attempt and never failed.
        consecutiveTrackLoadFailures = 0
        if RadioManager.shared.isActive {
            RadioManager.shared.streamDidConnect()
        }
        // Update current track with format info detected from the stream
        // This fills in sample rate for Plex tracks which don't have it in metadata
        guard let track = currentTrack else { return }
        applyFormatUpdates([track.id: Track.Format(sampleRate: sampleRate, channels: channels)])
    }
    
    func streamingPlayerDidEncounterError(_ error: AudioPlayerError) {
        // Handle streaming errors gracefully
        // The error callback fires BEFORE the state changes to .error
        // so we handle recovery here

        // AudioStreaming fires this delegate method multiple times for a single error.
        // If a refresh is already in-flight for this track, suppress duplicate callbacks.
        if let identity = currentTrack?.streamingServiceIdentity,
           staleStreamingRefreshRetriedServiceIdentity == identity {
            NSLog("AudioEngine: Ignoring duplicate streaming error - %@", String(describing: error).redactingSensitiveURLQueryItems)
            return
        }

        NSLog("AudioEngine: Streaming error - %@", String(describing: error).redactingSensitiveURLQueryItems)

        // Check if this is a radio stream - let RadioManager handle reconnection
        if RadioManager.shared.isActive {
            NSLog("AudioEngine: Radio stream error - delegating to RadioManager for reconnect")
            RadioManager.shared.streamDidDisconnect(error: error)
            return
        }

        let errorDescription = String(describing: error).redactingSensitiveURLQueryItems
        if Self.shouldAttemptStreamingURLRefreshAfterError(
            track: currentTrack,
            isRadioActive: RadioManager.shared.isActive,
            previouslyRetriedServiceIdentity: staleStreamingRefreshRetriedServiceIdentity
        ), let failingTrack = currentTrack,
           let retryIdentity = failingTrack.streamingServiceIdentity,
           currentIndex >= 0 {
            staleStreamingRefreshRetriedServiceIdentity = retryIdentity
            NSLog("AudioEngine: attempting one-time stream URL refresh for '%@'", failingTrack.title)

            Task { [weak self] in
                guard let self else { return }
                if let refreshedTrack = await StreamingTrackResolver.resolve(failingTrack),
                   refreshedTrack.url.path != failingTrack.url.path {
                    await MainActor.run {
                        if let row = self.replaceTrack(id: failingTrack.id, with: refreshedTrack), self.currentIndex == row {
                            self.loadTrack(at: row)
                        }
                    }
                } else {
                    // Resolve returned nil or the same file path — token refresh won't help
                    // (file is corrupt or permanently unavailable). Advance to next track.
                    await MainActor.run {
                        self.handleStreamingErrorFallback(error, errorDescription: errorDescription)
                    }
                }
            }
            return
        }

        handleStreamingErrorFallback(error, errorDescription: errorDescription)
    }

    /// A stream that produced no audio within `timeout` of starting. A radio station goes to
    /// `RadioManager`, whose reconnect ends in its own `.failed` state.
    func streamingPlayerDidFailToConnect(after timeout: TimeInterval) {
        guard isStreamingPlayback, let track = currentTrack else { return }
        let error = URLError(.timedOut, userInfo: [
            NSLocalizedDescriptionKey: "The stream didn\u{2019}t answer within \(Int(timeout)) seconds."
        ])
        if RadioManager.shared.isActive {
            RadioManager.shared.streamDidDisconnect(error: error)
            return
        }
        failStreamingTrack(track, error: error, reason: "no answer from the stream")
    }

    private func handleStreamingErrorFallback(_ error: AudioPlayerError, errorDescription: String) {
        let isPacketTableError = errorDescription.contains("packet table")
            || errorDescription.contains("streamParseBytesFailure")
        let isCodecError = errorDescription.contains("codecError")
        guard isPacketTableError || isCodecError else { return }
        if isPacketTableError {
            NSLog("AudioEngine: M4A parsing error - file may not be optimized for streaming")
        } else {
            NSLog("AudioEngine: Codec error - file is corrupt or unplayable, advancing")
        }
        // AudioStreaming repeats the error; the first one clears `currentTrack`, so the rest stop here.
        guard let track = currentTrack else { return }
        failStreamingTrack(track, error: error, reason: "format not supported for streaming")
    }

    /// A stream that cannot play fails as a file that will not open does: the readout says so and,
    /// half a second later so it can be read, the queue moves on, ending on the "can't be played"
    /// alert when nothing is left. A Stop or a track selection in that half second moves the token
    /// and cancels the advance.
    private func failStreamingTrack(_ track: Track, error: Error, reason: String) {
        stopPlaybackOnError()
        notifyTrackLoadFailure(track: track, error: error, message: "Cannot play: \(track.title) (\(reason))")
        let userRequest = UserPlayRequestFailure(failure: TrackLoadFailure(track: track, error: error),
                                                 fileIsMissing: false)
        let token = deferredLocalTrackLoadToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.deferredLocalTrackLoadToken == token, self.state == .stopped else { return }
            self.advancePastFailedTrack(at: self.currentIndex, userRequest: userRequest)
        }
    }
    
    func streamingPlayerDidReceiveMetadata(_ metadata: [String: String]) {
        // Forward ICY metadata to RadioManager for radio streams
        if RadioManager.shared.isActive {
            RadioManager.shared.streamDidReceiveMetadata(metadata)
        }
    }
}
