import XCTest

/// The audio engine is one type split across `Audio/AudioEngine*.swift` (M106). Swift's `private`
/// stops at the file, so every member those files share is visible to the whole app. This test is
/// the boundary the compiler cannot draw: code outside the engine's files may use only the members
/// in `api`, and may read but never write the state in `readOnlyState`.
final class AudioEngineBoundaryTests: XCTestCase {
    /// What the rest of the app may use. Add a member only when it is meant to be called from
    /// outside the engine; an engine helper (`trackDidFinish`, `loadTrack(at:)`, the gapless and
    /// Sweet Fades state) belongs behind one of these instead.
    static let api: Set<String> = [
        "ShuffleMode", "SortCriteria", "addBeatConsumer", "addFullStereoConsumer", "addMagnitudesConsumer",
        "addSpectrumConsumer", "addStereoConsumer", "addWaveformConsumer",
        "appendFiles", "appendTracks", "applyEQLayout",
        "audioSpectrumDataUpdated", "balance", "beatsNeeded", "canonicalGains",
        "castDeviceDidSkip", "castPlaybackDidEndNaturally", "clearPlaylist", "containingFolderIsPresent",
        "currentIndex", "currentOutputDeviceID", "currentTime", "currentTrack", "duration", "publishCastRow",
        "eqConfiguration", "eqProfileController", "fillPlaceholders", "flushActiveRadioSession", "fullStereoNeeded",
        "gaplessPlaybackEnabled", "getEQBand", "getPreamp", "initializeCastPlayback",
        "insertTracksAfterCurrent", "isAnyCastingActive", "isAudioCastRoutingActive",
        "isCastingActive", "isEQEnabled", "isHeadless", "isLoadable", "isLoading", "isStreamingPlayback", "lastReportedTime",
        "loadFiles", "loadFolder", "loadTracks", "magnitudesNeeded", "matchingEQPreset", "moveTrack", "moveTracks",
        "next", "nextAlbum", "pause", "pauseCastPlayback", "pauseFadeEnabled", "play", "playNow", "playTrack",
        "playableCurrentRow", "playbackSpeed", "playlist", "playlistVersion", "previous", "previousAlbum", "queuePlaylist", "readPlaybackSnapshot", "rejoinCast", "removeBeatConsumer",
        "removeFullStereoConsumer", "removeMagnitudesConsumer", "removeSpectrumConsumer",
        "removeStereoConsumer", "removeTrack", "removeWaveformConsumer", "repeatEnabled", "repeatsCastQueue",
        "replaceTrack", "resetCastTime", "restoreEQGains", "resumeCastPlayback", "reversePlaylist",
        "seek", "seekBy", "setClassicEQ", "setEQBand", "setEQEnabled", "setOutputDevice",
        "setPlaybackSpeed", "setPlaylistTracks", "setPreamp", "setTuningEnabled",
        "setTuningOffsetCents", "setTuningPreset", "shuffleEnabled", "shuffleMode", "shufflePlaylist",
        "skipTracks", "sortPlaylist", "spectrumData", "spectrumNeeded", "startCastPlayback",
        "state", "stereoNeeded", "stop", "stopCastPlayback", "stopCount", "stopLocalForCasting",
        "sweetFadeDuration", "sweetFadeEnabled", "sweetFadeOutOnly", "tracksForCueOrSibling",
        "tuningController", "upcomingIndices", "updateCastPosition", "videoTrackDidEnd", "volume",
        "volumeNormalizationEnabled", "wmpWOWController", "soundEffectsController"
    ]

    /// Engine state the rest of the app reads but never writes. The engine's own changes to it also
    /// notify the UI, report to the servers and reset gapless and fade state; a write from outside
    /// skips all of that.
    static let readOnlyState: Set<String> = [
        "canonicalGains", "currentIndex", "currentOutputDeviceID", "currentTrack",
        "isStreamingPlayback", "lastReportedTime", "pcmData", "pcmSampleRate", "playlist",
        "spectrumData", "state"
    ]

    private static let sourceRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/NullPlayer")

