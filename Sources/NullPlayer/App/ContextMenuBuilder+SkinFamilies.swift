import AppKit

// The Skins menu's per-family submenus, picking and loading a skin in any family, and the
// "Remove …" action they share.

extension ContextMenuBuilder {

    /// One skin family's submenu, in the order every family uses: a "Switch to" row outside its own
    /// mode, the family's options and the shared A–Z toggle, then its skins after one divider. Each
    /// section of `skins` is grouped on its own, with a divider between sections.
    static func buildSkinFamilyMenu(switchItem: NSMenuItem?, options: [NSMenuItem],
                                    skins: [[NSMenuItem]]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let switchItem {
            menu.addItem(switchItem)
            menu.addItem(.separator())
        }
        options.forEach(menu.addItem)
        menu.addItem(skinMenuItem("Group Skins Alphabetically",
                                  #selector(MenuActions.toggleGroupSkinsAlphabetically),
                                  isOn: groupsSkinsAlphabetically))
        menu.addItem(.separator())
        let sections = skins.filter { !$0.isEmpty }
        if sections.isEmpty {
            let empty = NSMenuItem(title: "No skins installed", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for (index, section) in sections.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            groupedRows(section).forEach(menu.addItem)
        }
        return menu
    }

    static let groupSkinsAlphabeticallyKey = "groupSkinsAlphabetically"

    /// Whether a long skin list is shown as A–Z submenus; one setting for every family, on by default.
    static var groupsSkinsAlphabetically: Bool {
        UserDefaults.standard.object(forKey: groupSkinsAlphabeticallyKey) as? Bool ?? true
    }

    /// `items` as a family's list shows them: A–Z submenus when the setting is on, otherwise as given.
    static func groupedRows(_ items: [NSMenuItem]) -> [NSMenuItem] {
        groupsSkinsAlphabetically ? groupedAlphabetically(items, over: groupedSkinsFlatListLimit) : items
    }

    /// A menu item whose action runs on `target`; the Skins menus' default, and the cube's own menu passes its target.
    static func skinMenuItem(_ title: String, _ action: Selector?, representedObject: Any? = nil,
                             isOn: Bool = false, target: AnyObject = MenuActions.shared) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        item.representedObject = representedObject
        if isOn { item.state = .on }
        return item
    }

    /// "Switch to <family> (<skin>)", or nil while that family is already the one on screen.
    private static func switchItem(to mode: PlayerUIMode, skinName: String? = nil,
                                   action: Selector) -> NSMenuItem? {
        guard WindowManager.shared.uiMode != mode else { return nil }
        return skinMenuItem("Switch to \(mode.displayName)" + (skinName.map { " (\($0))" } ?? ""), action)
    }

    /// "Remove “Name”...", present only while the family's current skin is one the user installed.
    private static func removeSkinItem(for mode: PlayerUIMode) -> NSMenuItem? {
        MenuActions.removableSkin(for: mode).map {
            skinMenuItem("Remove \u{201c}\($0.name)\u{201d}...", #selector(MenuActions.removeCurrentSkin(_:)),
                         representedObject: mode)
        }
    }

    /// `mode`'s skin list as menu rows, ungrouped, the current skin checked while the family is on
    /// screen. Each row's action picks its skin, so Next/Previous Skin send them as they are.
    static func skinRows(for mode: PlayerUIMode) -> [NSMenuItem] {
        let wm = WindowManager.shared
        let isActive = wm.uiMode == mode
        switch mode {
        case .classic:
            return wm.availableSkins().map {
                skinMenuItem($0.name, #selector(MenuActions.selectClassicSkin(_:)), representedObject: $0.url,
                             isOn: isActive && wm.currentSkinPath == $0.url.path)
            }
        // One Original list across both families, so Next/Previous Skin steps through Metal too.
        case .modern, .metal: return originalSkinRows()
        case .winampModern:
            let importer = WinampModernSkinImporter.shared
            let selected = importer.selectedSkin()?.archiveURL
            return importer.availableSkins().map {
                skinMenuItem($0.name, #selector(MenuActions.selectWinampModernSkin(_:)),
                             representedObject: $0.archiveURL, isOn: $0.archiveURL == selected)
            }
        case .wmp:
            let importer = WMPSkinImporter()
            return importer.installedSkins().map {
                skinMenuItem($0.name, #selector(MenuActions.selectWMPSkin(_:)), representedObject: $0.name,
                             isOn: isActive && importer.selection.name?.caseInsensitiveCompare($0.name) == .orderedSame)
            }
        case .audion:
            let importer = AudionFaceImporter()
            return importer.installedFaces().map {
                skinMenuItem($0.name, #selector(MenuActions.selectAudionFace(_:)), representedObject: $0.name,
                             isOn: isActive && importer.selection.name == $0.name)
            }
        case .sonique:
            let importer = SoniqueSkinImporter()
            return importer.installedSkins().map {
                skinMenuItem($0.name, #selector(MenuActions.selectSoniqueSkin(_:)), representedObject: $0.name,
                             isOn: isActive && importer.selection.name == $0.name)
            }
        case .aimp:
            let importer = AIMPSkinImporter()
            return importer.installedSkins().map {
                skinMenuItem($0.name, #selector(MenuActions.selectAIMPSkin(_:)), representedObject: $0.name,
                             isOn: isActive && importer.selection.name == $0.name)
            }
        case .plexamp:
            let importer = PlexampSkinImporter()
            return importer.installedSkins().map {
                skinMenuItem($0.name, #selector(MenuActions.selectPlexampSkin(_:)), representedObject: $0.name,
                             isOn: isActive && importer.selection.name == $0.name)
            }
        // The cube picks a skin per face, from its own submenu.
        case .cube:
            return []
        }
    }

