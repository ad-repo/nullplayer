import AppKit

/// The colours NullPlayer's own drawing uses inside a `.wal` skin.
///
/// A playlist, an equalizer, and a library browser drawn by us have to sit inside artwork drawn by the
/// skin, so their text and selection colours must come from the skin's colour resources — through the
/// same resolver and the same colour-theme gamma as everything else, or a theme switch recolours the
/// chrome and leaves the contents behind.
///
/// Skins disagree about the names, though. Winamp Modern and mmd3 use the classic `pledit.*` ids;
/// CornerAmp and ClassicPro use the `studio.*`/`wasabi.*` Wasabi library ids. Each role therefore has
/// a chain, tried in order, ending in a documented literal so a surface is never drawn in an
/// accidental colour.
struct WasabiPalette: Equatable {
    let listText: NSColor
    let currentText: NSColor
    let selectionText: NSColor
    let selectionBackground: NSColor
    let contentBackground: NSColor
    /// The plate behind a `<Wasabi:EditBox>` and a `<Wasabi:DropDownList>` — a *text field*, not a list.
    /// Split from `contentBackground` by B113: both used to resolve from one chain led by
    /// `wasabi.edit.background`, so fixing the lists would have dragged the form widgets onto the
    /// list colour with them. Eleven corpus skins declare the two ids differently and mean it.
    let editBackground: NSColor
    let treeText: NSColor
    let treeSelection: NSColor
    /// What a selected row turns to while its window is not key (#603): Wasabi's
    /// `wasabi.list.text.selected{,.background}.inactive`, nil when the skin declares none. Read
    /// through `unfocused()`, never directly.
    let inactiveSelectionText: NSColor?
    let inactiveSelectionBackground: NSColor?

    /// The roles the **user** set by hand, rather than the skin (B146).
    ///
    /// Carried on the palette because the legibility guards have to be able to tell a deliberate
    /// choice from a skin's accident. B48 and B122 exist to rescue a *mongrel* pairing — two colour
    /// families the author never meant to meet — and a user who picks a colour in the Skin Colors
    /// panel has meant it, even at 1.2:1. A guard that overruled them would make the panel's own
    /// preview lie about what the app will draw.
    ///
    /// Part of `Equatable`, deliberately: a palette that gained an override is a different palette
    /// even when every channel happens to match, and the caches keyed on this must notice.
    let overriddenRoles: Set<Role>

    /// Only three roles have a literal of their own — list text, selection background, and content
    /// background, matching Winamp's own green-on-black list with a blue selection. The rest are
    /// *derived*: a skin that names no "current row" colour gets its list colour, not an invented
    /// one, which is what real skins expect when they declare a partial set.
    static let listTextFallback = NSColor(red: 0, green: 1, blue: 0, alpha: 1)
    static let selectionBackgroundFallback = NSColor(red: 0, green: 0, blue: 0.78, alpha: 1)
    static let contentBackgroundFallback = NSColor(red: 0, green: 0, blue: 0, alpha: 1)

    /// Every role is stored in device RGB, whatever the caller passed in.
    ///
    /// The surfaces painted from this palette read the channels directly — the star rating dims the
    /// text colour, `WinampModernSurfaceStyle` blends roles into chrome — and `redComponent` and
    /// friends **raise** on a colour that is not in an RGB space. `.white`, `.black`, and anything
    /// AppKit vends as a greyscale tagged pointer are exactly that, and they reach here from a skin
    /// whose colour resource is missing or unparseable. Converting once, here, means no consumer has
    /// to defend itself.
    init(listText: NSColor, currentText: NSColor, selectionText: NSColor,
         selectionBackground: NSColor, contentBackground: NSColor,
         editBackground: NSColor? = nil,
         treeText: NSColor, treeSelection: NSColor,
         inactiveSelectionText: NSColor? = nil, inactiveSelectionBackground: NSColor? = nil,
         overriddenRoles: Set<Role> = []) {
        self.overriddenRoles = overriddenRoles
        self.listText = Self.rgb(listText)
        self.currentText = Self.rgb(currentText)
        self.selectionText = Self.rgb(selectionText)
        self.selectionBackground = Self.rgb(selectionBackground)
        self.contentBackground = Self.rgb(contentBackground)
        self.editBackground = Self.rgb(editBackground ?? contentBackground)
        self.treeText = Self.rgb(treeText)
        self.treeSelection = Self.rgb(treeSelection)
        self.inactiveSelectionText = inactiveSelectionText.map(Self.rgb)
        self.inactiveSelectionBackground = inactiveSelectionBackground.map(Self.rgb)
    }

