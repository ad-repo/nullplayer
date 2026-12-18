import AppKit

/// The cube's menu, laid out like every other family's (`ContextMenuBuilder.buildSkinFamilyMenu`): Switch to
/// cPro-Cube, the options, then one "Face N: skin ▸" row per face where the others list their skins. The Skins
/// menu's cPro-Cube submenu and the cube's own right-click.
extension CubeWindowController {
    /// The cube on screen, or nil before cube mode is on.
    static var current: CubeWindowController? { WindowManager.shared.mainWindowController as? CubeWindowController }

    /// Usable before cube mode is on: a choice made then is saved and used when the cube opens.
    static func cubeMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector?, target: AnyObject = CubeMenuTarget.shared,
                  isOn: Bool = false) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = action == nil ? nil : target
            if isOn { item.state = .on }
            return item
        }

        // A cPro skin is a `.wal` skin, so it comes from, and lands in, the same place as Modern's.
        var options = [
            item("Get More Skins...", #selector(MenuActions.getMoreWinampModernSkins), target: MenuActions.shared),
            item("Open Skins Folder...", #selector(MenuActions.openWinampModernSkinsFolder), target: MenuActions.shared),
        ]
        let speeds = NSMenu()
        for speed in CubeIdleRotation.allCases {
            let choice = item(speed.title, #selector(CubeMenuTarget.chooseIdleRotation(_:)),
                              isOn: CubeState.idleRotation == speed)
            choice.tag = speed.rawValue
            speeds.addItem(choice)
        }
        let idleItem = item("Idle Rotation", nil)
        idleItem.submenu = speeds
        options.append(idleItem)
        if let cube = current {
            options.append(item("Zen Mode", #selector(CubeMenuTarget.toggleZen), isOn: cube.isZen))
            options.append(item("Center on Screen", #selector(CubeMenuTarget.centreOnScreen)))
        }

        let names = CubeState.faceSkinNames
        let skins = CubeState.classicProSkins()
        // A face is a slot, not a skin, so no face is checked: the check is on its skin, one level down.
        let faces: [NSMenuItem] = skins.isEmpty ? [] : CubeFace.allCases.map { face in
            let row = item("Face \(face.rawValue + 1): \(names[face.rawValue])", nil)
            row.representedObject = face
            let choices = skins.map { skin in
                let choice = item(skin.name, #selector(CubeMenuTarget.chooseSkin(_:)),
                                  isOn: names[face.rawValue] == skin.name)
                choice.representedObject = CubeMenuTarget.Choice(face: face, url: skin.archiveURL)
                return choice
            }
            let submenu = NSMenu()
            let rows = ContextMenuBuilder.groupsSkinsAlphabetically
                ? ContextMenuBuilder.groupedAlphabetically(choices, over: ContextMenuBuilder.groupedSkinsFlatListLimit)
                : choices
            rows.forEach(submenu.addItem)
            row.submenu = submenu
            return row
        }

        let switchItem = WindowManager.shared.uiMode == .cube ? nil
            : item("Switch to \(PlayerUIMode.cube.displayName)", #selector(CubeMenuTarget.switchToCube))
        let menu = ContextMenuBuilder.buildSkinFamilyMenu(switchItem: switchItem, options: options, skins: [faces])
        menu.delegate = CubeMenuTarget.shared
        return menu
    }
}

/// The cube menu's target: menus are built before, and outlive, any one cube controller.
final class CubeMenuTarget: NSObject, NSMenuDelegate {
    static let shared = CubeMenuTarget()

    struct Choice {
        let face: CubeFace
        let url: URL
    }

    /// Hovering "Face N" turns a running cube to that face, so the skin is picked for a face you see.
    /// Unlike the Viz Cube's menu, no face is checked: these rows sit where a family lists its skins.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard let face = item?.representedObject as? CubeFace else { return }
        CubeWindowController.current?.turntable.turn(to: face)
    }

    @objc func switchToCube() {
        guard CubeState.classicProSkins().isEmpty else {
            return SkinLoadingOverlay.shared.run { WindowManager.shared.reloadUI(to: .cube) }
        }
        Self.explainNoClassicProSkins()
    }

    /// Why the cube cannot open, and where to get what it needs: on Switch to cPro-Cube, and at launch
    /// when the cube was the saved mode (`WindowManager`'s init falls back to Modern).
    static func explainNoClassicProSkins() {
        let alert = NSAlert()
        alert.messageText = "No ClassicPro Skins Installed"
        alert.informativeText = "cPro-Cube puts six ClassicPro (cPro) skins on the faces of a cube, and none are "
            + "installed yet.\n\nClassicPro skins are Winamp 5 .wal skins with \u{201c}cPro\u{201d} or "
            + "\u{201c}ClassicPro\u{201d} in their name. Add at least one to the Modern skins folder: one skin "
            + "can fill every face, or add six for a different skin on each. Then choose Skins \u{25b8} cPro-Cube \u{25b8} Switch to cPro-Cube."
        alert.addButton(withTitle: "Get Skins...")
        alert.addButton(withTitle: "Open Skins Folder")
        alert.addButton(withTitle: "OK")
        switch alert.runModal() {
        case .alertFirstButtonReturn: MenuActions.shared.getMoreWinampModernSkins()
        case .alertSecondButtonReturn: MenuActions.shared.openWinampModernSkinsFolder()
        default: break
        }
    }

    @objc func chooseIdleRotation(_ sender: NSMenuItem) {
        CubeState.idleRotation = CubeIdleRotation(rawValue: sender.tag) ?? .off
        CubeWindowController.current?.turntable.idleRotationDidChange()
    }

    @objc func toggleZen() {
        guard let cube = CubeWindowController.current else { return }
        cube.setZen(!cube.isZen)
    }

    @objc func centreOnScreen() { CubeWindowController.current?.turntable.centreWindowOnScreen() }

    @objc func chooseSkin(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? Choice else { return }
        if let cube = CubeWindowController.current {
            return cube.selectSkin(choice.url, for: choice.face)
        }
        var names = CubeState.faceSkinNames
        names[choice.face.rawValue] = choice.url.deletingPathExtension().lastPathComponent
        CubeState.faceSkinNames = names
    }
}
