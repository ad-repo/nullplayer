import Foundation

/// A form's part in the player, read from its name, whatever prefix or suffix the skin gives it
/// (`TA2066_PlaylistWindow`, `PLWin`, `RX80_MusicLibraryFrame`, `EqualizerFrame`). One place
/// reads form names: what NullPlayer window stands for it, what a key bound to its `Visible` opens
/// (`opens`) and whether that window is open (`WindowStand.flag`, the host's window flags), and a
/// companion's title and side.
/// AIMP's role names are case-sensitive; the title and side read the skin's own names (`EQForm`,
/// `LSpeaker`), which are no role.
enum AIMPFormRole: Equatable {
    case main, menu, equalizer, visualization, info, lyrics, miniPlayer, tray, dropWheel, quickFileInfo, playlist, library, other

    /// The main form's name, which every AIMP 4 and 5 skin uses (its document is `AIMPMainForm.xml`).
    static let mainForm = "AIMPMainForm"
    /// AIMP's Mini Player, a form of its own beside the main one (no `master`): AIMP 5.40 shows it in
    /// place of the player minimized to the tray ("Show the Mini Player on minimizing to tray", its
    /// English strings), and its `RestoreFromTray` key brings the player back.
    static let miniPlayerForm = "TrayControl"

    init(_ name: String) {
        switch name {
        case Self.mainForm: self = .main
        case Self.miniPlayerForm: self = .miniPlayer
        // A skin-drawn menu window (AIMP-Cassette's, TC-MR2's).
        case "Menu": self = .menu
        case let n where n.contains("Equalizer"): self = .equalizer
        case let n where n.contains("Visualization"): self = .visualization
        case let n where n.contains("InfoFrame") || n.contains("InfoBox"): self = .info
        case let n where n.contains("Lyrics"): self = .lyrics
        case let n where n.contains("TrayControl"): self = .tray
        case let n where n.contains("DropWheel"): self = .dropWheel
        case let n where n.contains("QFI"): self = .quickFileInfo
        case let n where n.contains("Playlist") || n == "PLWin": self = .playlist
        case let n where n.contains("MusicLibrary"): self = .library
        default: self = .other
        }
    }

    /// A form NullPlayer keeps a window for: the action that opens it, and the window whose being open
    /// the player reports.
    struct WindowStand: Equatable, Sendable {
        let opens: AIMPAction
        let flag: OpenFlag
    }

    /// Which of the player's window flags a stand-in reads.
    enum OpenFlag: Equatable, Sendable {
        case playlist, library, equalizer, visualization, lyrics

        func isOpen(in player: AIMPSkinPlayerSnapshot) -> Bool {
            switch self {
            case .playlist: return player.playlistVisible
            case .library: return player.libraryVisible
            case .equalizer: return player.equalizerVisible
            case .visualization: return player.visualizationVisible
            case .lyrics: return player.lyricsVisible
            }
        }
    }

    /// What each role is, in one switch: the window NullPlayer keeps for it, what a key bound to its
    /// `Visible` opens where it keeps none, and whether NullPlayer's own window stands in for it.
    private struct Traits {
        let stand: WindowStand?
        let opensWithoutStand: AIMPSkinTarget.Kind?
        let isNullPlayers: Bool
    }

    private var traits: Traits {
        func stand(_ opens: AIMPAction, _ flag: OpenFlag, nullPlayers: Bool = false) -> Traits {
            Traits(stand: WindowStand(opens: opens, flag: flag), opensWithoutStand: nil, isNullPlayers: nullPlayers)
        }
        func other(opens: AIMPSkinTarget.Kind? = nil, nullPlayers: Bool = false) -> Traits {
            Traits(stand: nil, opensWithoutStand: opens, isNullPlayers: nullPlayers)
        }
        switch self {
        case .playlist: return stand(.playlistShow, .playlist)
        case .library: return stand(.mainShowMusicLibrary, .library)
        case .equalizer: return stand(.equalizerShow, .equalizer)
        case .visualization: return stand(.visualizationShow, .visualization, nullPlayers: true)
        case .lyrics: return stand(.lyricsShow, .lyrics, nullPlayers: true)
        // A skin-drawn menu window (AIMP-Cassette's, TC-MR2's) opens NullPlayer's menu; a form that shows
        // file info opens it.
        case .menu: return other(opens: .menu(nil), nullPlayers: true)
        case .info: return other(opens: .action(.playableFileShowFileInfoAtCursor), nullPlayers: true)
        case .tray, .dropWheel, .quickFileInfo: return other(nullPlayers: true)
        case .main, .miniPlayer, .other: return other()
        }
    }

    /// The window NullPlayer keeps for the form, if it keeps one: AIMP's own windows the skin does not
    /// draw (the playlist, library, equalizer, visualization, lyrics).
    var windowStand: WindowStand? { traits.stand }

    /// What a key bound to the form's `Visible` does where NullPlayer has the window (`windowStand`); a
    /// skin-drawn menu window (AIMP-Cassette's, TC-MR2's) opens NullPlayer's menu, and a form that
    /// shows file info opens it. Nil for a form the skin draws.
    var opens: AIMPSkinTarget.Kind? {
        if let stand = windowStand { return .action(stand.opens) }
        return traits.opensWithoutStand
    }

    /// A readable name for a form a skin gave no `DisplayName` (`PLWin`, `EQForm`,
    /// `Amplifier_Window`), for the context menu: a list AIMP has its own word for, else the name's
    /// words without Window, Form or Frame.
    static func title(ofForm name: String, role: AIMPSkin.Companion.Role) -> String {
        if name == miniPlayerForm { return "Mini Player" }
        switch role {
        case .playlist: return "Playlist"
        case .library: return "Music Library"
        case .other: break
        }
        let lower = name.lowercased()
        for (keys, title) in [(["equalizer", "eqform", "eqwin"], "Equalizer"), (["cover"], "Cover Art"),
                              (["speaker", "boxes"], "Speakers"), (["visual"], "Visualization")]
            where keys.contains(where: lower.contains) {
            return title
        }
        // `Amplifier_Window` → Amplifier, `MusicLightWindow` → Music Light, `Win_1` → Window 1.
        let spaced = name.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        let words = spaced.split(separator: " ").filter { !["window", "win", "form", "frame"].contains($0.lowercased()) }
        guard !words.isEmpty else { return name }
        let title = words.joined(separator: " ")
        return words.allSatisfy { $0.allSatisfy(\.isNumber) } ? "Window " + title : title
    }

    /// The side of the deck a companion opens on when neither `Schema.xml` nor the layout says:
    /// left and right speakers beside it (`LSpeaker`, `SpeakerRightWindow`), anything else below.
    static func side(ofForm name: String) -> AIMPSkin.Companion.Placement {
        let lower = name.lowercased()
        return lower.contains("left") || name.hasPrefix("LSpeaker") ? .left
            : lower.contains("right") || name.hasPrefix("RSpeaker") ? .right : .below
    }

    /// Whether a companion is a speaker cabinet, which, as tall as the deck or taller, stands level
    /// with its bottom (`AIMPSkin.Companion.origin`).
    static func isSpeaker(_ name: String) -> Bool { name.lowercased().contains("speaker") }

    /// Windows NullPlayer shows its own of, so the skin's form is not opened: the info and lyrics
    /// windows, the visualization, the tray's other panels (`TrayControlFlow`), the drop wheel, quick
    /// file info, and the skin-drawn menu (NullPlayer's menu stands in).
    var isNullPlayers: Bool { traits.isNullPlayers }
}
