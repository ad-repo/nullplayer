import Foundation

extension AIMPSkinLayout {
    /// A key's frames, worked out from its picture and bindings alone (`keyFrames`), not from the
    /// pointer: the frames each state takes, the first frame of the state it shows, a frame never drawn,
    /// where it is hit, and whether a pressed key's picture is blank (its disabled look is its action's).
    /// `key` adds the pointer's state to them.
    struct KeyFrames {
        /// The frames each state takes, 0 where none.
        let perStateFrames: Int
        /// The first frame of the state it shows, 0 where it shows none.
        let stateFrame: Int
        /// The frame left over after its states', only a hit mask and never drawn; nil for none, or a blank one.
        let undrawnFrame: Int?
        /// Where it takes a click.
        let hit: Hit
        /// A pressed picture that is blank, of an AIMP action's key (its fourth frame is the disabled look).
        let disabledLook: Bool

        enum Hit: Equatable {
            /// On this frame's drawn pixels and nowhere else.
            case frame(Int)
            /// On the drawn pixels of the frame it shows first, and beside them where no key is under it.
            case picture
            case wholeRect
        }
    }

    /// `control`'s key frames: its `FramesPerState` runs (a switch's three, a button's `State` strips), the
    /// state its `State` picks (the action's when unbound), and where among its pictures it is hit.
    func keyFrames(_ control: AIMPSkinControl, _ key: AIMPControlClass.Key, image: AIMPSkinImage?) -> KeyFrames {
        let press = control.input.press
        let count = image?.frameCount ?? 0
        let isButton = key.role == .button
        // `FramesPerState` of none or fewer is not a run: read as undeclared (0 trapped the mask's
        // remainder below), and no run is longer than a picture may have frames.
        let declaredPerState = key.framesPerState.flatMap { (1...AIMPSkinPolicy.imageSide).contains($0) ? $0 : nil }
        var perStateFrames = declaredPerState ?? (key.role == .switch ? 3 : 0)
        var state = flow.boundValue(control, "State")
        // A switch or a button with a strip per state (SL-1200's shuffle and repeat keys, GX-R60's
        // slide switches over a counter) shows the run of frames for its `State`: its binding,
        // else its action's.
        // A key bound to a `State` with a switch's seven frames (three off, three on, the mask)
        // is a switch: Aiwa AD-M700's PLAYLIST lever stays at SHOW while the playlist is.
        // One that also turns itself off (`Accessibility`) is a radio key instead: off it shows its
        // first three frames, chosen it is off and shows the fourth, lit (M5's skin-settings dots).
        if perStateFrames == 0, isButton, state != nil, image?.frameCount == 7, control.bindings["Accessibility"] == nil {
            perStateFrames = 3
        }
        // Eight frames bound to a `State`: a key's four (normal, hot, pressed, disabled) off,
        // then on (Unsquareable's customize radios; Kantaris-Teyp's settings check boxes, switches,
        // which as three a state showed their disabled box checked and their checked one hovered).
        // More, in whole runs of four and not of three, over a tabbed group's page, are a run per
        // page: Kantaris-Teyp's numbered keys, 01 to 29 (116 frames).
        let onPage = control.bindings["State"]?.pin == "ActivePage"
        // Nine are the same two runs and the hit mask (MediaTower's window lamps, lit green in AIMP
        // 5.40 while the player and equalizer windows show).
        if isButton || key.role == .switch, state != nil, declaredPerState == nil,
           count == 8 || count == 9 || (onPage && count > 8 && count % 4 == 0 && count % 3 != 0) { perStateFrames = 4 }
        // Six: three (normal, hot, pressed) off, then on (Bento's shuffle and repeat, their glyphs
        // lit blue).
        if perStateFrames == 0, isButton, state != nil, image?.frameCount == 6 { perStateFrames = 3 }
        if perStateFrames == 0, isButton,
           let run = Self.counterRunLength(count: count, module: control.bindings["State"]?.source.flatMap(skin.index.counterModule)) {
            perStateFrames = run
        }
        if state == nil, case .action(let action)? = press { state = flow.host.pin(action.name, "State") }
        // A script's `State` may be any number: held to a million, so the run it names cannot overflow.
        let stateIndex = min(max(0, AIMPSkinFormat.integer(state ?? 0)), 1_000_000)
        // The first frame of the run its `State` shows (0 where it shows none).
        // A key no click works shows a run only where its picture has it: past its last frame it
        // would land on its hit mask (a lamp bound to a value above 1).
        let stateFrame = perStateFrames > 0 && stateIndex > 0
            && ((key.role == .switch && press != nil) || (image?.frameCount ?? 0) >= (stateIndex + 1) * perStateFrames)
            ? stateIndex * perStateFrames : 0
        // A frame left over after whole runs of state frames is the hit mask: `FramesPerState`
        // per state (4 by default: normal, hot, pressed, disabled), plus one. Pioneer CT-F1000's
        // REW and FF share one rect, each opaque only on its half of the mask.
        let perState = declaredPerState ?? 4
        // Not a running line's: its frames are pictures under and over its text, never a mask.
        var mask: Int? = key.role != .runningLine && count > perState && (count - 1) % perState == 0 ? count - 1 : nil
        // Four frames are a key's whole set: the last is its disabled glyph, not a mask (W10's
        // toolbar keys hit only on their 54-px glyphs). So are whole runs of them, off then on: Bliss
        // Compact Dark's eight-frame Stop, Play and Pause hit only on their glyphs.
        let wholeRuns = count % perState == 0 || (perStateFrames > 0 && count % perStateFrames == 0)
        if mask == nil, isButton, count > 2, !wholeRuns, image?.lastFrameFlat == true { mask = count - 1 }
        // AIMP hits a key on its pixels: one whose resting picture is empty lets clicks through
        // to a key under it (RealPlayer 11's 209-px A-B key over its whole transport row: its
        // `pixels`, below), and takes them where none is (AIMP 5.40: FLAT DARK's "Got It!" and
        // transport keys, drawn only while pressed, answer a click). Of four frames, two empty,
        // the last drawn is where it is hit: the key drawn in the deck's picture, outlined for the
        // pointer (Akai CS-F33's RESET, an 89-px pressed picture over a 22-px key). Not a key on an
        // AIMP action that draws nothing even pressed: its fourth frame is the action's disabled
        // look, not where it is hit. RealPlayer 10's A-B key (192 px over Play, Stop, Prev, Next,
        // Rew and FF; the transport row greyed out in its fourth frame) took every click on them,
        // which AIMP 5.40 gives to the keys under it; so do the WMP 11 and 12 skins' A-B keys.
        let disabledLook = image?.pressedFrameBlank == true && { if case .action = press { true } else { false } }()
        if mask == nil, isButton, image?.firstFrameBlank == true, count == 4, image?.lastFrameBlank == false, !disabledLook {
            mask = count - 1
        }
        // A last frame with nothing drawn in it is no mask: the whole key hits (M5's radio dots and
        // switches, seven frames, the last blank).
        let lastBlank = image?.lastFrameBlank == true
        let hit: KeyFrames.Hit
        if key.isKey, let named = image?.namedHitFrame {
            // Named by its picture, which may be a frame it also draws, or a blank one: then it takes no
            // click. Gentator's mute switch, a ring, lets clicks through its middle to the transport keys,
            // Crysis 2 Nanosuite's Next key takes none beside its picture, and X-Metal's on-top lamp and
            // PCB's Repeat and Shuffle labels none at all. ESET NOD32's mute switch names none and takes
            // a click beside its glyph (AIMP 5.40, #1242).
            hit = .frame(named)
        } else if case .hold? = press, !isButton, count > 0 {
            // A reel or record a press seeks on (Tascam 32's, SL-1200's) is hit only on its tape or
            // grooves, the picture's last frame (its hover highlight, lit like AIMP's); its square
            // would cover the keys beside it.
            hit = lastBlank ? .wholeRect : .frame(count - 1)
        } else if let mask {
            hit = lastBlank ? .wholeRect : .frame(mask)
        } else {
            hit = isButton ? .picture : .wholeRect
        }
        return KeyFrames(perStateFrames: perStateFrames, stateFrame: stateFrame, undrawnFrame: lastBlank ? nil : mask, hit: hit,
                         disabledLook: disabledLook)
    }
}
