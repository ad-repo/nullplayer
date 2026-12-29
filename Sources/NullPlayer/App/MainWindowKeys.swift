import AppKit

/// The main window's keyboard shortcuts, shared by the Modern main window, an Audion face and a
/// Sonique skin: space
/// toggles play, Return stops, the arrows seek 5 s and step the volume, z x c v b are the transport,
/// s and r toggle shuffle and repeat, and l, e and p toggle the library, equalizer and playlist.
/// While a video plays, its own player takes play, stop and seek.
@MainActor
enum MainWindowKeys {
    /// Performs the key's action, or answers false for a key that has none. A chord with ⌘, ⌥ or ⌃
    /// is none of these keys: ⌘Z, ⌘C and ⌘V are Undo, Copy and Paste, never previous, pause and stop.
    static func perform(_ event: NSEvent) -> Bool {
        guard !isChord(event) else { return false }
        let audioEngine = WindowManager.shared.audioEngine

        switch event.keyCode {
        case 49: // Space - play/pause
            togglePlayPause()

        case 123, 124, 125, 126:
            return performArrow(event)

        case 36: // Return - stop
            if WindowManager.shared.isVideoActivePlayback {
                WindowManager.shared.stopVideo()
            } else {
                audioEngine.stop()
            }

        default:
            switch event.characters {
            case "z": audioEngine.previous()
            case "x": audioEngine.play()
            case "c": audioEngine.pause()
            case "v": audioEngine.stop()
            case "b": audioEngine.next()
            case "s": audioEngine.shuffleEnabled.toggle()
            case "r": audioEngine.repeatEnabled.toggle()
            case "l": WindowManager.shared.togglePlexBrowser()
            case "e": WindowManager.shared.toggleEqualizer()
            case "p": WindowManager.shared.togglePlaylist()
            default: return false
            }
        }
        return true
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