    // ponytail: the engine is recognised by its variable's name; one held under another name
    // escapes. Widen `receiver` if a caller does that.
    private static let receiver = #"\b(?:engine|audioEngine|resolvedAudioEngine|AudioEngine)\??\."#
    private static let member = try! NSRegularExpression(pattern: receiver + #"([A-Za-z_][A-Za-z0-9_]*)"#)
    private static let write = try! NSRegularExpression(pattern: receiver + "(" + readOnlyState.joined(separator: "|") + ")"
        + #"(?:\s*[-+*/]?=(?!=)|\.(?:append|insert|remove\w*|sort|swapAt|reverse|shuffle)\b|\s*\[[^\]]*\]\s*=(?!=))"#)
    private static let declaration = try! NSRegularExpression(pattern:
        #"^    (?:@\w+ )*(private\(set\) |private |fileprivate )?(?:override )?(?:static )?(?:lazy )?(?:func|var|let|struct|enum|class|typealias) ([A-Za-z_][A-Za-z0-9_]*)"#)

    private static func isEngineFile(_ url: URL) -> Bool {
        url.deletingLastPathComponent().lastPathComponent == "Audio" && url.lastPathComponent.hasPrefix("AudioEngine")
    }

    private static func swiftFiles() -> [URL] {
        let all = FileManager.default.enumerator(at: sourceRoot, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? []
        return all.filter { $0.pathExtension == "swift" }
    }

    private static func lines(of url: URL) -> [Substring] {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false)
    }

    /// Every member the engine's files declare without `private`.
    static func engineMembers() -> Set<String> {
        var names = Set<String>()
        for file in swiftFiles() where isEngineFile(file) {
            for line in lines(of: file) {
                let text = String(line), range = NSRange(text.startIndex..., in: text)
                guard let match = declaration.firstMatch(in: text, range: range),
                      match.range(at: 1).location == NSNotFound
                        || text[Range(match.range(at: 1), in: text)!] == "private(set) " else { continue }
                names.insert(String(text[Range(match.range(at: 2), in: text)!]))
            }
        }
        return names
    }

    /// The uses in `text` that cross the boundary, one description each.
    static func violations(in text: String, engineMembers: Set<String>) -> [String] {
        var found: [String] = []
        for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let code = String(line.components(separatedBy: "//")[0])
            let range = NSRange(code.startIndex..., in: code)
            for match in member.matches(in: code, range: range) {
                let name = String(code[Range(match.range(at: 1), in: code)!])
                if engineMembers.contains(name), !api.contains(name) { found.append("line \(number + 1): uses `\(name)`") }
            }
            for match in write.matches(in: code, range: range) {
                found.append("line \(number + 1): writes `\(code[Range(match.range(at: 1), in: code)!])`")
            }
        }
        return found
    }

    func testCodeOutsideTheEngineUsesOnlyItsAPI() {
        let members = Self.engineMembers()
        XCTAssertGreaterThan(members.count, 200, "no engine members read; is the source root right?")
        var violations: [String] = []
        for file in Self.swiftFiles() where !Self.isEngineFile(file) {
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            violations += Self.violations(in: text, engineMembers: members).map { "\(file.lastPathComponent) \($0)" }
        }
        XCTAssertEqual(violations, [], "Engine-only members used outside Audio/AudioEngine*.swift. Call the engine's API instead, or add the member to `api` if it is meant to be public.")
    }

    /// A renamed or deleted member must leave the lists, or they stop describing the engine.
    func testListsNameRealEngineMembers() {
        let members = Self.engineMembers()
        XCTAssertEqual(Self.api.subtracting(members), [])
        XCTAssertEqual(Self.readOnlyState.subtracting(members), [])
    }

    func testScannerFlagsHelpersAndWritesButNotTheAPI() {
        let members: Set = ["trackDidFinish", "play", "currentTrack", "playlist", "state"]
        let text = """
            engine.trackDidFinish()
            WindowManager.shared.audioEngine.currentTrack = track
            engine.playlist.append(track)
            audioEngine?.playlist[0] = track
            engine.play()
            if engine.currentTrack == track, engine.state != .stopped {}
            // engine.trackDidFinish() in a comment
            """
        XCTAssertEqual(Self.violations(in: text, engineMembers: members), [
            "line 1: uses `trackDidFinish`", "line 2: writes `currentTrack`",
            "line 3: writes `playlist`", "line 4: writes `playlist`",
        ])
    }
}