    /// Every family's skin rows with the family each belongs to, for the families the Skins menu
    /// lists (`buildUIMenu`): the local list of Skin Search and Favorites. Original and Metal
    /// come per family here, where `skinRows(for:)` gives them as one list.
    static func allSkinRows() -> [(mode: PlayerUIMode, row: NSMenuItem)] {
        let fileFamilies: [(PlayerUIMode, AppFeature)] = [
            (.classic, .classicMode), (.winampModern, .winampModernMode), (.wmp, .wmpSkinMode),
            (.audion, .audionFaceMode), (.sonique, .soniqueSkinMode), (.aimp, .aimpSkinMode),
            (.plexamp, .plexampSkinMode),
        ]
        let files = fileFamilies.filter { AppCapabilities.supports($0.1) }
            .flatMap { mode, _ in skinRows(for: mode).map { (mode, $0) } }
        let originals = originalFamilies.flatMap { family in modernFamilyRows(family).map { (family.playerUIMode, $0) } }
        return files + originals
    }

    /// The family submenu with its parent item, checked while that family is on screen.
    static func skinFamilyItem(_ mode: PlayerUIMode, menu: NSMenu) -> NSMenuItem {
        skinFamilyItem(title: mode.displayName, isOn: WindowManager.shared.uiMode == mode, menu: menu)
    }

    private static func skinFamilyItem(title: String, isOn: Bool, menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if isOn { item.state = .on }
        item.submenu = menu
        return item
    }

    // MARK: - Classic

