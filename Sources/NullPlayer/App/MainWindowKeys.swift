import AppKit

/// The main window's keyboard shortcuts, shared by every skin family but Classic: space
/// toggles play, Return stops, the arrows seek 5 s and step the volume, z x c v b are the transport,
/// s and r toggle shuffle and repeat, and l, e and p toggle the library, equalizer and playlist.
/// While a video plays, its own player takes play, stop and seek.
@MainActor
enum MainWindowKeys {
    /// What a key does to the playback. A `.wal` or `.wmz` skin sends it through its own host, as its
    /// buttons do.
    enum Transport: Equatable {
        case playPause, previous, play, pause, stop, next, shuffle, `repeat`
        /// Return: the playing video, else the song. `stop`, V's, is the song alone.
        case stopPlaying
    }

    /// What a key other than an arrow does.
    enum Command: Equatable {
        case transport(Transport), library, equalizer, playlist
    }

    /// Performs the key's action, or answers false for a key that has none. A chord with ⌘, ⌥ or ⌃
    /// is none of these keys: ⌘Z, ⌘C and ⌘V are Undo, Copy and Paste, never previous, pause and stop.
    static func perform(_ event: NSEvent) -> Bool {
        guard !isChord(event) else { return false }
        return performArrow(event) || performCommand(event, transport: performTransport)
    }

    /// Performs the action of a key other than an arrow, its playback half through `transport`; false
    /// for an arrow (`performArrow`), a chord, or any other key.
    static func performCommand(_ event: NSEvent, transport: (Transport) -> Void) -> Bool {
        switch command(for: event) {
        case .transport(let action): transport(action)
        case .library: WindowManager.shared.togglePlexBrowser()
        case .equalizer: WindowManager.shared.toggleEqualizer()
        case .playlist: WindowManager.shared.togglePlaylist()
        case nil: return false
        }
        return true
    }

    static func command(for event: NSEvent) -> Command? {
        guard !isChord(event) else { return nil }
        switch event.keyCode {
        case 49: return .transport(.playPause)    // Space
        case 36: return .transport(.stopPlaying)  // Return
        default: break
        }
        switch event.characters {
        case "z": return .transport(.previous)
        case "x": return .transport(.play)
        case "c": return .transport(.pause)
        case "v": return .transport(.stop)
        case "b": return .transport(.next)
        case "s": return .transport(.shuffle)
        case "r": return .transport(.repeat)
        case "l": return .library
        case "e": return .equalizer
        case "p": return .playlist
        default: return nil
        }
    }

    private static func performTransport(_ action: Transport) {
        let audioEngine = WindowManager.shared.audioEngine
        switch action {
        case .playPause: togglePlayPause()
        case .previous: audioEngine.previous()
        case .play: audioEngine.play()
        case .pause: audioEngine.pause()
        case .stopPlaying where WindowManager.shared.isVideoActivePlayback: WindowManager.shared.stopVideo()
        case .stop, .stopPlaying: audioEngine.stop()
        case .next: audioEngine.next()
        case .shuffle: audioEngine.shuffleEnabled.toggle()
        case .repeat: audioEngine.repeatEnabled.toggle()
        }
    }

    /// The arrows: ← and → seek 5 s (the playing video's player while one plays), ↓ and ↑ step the
    /// volume 5%. Answers false for any other key, and for a ⌘-arrow: those are the visualization
    /// keys (`VisualizationKey`), never seek or volume, even in a window with nothing to visualize.
    static func performArrow(_ event: NSEvent) -> Bool {
        guard !event.modifierFlags.contains(.command) else { return false }
        let audioEngine = WindowManager.shared.audioEngine
        switch event.keyCode {
        case 123: // Left arrow - seek backward 5s
            if WindowManager.shared.isVideoActivePlayback {
                WindowManager.shared.skipVideoBackward(5)
            } else {
                audioEngine.seek(to: max(0, audioEngine.currentTime - 5))
            }
        case 124: // Right arrow - seek forward 5s
            if WindowManager.shared.isVideoActivePlayback {
                WindowManager.shared.skipVideoForward(5)
            } else {
                audioEngine.seek(to: min(audioEngine.duration, audioEngine.currentTime + 5))
            }
        case 125: stepVolume(-1) // Down arrow
        case 126: stepVolume(1)  // Up arrow
        default: return false
        }
        return true
    }

    /// Whether ⌘, ⌥ or ⌃ is held: such a key is a menu's or a window's own, not the player's.
    static func isChord(_ event: NSEvent) -> Bool {
        !event.modifierFlags.intersection([.command, .option, .control]).isEmpty
    }

    /// What an arrow key's press or a wheel's notch adds to the volume.
    static let volumeStep = 0.05

    /// Steps the volume 5% per step, clamped to 0…1.
    static func stepVolume(_ steps: Int) {
        guard steps != 0 else { return }
        let audioEngine = WindowManager.shared.audioEngine
        audioEngine.volume = min(1, max(0, audioEngine.volume + Float(Double(steps) * volumeStep)))
    }

    /// Space: the playing video's player, else the audio engine, plays or pauses.
    static func togglePlayPause() {
        let audioEngine = WindowManager.shared.audioEngine
        if WindowManager.shared.isVideoActivePlayback {
            WindowManager.shared.toggleVideoPlayPause()
        } else if audioEngine.state == .playing {
            audioEngine.pause()
        } else {
            audioEngine.play()
        }
    }
}