    /// Conversion only fails for a pattern colour, which has no single component value to give; a
    /// skin cannot declare one, so the opaque-black substitute is unreachable in practice.
    private static func rgb(_ color: NSColor) -> NSColor {
        color.usingColorSpace(.deviceRGB) ?? NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1)
    }

    /// Exactly what `make` produces for a skin that declares no colours at all.
    static let fallback = WasabiPalette(
        listText: listTextFallback,
        currentText: listTextFallback,
        selectionText: listTextFallback,
        selectionBackground: selectionBackgroundFallback,
        contentBackground: contentBackgroundFallback,
        editBackground: contentBackgroundFallback,
        treeText: listTextFallback,
        treeSelection: selectionBackgroundFallback)

    /// One step of a role's chain: what to ask the skin for. A plain string is a colour id.
    enum Link: Equatable, ExpressibleByStringLiteral {
        case color(String)
        /// The first pixel of a `<bitmap>`, which is how Winamp 5.9.2 reads a list tile.
        case firstPixel(String)

        init(stringLiteral identifier: String) { self = .color(identifier) }

        var identifier: String {
            switch self {
            case .color(let identifier), .firstPixel(let identifier): return identifier
            }
        }
    }

    /// The links that name the list plate itself. The bitmap is for a skin without the colour; MMD3 and
    /// the ZDL skins declare nothing else.
    private static let ownListPlate: [Link] = ["wasabi.list.background", .firstPixel("studio.list.background")]
    /// Other widgets' colours, standing in for a plate the skin never named. See `listPlate`.
    private static let borrowedListPlate: [Link] = ["wasabi.edit.background", "studio.list.column.background",
                                                    "common.labelwnd.background"]

    /// The roles, and the skin colour ids each one tries in order.
    ///
    /// Held as data rather than inlined into `make` so a probe can report *which* link of a chain
    /// answered — and why the earlier ones did not — without re-declaring the chains beside it and
    /// drifting from them the first time one changes (BB2a).
    enum Role: String, CaseIterable {
        case listText, currentText, selectionText, selectionBackground, contentBackground
        case editBackground, treeText, treeSelection

        var links: [Link] {
            switch self {
            case .listText: return ["studio.list.text", "wasabi.list.text", "pledit.text"]
            case .currentText: return ["wasabi.list.text.current", "pledit.text.current"]
            case .selectionText: return ["studio.list.item.selected.fg", "wasabi.list.text.selected"]
            case .selectionBackground: return ["studio.list.item.selected",
                                               "wasabi.list.text.selected.background",
                                               "pledit.currentoutline"]
            // `wasabi.list.background` comes first (B113). `wasabi.edit.background` is a *text
            // field's* colour, and a skin that declares both means them differently: Itemskin's list
            // is gold (220,175,0 — what its dark-olive `wasabi.list.text` was drawn for) and its
            // edit fields are near-black 42,42,42. Asking for the edit colour first painted our rows
            // on the wrong surface in **11 of the 69** corpus skins, and left the plain (unselected)
            // row text below 3:1 on six of them — Itemskin's 1.52:1 olive-on-charcoal was the live
            // report, K-jr and Pure Inspired were black-on-charcoal at 1.46:1. Every one of the 11
            // improves except MoonLight, which goes 4.27:1 → 3.11:1 onto the near-white list
            // background its author declared. B48's legibility guard cannot reach any of this:
            // `legibleRowColor` deliberately leaves *unselected* rows alone.
            case .contentBackground: return WasabiPalette.ownListPlate + WasabiPalette.borrowedListPlate
            case .editBackground: return ["wasabi.edit.background", "studio.list.column.background",
                                          "common.labelwnd.background"]
            case .treeText: return ["studio.tree.text"]
            case .treeSelection: return ["studio.tree.selected", "studio.tree.hilited"]
            }
        }

        /// The role's name in the Skin Colors panel. Written in the user's terms — what they can see
        /// change — not the resource ids, which name Wasabi's widget library and not this app.
        var displayName: String {
            switch self {
            case .listText: return "List text"
            case .currentText: return "Playing row text"
            case .selectionText: return "Selected row text"
            case .selectionBackground: return "Selection background"
            case .contentBackground: return "List background"
            case .editBackground: return "Text field background"
            case .treeText: return "Tree text"
            case .treeSelection: return "Tree selection"
            }
        }

        /// The plate this role's **own draw** lands on, for the panel's contrast column — or nil for a
        /// role that *is* a plate.
        ///
        /// B113's rule, applied to the readout: a guard, and a number shown to the user, must be
        /// weighed against the surface that draw actually fills. Row text sits on the list plate,
        /// selected-row text on the selection bar, tree text on the tree selection. Weighing them all
        /// against `contentBackground` is the mistake B113 records.
        var contrastPlate: Role? {
            switch self {
            case .listText, .currentText: return .contentBackground
            case .selectionText: return .selectionBackground
            case .treeText: return .treeSelection
            case .selectionBackground, .contentBackground, .editBackground, .treeSelection: return nil
            }
        }

        /// The order the panel lists the roles in: the four a user actually comes here to fix first —
        /// the text that cannot be read — then the plates behind them.
        static let presentationOrder: [Role] = [
            .listText, .currentText, .selectionText, .treeText,
            .contentBackground, .selectionBackground, .treeSelection, .editBackground
        ]

        /// What a role falls back to when no id in its chain answers: a literal of its own, or
        /// another role's resolved colour.
        var fallbackDescription: String {
            switch self {
            case .listText: return "literal 0,255,0"
            case .selectionBackground: return "literal 0,0,199"
            case .contentBackground: return "literal 0,0,0"
            case .editBackground: return "role contentBackground"
            case .currentText, .selectionText, .treeText: return "role listText"
            case .treeSelection: return "role selectionBackground"
            }
        }
    }

    func color(for role: Role) -> NSColor {
        switch role {
        case .listText: return listText
        case .currentText: return currentText
        case .selectionText: return selectionText
        case .selectionBackground: return selectionBackground
        case .contentBackground: return contentBackground
        case .editBackground: return editBackground
        case .treeText: return treeText
        case .treeSelection: return treeSelection
        }
    }

    /// Resolve every role against a skin, newest-first per chain.
    ///
    /// `resolve` is the renderer's own colour resolver (resource lookup + gamma), passed in rather
    /// than duplicated, so a palette colour and a skin-drawn colour of the same id are identical.
    /// `firstPixel` answers the links that name a bitmap.
    /// `overrides` are the user's own colours for this skin **and this colour theme** (B146). One
    /// wins before the role's id chain is walked at all, so everything downstream — the derived
    /// roles, `WinampModernSurfaceStyle`'s chrome blends, the report — follows from it unchanged.
    ///
    /// The cascade is deliberate: `currentText`, `selectionText` and `treeText` fall back to the
    /// **resolved** `listText`, so overriding list text alone recolours the roles the skin left
    /// derived, exactly as overriding it in the skin's own XML would. A user who wants them apart
    /// overrides them too, and the panel lists all eight.
    static func make(overrides: [Role: NSColor] = [:],
                     firstPixel: (String) -> NSColor? = { _ in nil },
                     resolve: (String) -> NSColor?) -> WasabiPalette {
        func answer(_ link: Link) -> NSColor? {
            switch link {
            case .color(let identifier): return resolve(identifier)
            case .firstPixel(let identifier): return firstPixel(identifier)
            }
        }
        func first(_ role: Role, default fallbackColor: NSColor) -> NSColor {
            if let override = overrides[role] { return override }
            for link in role.links {
                if let color = answer(link) { return color }
            }
            return fallbackColor
        }
        let listText = first(.listText, default: listTextFallback)
        let selectionBackground = first(.selectionBackground, default: selectionBackgroundFallback)
        let contentBackground = overrides[.contentBackground]
            ?? listPlate(for: listText, answer: answer)
        return WasabiPalette(
            listText: listText,
            currentText: first(.currentText, default: listText),
            selectionText: first(.selectionText, default: listText),
            selectionBackground: selectionBackground,
            contentBackground: contentBackground,
            editBackground: first(.editBackground, default: contentBackground),
            treeText: first(.treeText, default: listText),
            treeSelection: first(.treeSelection, default: selectionBackground),
            inactiveSelectionText: resolve(inactiveSelectionTextIdentifier),
            inactiveSelectionBackground: resolve(inactiveSelectionBackgroundIdentifier),
            overriddenRoles: Set(overrides.keys))
    }

    static let inactiveSelectionTextIdentifier = "wasabi.list.text.selected.inactive"
    static let inactiveSelectionBackgroundIdentifier = "wasabi.list.text.selected.background.inactive"

    /// The palette an unfocused window's rows draw with (#603): the skin's inactive selection pair in
    /// place of the active one. Unchanged when the skin declares neither, or when the user set
    /// **either** selection role by hand — a hand-picked colour is never paired with a skin colour
    /// the Skin Colors panel did not preview it against (B146).
    func unfocused() -> WasabiPalette {
        guard inactiveSelectionText != nil || inactiveSelectionBackground != nil,
              !isOverridden(.selectionText), !isOverridden(.selectionBackground) else { return self }
        return WasabiPalette(listText: listText, currentText: currentText,
                             selectionText: inactiveSelectionText ?? selectionText,
                             selectionBackground: inactiveSelectionBackground ?? selectionBackground,
                             contentBackground: contentBackground, editBackground: editBackground,
                             treeText: treeText, treeSelection: treeSelection,
                             overriddenRoles: overriddenRoles)
    }

    /// The list plate: the skin's own `wasabi.list.background` colour or `studio.list.background`
    /// bitmap when it declares one, else the first **borrowed** link its list text can be read on.
    ///
    /// The links after those two are other widgets' colours standing in for a list colour the skin
    /// never named. Symplicipod names none, so the chain took its text-field white
    /// (`wasabi.edit.background`) and drew its 230-grey rows on it at 1.25:1; its column grey (108)
    /// is the next link and reads at 4.2:1. A borrowed link nothing can be read on is passed over,
    /// then Winamp's black, then — when the text is too dark even for that — the chain's first answer
    /// as before. Corpus-wide this moves two skins, Symplicipod and JRS (1.14:1 → 3.4:1).
    ///
    /// That last answer is kept only while the text can still be told from it. Client_V2 declares
    /// black list text and a black column colour and nothing else, so its five unselected rows drew
    /// black on black (B443); an answer the text is under `invisibleContrast` from is replaced by
    /// white, while Moonkore's and Apill's deliberate blue plates (poor, but legible) stand.
    private static func listPlate(for listText: NSColor, answer: (Link) -> NSColor?) -> NSColor {
        // Lazily: the second link reads a bitmap, which a declared colour makes needless.
        for link in ownListPlate { if let declared = answer(link) { return declared } }
        let borrowed = borrowedListPlate.compactMap(answer)
        let readable = { (plate: NSColor) in
            WinampModernSurfaceStyle.contrastRatio(plate, listText) >= WinampModernSurfaceStyle.minimumContrast
        }
        if let plate = (borrowed + [contentBackgroundFallback]).first(where: readable) { return plate }
        let first = borrowed.first ?? contentBackgroundFallback
        return WinampModernSurfaceStyle.contrastRatio(first, listText) < invisibleContrast
            ? NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1) : first
    }

    /// Below this the text cannot be told from its plate at all.
    private static let invisibleContrast: CGFloat = 2

    /// Whether the user set this role by hand — what the legibility guards check before deciding they
    /// know better than the colour in front of them.
    func isOverridden(_ role: Role) -> Bool { overriddenRoles.contains(role) }

    /// Whether `color` **is** one of the user's own picks. The guards are handed a colour rather than
    /// a role (`legibleRowColor` takes whatever its caller preferred), so the question they can
    /// actually ask is "did the user choose this". Channels are normalised to device RGB on the way
    /// in, here and in `init`, so the comparison is between two colours of the same space.
    func isUserChosen(_ color: NSColor) -> Bool {
        guard !overriddenRoles.isEmpty else { return false }
        let candidate = Self.rgb(color)
        return overriddenRoles.contains { self.color(for: $0) == candidate }
    }
}