    static func buildClassicSkinsMenu() -> NSMenu {
        let wm = WindowManager.shared
        let lastSkinName = UserDefaults.standard.string(forKey: WindowManager.lastClassicSkinPathKey)
            .map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
        let options = [
            skinMenuItem("Load Skin...", #selector(MenuActions.loadSkinFromFile)),
            skinMenuItem("Get More Skins...", #selector(MenuActions.getMoreClassicSkins)),
            skinMenuItem("Open Skins Folder...", #selector(MenuActions.openClassicSkinsFolder)),
            removeSkinItem(for: .classic),
        ].compactMap { $0 }
        return buildSkinFamilyMenu(
            switchItem: switchItem(to: .classic, skinName: lastSkinName, action: #selector(MenuActions.setClassicMode)),
            options: options, skins: [skinRows(for: .classic)])
    }

    // MARK: - Original and Original-Metal

    /// The Original and Original-Metal families this edition supports, in menu order.
    static var originalFamilies: [ModernSkinFamily] {
        [ModernSkinFamily.modern, .metal].filter { AppCapabilities.supports($0.appFeature) }
    }

    /// One family's skins as rows, checked only while that family is on screen.
    private static func modernFamilyRows(_ family: ModernSkinFamily) -> [NSMenuItem] {
        let isActive = WindowManager.shared.uiMode == family.playerUIMode
        let current = ModernSkinEngine.shared.currentSkinName(for: family)
        return ModernSkinEngine.shared.availableSkins(for: family).map {
            skinMenuItem($0.name, #selector(MenuActions.selectModernFamilySkin(_:)),
                         representedObject: MenuActions.ModernFamilySkinChoice(family: family, name: $0.name),
                         isOn: isActive && $0.name == current)
        }
    }

    /// Both families' skins as one list, Original first, for Next/Previous Skin.
    static func originalSkinRows() -> [NSMenuItem] {
        originalFamilies.flatMap(modernFamilyRows)
    }

    /// The Skins menu's Original entry, holding both families: each family's options, then the
    /// Original skins and the Metal skins with a divider between. Named after the family when the
    /// edition supports only one; nil when it supports neither.
    static func originalFamilyMenuItem() -> NSMenuItem? {
        let families = originalFamilies
        guard let first = families.first else { return nil }
        let mode = WindowManager.shared.uiMode
        let isOnScreen = mode.modernSkinFamily != nil
        // Original-Metal names itself in its own entries; Original, the older family, does not.
        func qualifier(_ family: ModernSkinFamily) -> String { family == .metal ? "Metal " : "" }
        var options = families.map {
            skinMenuItem("Load \(qualifier($0))Skin...", #selector(MenuActions.loadModernFamilySkin(_:)),
                         representedObject: $0)
        }
        if isOnScreen {
            options.append(skinMenuItem("Reset Skin to Default", #selector(MenuActions.resetCurrentSkinToDefault)))
        }
        options += families.map {
            skinMenuItem("Open \(qualifier($0))Skins Folder...",
                         #selector(MenuActions.openModernFamilySkinsFolder(_:)), representedObject: $0)
        }
        options += families.compactMap { removeSkinItem(for: $0.playerUIMode) }
        // Outside both families, "Switch to" re-enters the first family with its last skin.
        let switchRow = isOnScreen ? nil
            : switchItem(to: first.playerUIMode, skinName: UserDefaults.standard.string(forKey: first.skinNameKey),
                         action: #selector(MenuActions.setModernFamilyMode(_:)))
        switchRow?.representedObject = first
        let menu = buildSkinFamilyMenu(switchItem: switchRow, options: options,
                                       skins: families.map(modernFamilyRows))
        return skinFamilyItem(title: families.count == 1 ? first.displayName : ModernSkinFamily.modern.displayName,
                              isOn: isOnScreen, menu: menu)
    }

    // MARK: - Modern (.wal)

    /// Winamp 5.x `.wal` skins, presented to the user as the **Modern** family. The runtime loads,
    /// scripts, and renders real skins, but widgets backed by Winamp's built-in `wasabi.*` artwork
    /// draw empty and the hosted playlist/EQ are engine-drawn rather than painted with the skin's
    /// own bitmaps. See `skills/winamp-modern-skin-guide/`.
    static func buildWinampModernSkinsMenu() -> NSMenu {
        let wm = WindowManager.shared
        // Where skins come from: load one, find more (WinampHeritage is the archive that still
        // hosts `.wal` skins), and the folder they land in.
        var options = [
            skinMenuItem("Load Skin...", #selector(MenuActions.loadWinampModernSkinFromFile)),
            skinMenuItem("Get More Skins...", #selector(MenuActions.getMoreWinampModernSkins)),
            skinMenuItem("Open Skins Folder...", #selector(MenuActions.openWinampModernSkinsFolder)),
            removeSkinItem(for: .winampModern),
        ].compactMap { $0 }

        // Everything configured for the **loaded skin**, in one block: what it can be coloured
        // as and what it lets the user configure. Window-related controls live together in the
        // Windows menu: Text Size sits beside UI Size, and skin-defined windows follow the
        // NullPlayer window block. These entries depend on the skin declaring them, so the
        // group's separator is placed around what was actually added.
        var skinSpecific: [NSMenuItem] = []

        // Which visualization the skin's `<vis>` box draws (B53) — only for a skin that declares
        // one. Defix declares none (its VIS buttons are a toolbar over the host's own
        // visualization window), and an engine picker with no box to paint would be an item that
        // changes nothing on screen.
        if wm.winampModernHasVisualizationBox {
            skinSpecific.append(buildWinampModernSpectrumAnalyzerMenuItem(wm: wm))
        }

        // The waveform seeker the host fills a reserved strip with (BB18) — only for a skin that
        // reserves one. Two skins in the corpus do, so this is absent for almost every skin, on
        // the same rule as the analyzer picker above.
        let seeker = wm.winampModernWaveformSeeker
        if seeker.declared {
            let item = NSMenuItem(title: "Waveform Seeker",
                                  action: #selector(MenuActions.toggleWinampModernWaveformSeeker),
                                  keyEquivalent: "")
            item.target = MenuActions.shared
            item.state = seeker.enabled ? .on : .off
            skinSpecific.append(item)
        }

        // ClassicPro's tab strip, back to every tab open in the engine's order (B350): the saved
        // tab order and the tabs closed from the Windows menu, forgotten in one step.
        if wm.winampModernHasClassicProTabs {
            let item = NSMenuItem(title: "Restore Default Tabs",
                                  action: #selector(MenuActions.restoreWinampModernDefaultTabs),
                                  keyEquivalent: "")
            item.target = MenuActions.shared
            skinSpecific.append(item)
        }

        // The skin's colour themes (Phase 32). A secondary route where the skin ships its own
        // picker, and the *only* route on the six measured skins that define themes and ship
        // none — in Winamp those live in its preferences dialog. Gated on more than one theme:
        // a skin with a single gammaset has nothing to choose between, and one with none at all
        // reports an empty list.
        let colorThemes = WindowManager.shared.winampModernColorThemes
        if colorThemes.names.count > 1 {
            let themesItem = NSMenuItem(title: "Color Themes", action: nil, keyEquivalent: "")
            let themesMenu = NSMenu()
            themesMenu.autoenablesItems = false
            for name in colorThemes.names {
                let item = NSMenuItem(title: name,
                                      action: #selector(MenuActions.selectWinampModernColorTheme(_:)),
                                      keyEquivalent: "")
                item.target = MenuActions.shared
                item.representedObject = name
                if name.caseInsensitiveCompare(colorThemes.active) == .orderedSame { item.state = .on }
                themesMenu.addItem(item)
            }
            themesItem.submenu = themesMenu
            skinSpecific.append(themesItem)
        }

        // The user's own colours for this skin (B146), directly under Color Themes because it is
        // scoped to the theme selected there: winampmodern566's 88 gammasets re-tint the list
        // roles independently, so an override belongs to one theme and the two entries are read
        // together. Gated on a *loaded* skin rather than on the mode alone — the placeholder has
        // no palette worth overriding, and nothing outside `.winampModern` has one at all.
        if wm.canEditWinampModernSkinColors {
            let colorsItem = NSMenuItem(title: "Skin Colors...",
                                        action: #selector(MenuActions.showWinampModernSkinColors),
                                        keyEquivalent: "")
            colorsItem.target = MenuActions.shared
            skinSpecific.append(colorsItem)
        }

        // Only when the loaded skin registered settings of its own: many skins register none,
        // and an empty window is worse than no entry point (Phase 27.3).
        if WindowManager.shared.hasWinampModernSkinSettings {
            let settingsItem = NSMenuItem(title: "Skin Settings...",
                                          action: #selector(MenuActions.showWinampModernSkinSettings),
                                          keyEquivalent: "")
            settingsItem.target = MenuActions.shared
            skinSpecific.append(settingsItem)
        }

        if !skinSpecific.isEmpty {
            options += [.separator()] + skinSpecific
        }

        // The ClassicPro engine a cPro skin needs imported before it can run at all. It follows
        // the loaded skin's options so the top of this menu matches Classic's and Media Player's.
        options.append(NSMenuItem.separator())
        let engineInstalled = ClassicProEngineStore.shared.isInstalled
        let engineItem = NSMenuItem(
            title: engineInstalled ? "Reimport ClassicPro Engine..." : "Import ClassicPro Engine...",
            action: #selector(MenuActions.importClassicProEngineFromFile), keyEquivalent: "")
        engineItem.target = MenuActions.shared
        if engineInstalled { engineItem.state = .on }
        options.append(engineItem)

        let downloadEngineItem = NSMenuItem(title: "Download ClassicPro Engine...",
                                            action: #selector(MenuActions.downloadClassicProEngine), keyEquivalent: "")
        downloadEngineItem.target = MenuActions.shared
        options.append(downloadEngineItem)

        // Whether the installed engine is the build we test against. The engine is third-party
        // and user-supplied, so an untested build is allowed \u{2014} it just must not be silent.
        if engineInstalled {
            let verdict = ClassicProEngineStore.shared.info()?.provenanceVerdict
            let title: String
            switch verdict {
            case .knownGood: title = "Engine: verified 2.01"
            // An installed engine with unreadable info is untested for the same reason an
            // unrecognized one is: nothing vouches for what is on disk.
            case .unrecognized, .none: title = "\u{26A0}\u{FE0E} Engine: untested build"
            case .treeMismatch: title = "\u{26A0}\u{FE0E} Engine: unexpected contents"
            }
            let status = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            status.isEnabled = false
            options.append(status)
        }

        return buildSkinFamilyMenu(
            switchItem: switchItem(to: .winampModern, action: #selector(MenuActions.setWinampModernMode)),
            options: options, skins: [skinRows(for: .winampModern)])
    }

    // MARK: - Media Player (.wmz)

    static func buildWMPSkinsMenu() -> NSMenu {
        let wm = WindowManager.shared
        let isActive = wm.uiMode == .wmp
        var options = [
            skinMenuItem("Load Skin...", #selector(MenuActions.loadWMPSkinFromFile)),
            skinMenuItem("Get More Skins...", #selector(MenuActions.getMoreWMPSkins)),
            skinMenuItem("Open Skins Folder...", #selector(MenuActions.openWMPSkinsFolder)),
            removeSkinItem(for: .wmp),
        ].compactMap { $0 }
        if isActive,
           let controller = wm.mainWindowController as? WMPMainWindowController,
           controller.availableViewIDs.count > 1 {
            let viewsItem = NSMenuItem(title: "Views", action: nil, keyEquivalent: "")
            let viewsMenu = NSMenu()
            for viewID in controller.availableViewIDs {
                viewsMenu.addItem(skinMenuItem(
                    viewID, #selector(MenuActions.selectWMPView(_:)), representedObject: viewID,
                    isOn: controller.selectedViewID?.caseInsensitiveCompare(viewID) == .orderedSame))
            }
            viewsItem.submenu = viewsMenu
            options.append(viewsItem)
        }
        return buildSkinFamilyMenu(
            switchItem: switchItem(to: .wmp, action: #selector(MenuActions.setWMPMode)),
            options: options, skins: [skinRows(for: .wmp)])
    }

    // MARK: - Audion Faces

    static func buildAudionFacesMenu() -> NSMenu {
        let options = [
            skinMenuItem("Load Face...", #selector(MenuActions.loadAudionFaceFromFile)),
            skinMenuItem("Get More Faces...", #selector(MenuActions.getMoreAudionFaces)),
            skinMenuItem("Open Faces Folder...", #selector(MenuActions.openAudionFacesFolder)),
            removeSkinItem(for: .audion),
        ].compactMap { $0 }
        return buildSkinFamilyMenu(
            switchItem: switchItem(to: .audion, action: #selector(MenuActions.setAudionMode)),
            options: options, skins: [skinRows(for: .audion)])
    }

    // MARK: - Sonique skins

    static func buildSoniqueSkinsMenu() -> NSMenu {
        var options = [
            skinMenuItem("Load Skin...", #selector(MenuActions.loadSoniqueSkinFromFile)),
            skinMenuItem("Get More Skins...", #selector(MenuActions.getMoreSoniqueSkins)),
            skinMenuItem("Open Skins Folder...", #selector(MenuActions.openSoniqueSkinsFolder)),
            removeSkinItem(for: .sonique),
        ].compactMap { $0 }
        // Sonique's three modes, the same jumps as its navigation balls.
        if let controller = WindowManager.shared.mainWindowController as? SoniqueSkinMainWindowController {
            let modes = NSMenu()
            for (mode, title) in [(SoniqueSkin.Mode.navigator, "Navigator"), (.mid, "Mid"), (.small, "Small")] {
                let item = skinMenuItem(title, #selector(MenuActions.setSoniqueWindowMode(_:)), representedObject: mode.rawValue,
                                        isOn: controller.mode == mode)
                modes.addItem(item)
            }
            let modesItem = NSMenuItem(title: "Mode", action: nil, keyEquivalent: "")
            modesItem.submenu = modes
            options.append(modesItem)
        }
        return buildSkinFamilyMenu(
            switchItem: switchItem(to: .sonique, action: #selector(MenuActions.setSoniqueMode)),
            options: options, skins: [skinRows(for: .sonique)])
    }

    // MARK: - Plexamp skins

    static func buildPlexampSkinsMenu() -> NSMenu {
        let options = [
            skinMenuItem("Load Skin...", #selector(MenuActions.loadPlexampSkinFromFile)),
            skinMenuItem("Get More Skins...", #selector(MenuActions.getMorePlexampSkins)),
            skinMenuItem("Open Skins Folder...", #selector(MenuActions.openPlexampSkinsFolder)),
            skinMenuItem("Queue Beside Player", #selector(MenuActions.togglePlexampQueueBeside),
                         isOn: UserDefaults.standard.bool(forKey: PlexampSkinHost.besideKey)),
            skinMenuItem("Light Theme", #selector(MenuActions.togglePlexampLightTheme),
                         isOn: UserDefaults.standard.bool(forKey: PlexampSkinHost.lightThemeKey)),
            plexampSkinSettingsItem(),
            removeSkinItem(for: .plexamp),
        ].compactMap { $0 }
        return buildSkinFamilyMenu(
            switchItem: switchItem(to: .plexamp, action: #selector(MenuActions.setPlexampMode)),
            options: options, skins: [skinRows(for: .plexamp)])
    }

    /// Skin Settings: the worn skin's `settings` (skins.md § `settings`), grouped as it groups them — a
    /// bool a checkmark, an enum or a number with a range its values to pick, a row whose `dependsOn`
    /// doesn't hold greyed (or hidden) — then Reset to Defaults. Nil when the skin declares none.
    private static func plexampSkinSettingsItem() -> NSMenuItem? {
        guard let controller = WindowManager.shared.mainWindowController as? PlexampSkinMainWindowController else { return nil }
        let settings = controller.skinSettings
        guard !settings.isEmpty else { return nil }
        let values = controller.skinSettingValues
        let menu = NSMenu()
        // Rows whose `dependsOn` doesn't hold are greyed by hand, not by the target answering.
        menu.autoenablesItems = false
        var group: String?
        for s in settings {
            let met = s.isMet(values)
            if !met, s.dependsOn?.hides == true { continue }
            if s.group != group, let g = s.group {
                if menu.numberOfItems > 0 { menu.addItem(.separator()) }
                let header = NSMenuItem(title: g, action: nil, keyEquivalent: "")
                header.isEnabled = false
                menu.addItem(header)
            }
            group = s.group
            let value = values[s.key] ?? s.initial
            func pick(_ title: String, _ v: Double) -> NSMenuItem {
                let item = skinMenuItem(title, #selector(MenuActions.setPlexampSkinSetting(_:)),
                                        representedObject: [s.key: v] as NSDictionary, isOn: abs(value - v) < 1e-9)
                item.isEnabled = met
                item.toolTip = s.description
                return item
            }
            let choices: [(String, Double)]
            switch s.type {
            case "bool":
                let item = pick(s.label, value > 0.5 ? 0 : 1)
                item.state = value > 0.5 ? .on : .off
                menu.addItem(item)
                continue
            case "enum": choices = s.options.map { ($0.label, $0.value) }
            default: choices = s.steps.map { (PlexampValue.format($0), $0) }
            }
            let sub = NSMenu()
            sub.autoenablesItems = false
            for (title, v) in choices { sub.addItem(pick(title, v)) }
            let parent = NSMenuItem(title: s.label, action: nil, keyEquivalent: "")
            parent.submenu = sub
            parent.isEnabled = met
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        menu.addItem(skinMenuItem("Reset to Defaults", #selector(MenuActions.resetPlexampSkinSettings)))
        let item = NSMenuItem(title: "Skin Settings", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    // MARK: - AIMP skins

    static func buildAIMPSkinsMenu() -> NSMenu {
        let options = [
            skinMenuItem("Load Skin...", #selector(MenuActions.loadAIMPSkinFromFile)),
            skinMenuItem("Get More Skins...", #selector(MenuActions.getMoreAIMPSkins)),
            skinMenuItem("Open Skins Folder...", #selector(MenuActions.openAIMPSkinsFolder)),
            removeSkinItem(for: .aimp),
        ].compactMap { $0 }
        return buildSkinFamilyMenu(
            switchItem: switchItem(to: .aimp, action: #selector(MenuActions.setAIMPMode)),
            options: options, skins: [skinRows(for: .aimp)])
    }

    /// Above this many skins a list is grouped into A–Z submenus.
    static let groupedSkinsFlatListLimit = 40

    /// `items` as one submenu per initial letter (`#` for the rest) once there are more than `limit`.
    /// A submenu holding the checked item is checked too, so the current face can be found.
    static func groupedAlphabetically(_ items: [NSMenuItem], over limit: Int) -> [NSMenuItem] {
        guard items.count > limit else { return items }
        func key(_ item: NSMenuItem) -> String {
            let initial = item.title.trimmingCharacters(in: .whitespaces).prefix(1)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).uppercased()
            return ("A"..."Z").contains(initial) && initial.count == 1 ? initial : "#"
        }
        func rank(_ letter: String) -> String { letter == "#" ? "~" : letter } // `#` after Z
        let groups = Dictionary(grouping: items, by: key).sorted { rank($0.key) < rank($1.key) }
        return groups.map { letter, group in
            let menu = NSMenu()
            menu.autoenablesItems = false
            group.forEach(menu.addItem)
            let parent = NSMenuItem(title: letter, action: nil, keyEquivalent: "")
            if group.contains(where: { $0.state == .on }) { parent.state = .on }
            parent.submenu = menu
            return parent
        }
    }
}

// MARK: - Original and Original-Metal actions

extension MenuActions {

    @objc func toggleGroupSkinsAlphabetically() {
        UserDefaults.standard.set(!ContextMenuBuilder.groupsSkinsAlphabetically,
                                  forKey: ContextMenuBuilder.groupSkinsAlphabeticallyKey)
    }

    /// A row in the Original or Original-Metal skin list.
    struct ModernFamilySkinChoice {
        let family: ModernSkinFamily
        let name: String
    }

    @objc func setModernFamilyMode(_ sender: NSMenuItem) {
        guard let family = sender.representedObject as? ModernSkinFamily,
              AppCapabilities.supports(family.appFeature) else { return }
        let wm = WindowManager.shared
        guard wm.uiMode != family.playerUIMode else { return }
        SkinLoadingOverlay.shared.run { wm.reloadUI(to: family.playerUIMode) }
    }

    @objc func loadModernFamilySkin(_ sender: NSMenuItem) {
        guard let family = sender.representedObject as? ModernSkinFamily else { return }
        loadModernFamilySkinFromFile(family: family)
    }

    @objc func openModernFamilySkinsFolder(_ sender: NSMenuItem) {
        guard let family = sender.representedObject as? ModernSkinFamily else { return }
        ModernSkinEngine.shared.openSkinsFolderForFamily(family)
    }
}

// MARK: - Picking and loading a skin

/// Picking a skin from a family's list, or loading one with its Load Skin..., shows that skin, switching
/// into the family from whichever one is on screen.
extension MenuActions {

    /// Shows the skin just chosen for `mode`'s family. The choice is already saved, so entering the
    /// family loads it; inside the family, `loadInPlace` does. `completion` runs once the skin is up,
    /// which Compact Mode can defer past the overlay.
    private func showChosenSkin(in mode: PlayerUIMode, loadInPlace: () -> Void,
                                completion: (() -> Void)? = nil) {
        let wm = WindowManager.shared
        SkinLoadingOverlay.shared.run {
            if wm.uiMode == mode {
                loadInPlace()
                completion?()
            } else {
                wm.reloadUI(to: mode, completion: completion)
            }
        }
    }

    private func chooseSkinFile(_ fileExtension: String, message: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.init(filenameExtension: fileExtension)!]
        if let message { panel.message = message }
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    private func showSkinAlert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: Classic

    /// Classic windows render `currentSkin`, so the skin is loaded first. The switch does nothing
    /// when Classic is already on screen.
    @objc func selectClassicSkin(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        let wm = WindowManager.shared
        SkinLoadingOverlay.shared.run {
            wm.loadSkin(from: url)
            wm.reloadUI(to: .classic)
        }
    }

    @objc func loadSkinFromFile() {
        guard let url = chooseSkinFile("wsz") else { return }
        let wm = WindowManager.shared
        do {
            let importedURL = try wm.importClassicSkin(from: url)
            let loaded = SkinLoadingOverlay.shared.run { () -> Bool in
                guard wm.loadSkin(from: importedURL) else { return false }
                wm.reloadUI(to: .classic)
                return true
            }
            if !loaded {
                showSkinAlert("Failed to Load Classic Skin", "The skin was imported but could not be loaded.")
            }
        } catch {
            showSkinAlert("Failed to Import Classic Skin", error.localizedDescription)
        }
    }

    // MARK: Original and Original-Metal

    @objc func selectModernFamilySkin(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ModernFamilySkinChoice else { return }
        // Entering the family loads this key (`prepareUIRuntime` → `loadPreferredSkin()`).
        UserDefaults.standard.set(choice.name, forKey: choice.family.skinNameKey)
        showChosenSkin(in: choice.family.playerUIMode) {
            ModernSkinEngine.shared.loadSkin(named: choice.name, family: choice.family)
        }
    }

    func loadModernFamilySkinFromFile(family: ModernSkinFamily) {
        let ext = ModernSkinLoader.bundleExtension
        guard let url = chooseSkinFile(ext, message: "Select a .\(ext) \(family.displayName) skin bundle")
        else { return }
        let engine = ModernSkinEngine.shared
        do {
            // The import saves the skin as the family's choice.
            let name = try engine.importSkinBundle(from: url, family: family)
            showChosenSkin(in: family.playerUIMode, loadInPlace: {
                engine.loadSkin(named: name, family: family)
            }, completion: {
                guard engine.currentSkinName != name else { return }
                // It did not load. The family's choice goes back to the skin left on screen: the one
                // that was showing, or the family default when entering it.
                UserDefaults.standard.set(engine.currentSkinName, forKey: family.skinNameKey)
                DispatchQueue.main.async {  // after the loading overlay is gone
                    self.showSkinAlert("Failed to Load \(family.displayName) Skin",
                                       "The skin was imported but could not be loaded.")
                }
            })
        } catch {
            showSkinAlert("Failed to Import \(family.displayName) Skin", error.localizedDescription)
        }
    }

    // MARK: Modern (.wal)

    @objc func selectWinampModernSkin(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        WinampModernSkinImporter.shared.selectSkin(
            WinampModernImportedSkin(name: url.deletingPathExtension().lastPathComponent, archiveURL: url))
        showChosenSkin(in: .winampModern) { loadWinampModernSkinInPlace(at: url) }
    }

    @objc func loadWinampModernSkinFromFile() {
        guard let url = chooseSkinFile("wal", message: "Select a Winamp 5.x .wal skin archive") else { return }
        do {
            // The import selects the skin.
            let imported = try WinampModernSkinImporter.shared.importContainer(at: url)
            NSLog("WinampModern: Imported validated skin '%@' to %@", imported.name, imported.archiveURL.path)
            showChosenSkin(in: .winampModern) { loadWinampModernSkinInPlace(at: imported.archiveURL) }
        } catch {
            showSkinAlert("Failed to Import \(PlayerUIMode.winampModern.displayName) Skin",
                          error.localizedDescription)
        }
    }

    /// A `.wal` window's size *is* the skin, so a larger one grows every window in place around its
    /// top-left — off the display, for a skin wide or tall enough.
    func loadWinampModernSkinInPlace(at url: URL) {
        (WindowManager.shared.mainWindowController as? WinampModernMainWindowController)?.loadSkin(at: url)
        WindowManager.shared.ensureAllWindowsOnScreen()
    }

    // MARK: Media Player (.wmz)

    // The WMP controller owns its in-place selection and import: both run asynchronously and report
    // into the skin window, so these do not go through `showChosenSkin`.

    @objc func selectWMPSkin(_ sender: NSMenuItem) {
        guard AppCapabilities.supports(.wmpSkinMode),
              let name = sender.representedObject as? String else { return }
        let wm = WindowManager.shared
        if let controller = wm.mainWindowController as? WMPMainWindowController {
            controller.selectInstalledSkin(named: name)
        } else if let skin = WMPSkinImporter().installedSkins().first(where: {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) {
            WMPSkinImporter().select(skin)
            wm.reloadUI(to: .wmp)
        }
    }

    @objc func loadWMPSkinFromFile() {
        guard AppCapabilities.supports(.wmpSkinMode) else { return }
        if let controller = WindowManager.shared.mainWindowController as? WMPMainWindowController {
            controller.importSkinFromPanel()
            return
        }
        guard let url = chooseSkinFile("wmz") else { return }
        Task {
            do {
                _ = try await WMPSkinImporter().importSkin(from: url)
                await MainActor.run { WindowManager.shared.reloadUI(to: .wmp) }
            } catch {
                await MainActor.run {
                    let alert = NSAlert(error: error)
                    alert.messageText = "Failed to Import WMP Skin"
                    alert.runModal()
                }
            }
        }
    }
}

// MARK: - Next skin

extension MenuActions {

    @objc func selectNextSkin() { Self.pick(Self.skinRow(steppingBy: 1)) }
    @objc func selectPreviousSkin() { Self.pick(Self.skinRow(steppingBy: -1)) }

    /// The row `step` from the current one in the on-screen family's skin list, wrapping; nil when it has none.
    static func skinRow(steppingBy step: Int) -> NSMenuItem? {
        let skins = ContextMenuBuilder.skinRows(for: WindowManager.shared.uiMode)
        return index(steppingBy: step, from: skins.firstIndex { $0.state == .on }, count: skins.count).map { skins[$0] }
    }

    /// Sends a skin row's own action, so it switches exactly as picking the row from the Skins menu does.
    static func pick(_ row: NSMenuItem?) {
        guard let row, let action = row.action else { return }
        NSApp.sendAction(action, to: row.target, from: row)
    }

    /// The row `step` (1 or -1) from `current` in a list of `count`, wrapping; without a current one, the
    /// first or the last. Nil in an empty list.
    static func index(steppingBy step: Int, from current: Int?, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return ((current ?? (step > 0 ? -1 : count)) + step + count) % count
    }
}

// MARK: - Removing a skin

extension MenuActions {

    /// A skin "Remove …" can take away: the family's current skin, when the user installed it.
    enum RemovableSkin {
        case classic(URL)
        case modernFamily(ModernSkinEngine.SkinInfo, ModernSkinFamily)
        case winampModern(WinampModernImportedSkin)
        case wmp(name: String)
        case audion(name: String)
        case sonique(name: String)
        case aimp(name: String)
        case plexamp(name: String)

        var name: String {
            switch self {
            case .classic(let url): return url.deletingPathExtension().lastPathComponent
            case .modernFamily(let skin, _): return skin.name
            case .winampModern(let skin): return skin.name
            case .wmp(let name), .audion(let name), .sonique(let name), .aimp(let name), .plexamp(let name): return name
            }
        }
    }

    static func removableSkin(for mode: PlayerUIMode) -> RemovableSkin? {
        switch mode {
        case .classic:
            return WindowManager.shared.removableClassicSkinURL().map(RemovableSkin.classic)
        case .modern, .metal:
            guard let family = mode.modernSkinFamily,
                  let skin = ModernSkinEngine.shared.removableSkin(for: family) else { return nil }
            return .modernFamily(skin, family)
        case .winampModern:
            return WinampModernSkinImporter.shared.removableSelectedSkin().map(RemovableSkin.winampModern)
        case .wmp:
            guard AppCapabilities.supports(.wmpSkinMode) else { return nil }
            return WMPSkinImporter().selection.name.map { .wmp(name: $0) }
        case .audion:
            guard AppCapabilities.supports(.audionFaceMode) else { return nil }
            return AudionFaceImporter().selection.name.map { .audion(name: $0) }
        case .sonique:
            guard AppCapabilities.supports(.soniqueSkinMode) else { return nil }
            return SoniqueSkinImporter().selection.name.map { .sonique(name: $0) }
        case .aimp:
            guard AppCapabilities.supports(.aimpSkinMode) else { return nil }
            return AIMPSkinImporter().selection.name.map { .aimp(name: $0) }
        case .plexamp:
            guard AppCapabilities.supports(.plexampSkinMode) else { return nil }
            return PlexampSkinImporter().selection.name.map { .plexamp(name: $0) }
        case .cube:
            return nil
        }
    }

    /// Removes the current skin of the family named by the item's `representedObject` (its
    /// `PlayerUIMode`), after asking. A trashed skin can be recovered from the Trash; a
    /// `.wmz` skin's installed copy is deleted, and the file it was imported from is untouched.
    /// The family falls back to its built-in skin.
    @MainActor @objc func removeCurrentSkin(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? PlayerUIMode,
              let skin = Self.removableSkin(for: mode) else { return }
        let alert = NSAlert()
        alert.messageText = "Remove Skin?"
        switch skin {
        case .wmp, .audion, .sonique, .aimp, .plexamp:
            alert.informativeText = "\u{201c}\(skin.name)\u{201d} will be removed from NullPlayer. "
                + "The original downloaded file is not affected."
        case .classic, .modernFamily, .winampModern:
            alert.informativeText = "\u{201c}\(skin.name)\u{201d} will be moved to the Trash."
        }
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // The families whose removal finishes later post it again then.
        defer { NotificationCenter.default.post(name: SkinCatalog.didRemoveSkin, object: nil) }
        let wm = WindowManager.shared
        let isOnScreen = wm.uiMode == mode
        do {
            switch skin {
            case .classic(let url):
                try wm.trashClassicSkin(at: url)
                if isOnScreen { SkinLoadingOverlay.shared.run { wm.loadBundledDefaultSkin() } }
            case .modernFamily(let info, let family):
                try ModernSkinEngine.shared.trashSkin(info, family: family)
                if isOnScreen { SkinLoadingOverlay.shared.run { ModernSkinEngine.shared.loadDefaultSkin(for: family) } }
            case .winampModern(let wal):
                let importer = WinampModernSkinImporter.shared
                try importer.trashSkin(wal)
                guard isOnScreen, let next = importer.selectedSkin() else { return }
                SkinLoadingOverlay.shared.run {
                    (wm.mainWindowController as? WinampModernMainWindowController)?.loadSkin(at: next.archiveURL)
                    wm.ensureAllWindowsOnScreen()
                }
            case .wmp(let name):
                removeWMPSkin(named: name)
            case .audion(let name):
                removeAudionFace(named: name)
            case .sonique(let name):
                removeSoniqueSkin(named: name)
            case .aimp(let name):
                removeAIMPSkin(named: name)
            case .plexamp(let name):
                removePlexampSkin(named: name)
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func removeWMPSkin(named name: String) {
        let importer = WMPSkinImporter()
        Task {
            do {
                try await importer.removeSkin(named: name)
                await MainActor.run {
                    // The skin's per-skin effects-slot settings go with it; a later re-import
                    // starts from the app's defaults rather than inheriting a stale record.
                    WMPVisualizationSettingsStore(defaults: importer.defaults).forget(skin: name)
                    (WindowManager.shared.mainWindowController as? WMPMainWindowController)?.resetToUnskinned()
                    NotificationCenter.default.post(name: SkinCatalog.didRemoveSkin, object: nil)
                }
            } catch {
                _ = await MainActor.run { NSAlert(error: error).runModal() }
            }
        }
    }
}

// MARK: - Audion Faces actions

/// The Skins menu's Audion entries; all but Get More are `SkinFileMainWindow`'s.
@MainActor
extension MenuActions {

    @objc func setAudionMode() { AudionFaceMainWindowController.switchToFamily() }

    @objc func selectAudionFace(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        AudionFaceMainWindowController.chooseSkin(named: name)
    }

    @objc func loadAudionFaceFromFile() { AudionFaceMainWindowController.loadSkinFromFile() }

    @objc func getMoreAudionFaces() {
        guard let url = URL(string: "https://download.panic.com/audion/") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc func openAudionFacesFolder() { AudionFaceMainWindowController.openSkinsFolder() }

    fileprivate func removeAudionFace(named name: String) { AudionFaceMainWindowController.removeInstalledSkin(named: name) }
}
