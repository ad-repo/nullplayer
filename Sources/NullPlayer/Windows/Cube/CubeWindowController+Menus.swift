import AppKit

/// The cube's menu — "Face N ▸ skin" and "Size ▸ edge" — for its own right-click and the Skins menu.
extension CubeWindowController {
    /// The cube on screen, or nil before cube mode is on.
    static var current: CubeWindowController? { WindowManager.shared.mainWindowController as? CubeWindowController }

    /// The edges the Size menu offers, in points.
    static let menuEdges: [(title: String, edge: CGFloat)] = [("Extra Small", 300), ("Small", 400), ("Medium", 500),
                                                              ("Large", 600), ("Extra Large", 750)]

    /// The installed skins offered for a face: those whose name says ClassicPro. A skin is still
    /// only kept if it actually reads the engine (`selectSkin`).
    static func classicProSkins() -> [WinampModernImportedSkin] {
        WinampModernSkinImporter.shared.installedSkins()
            .filter { $0.name.range(of: "cpro", options: .caseInsensitive) != nil
                || $0.name.range(of: "classicpro", options: .caseInsensitive) != nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Usable before cube mode is on: a choice made then is saved and used when the cube opens.
    static func cubeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = CubeMenuTarget.shared
        let names = CubeState.faceSkinNames
        let skins = classicProSkins()
        for face in CubeFace.allCases {
            let item = NSMenuItem(title: "Face \(face.rawValue + 1): \(names[face.rawValue])", action: nil,
                                  keyEquivalent: "")
            // Checked: the face in front, which hovering the item turns the cube to.
            item.representedObject = face
            item.state = face == CubeState.front ? .on : .off
            let submenu = NSMenu()
            for skin in skins {
                let choice = NSMenuItem(title: skin.name, action: #selector(CubeMenuTarget.chooseSkin(_:)),
                                        keyEquivalent: "")
                choice.target = CubeMenuTarget.shared
                choice.representedObject = CubeMenuTarget.Choice(face: face, url: skin.archiveURL)
                choice.state = names[face.rawValue] == skin.name ? .on : .off
                submenu.addItem(choice)
            }
            item.submenu = submenu
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sizes = NSMenu()
        // The nearest size is checked: a face's skin may not go as small as the size asked for, so the
        // cube can be a little larger than the size picked.
        let current = CubeState.size.flatMap { size in
            menuEdges.min { abs($0.edge - size.width) < abs($1.edge - size.width) }?.edge
        }
        for (title, edge) in menuEdges {
            let choice = NSMenuItem(title: "\(title) (\(Int(edge)))", action: #selector(CubeMenuTarget.chooseSize(_:)),
                                    keyEquivalent: "")
            choice.target = CubeMenuTarget.shared
            choice.representedObject = edge
            choice.state = current == edge ? .on : .off
            sizes.addItem(choice)
        }
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)
        let idleItem = NSMenuItem(title: "Idle Rotation", action: nil, keyEquivalent: "")
        let speeds = NSMenu()
        for speed in CubeIdleRotation.allCases {
            let choice = NSMenuItem(title: speed.title, action: #selector(CubeMenuTarget.chooseIdleRotation(_:)),
                                    keyEquivalent: "")
            choice.target = CubeMenuTarget.shared
            choice.tag = speed.rawValue
            choice.state = CubeState.idleRotation == speed ? .on : .off
            speeds.addItem(choice)
        }
        idleItem.submenu = speeds
        menu.addItem(idleItem)
        if let cube = CubeWindowController.current {
            let zen = NSMenuItem(title: "Zen Mode", action: #selector(CubeMenuTarget.toggleZen), keyEquivalent: "")
            zen.target = CubeMenuTarget.shared
            zen.state = cube.isZen ? .on : .off
            menu.addItem(zen)
            let centre = NSMenuItem(title: "Center on Screen", action: #selector(CubeMenuTarget.centreOnScreen),
                                    keyEquivalent: "")
            centre.target = CubeMenuTarget.shared
            menu.addItem(centre)
        }
        return menu
    }

    /// The Skins menu's Cube submenu: the switch, then the faces.
    static func familyMenu() -> NSMenu {
        let menu = cubeMenu()
        guard WindowManager.shared.uiMode != .cube else { return menu }
        let switchItem = NSMenuItem(title: "Switch to cPro-Cube", action: #selector(CubeMenuTarget.switchToCube),
                                    keyEquivalent: "")
        switchItem.target = CubeMenuTarget.shared
        menu.insertItem(switchItem, at: 0)
        menu.insertItem(.separator(), at: 1)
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
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard let face = item?.representedObject as? CubeFace,
              let cube = CubeWindowController.current else { return }
        cube.turn(to: face)
        for other in menu.items where other.representedObject is CubeFace {
            other.state = other === item ? .on : .off
        }
    }

    @objc func switchToCube() {
        guard CubeWindowController.classicProSkins().isEmpty else {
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
        CubeWindowController.current?.idleRotationDidChange()
    }

    @objc func toggleZen() {
        guard let cube = CubeWindowController.current else { return }
        cube.setZen(!cube.isZen)
    }

    @objc func centreOnScreen() { CubeWindowController.current?.centreOnScreen() }

    @objc func chooseSize(_ sender: NSMenuItem) {
        guard let edge = sender.representedObject as? CGFloat else { return }
        if let cube = CubeWindowController.current { return cube.setEdge(edge) }
        CubeState.size = CubeSize(edge: edge)
    }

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
