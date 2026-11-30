import AppKit

/// The Viz Cube's menu — show or hide it, "Face N ▸ engine", Size, Idle Rotation, Center on Screen —
/// the same choices as cPro-Cube's (`CubeWindowController.cubeMenu`), for the Visualizations menu and
/// the cube's own right-click.
extension VizCubeWindowController {
    /// Usable while the cube is closed: a choice made then is saved and used when it opens.
    static func cubeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = VizCubeMenuTarget.shared
        let target = VizCubeMenuTarget.shared
        let cube = current

        let toggle = NSMenuItem(title: cube == nil ? "Show Viz Cube" : "Hide Viz Cube",
                                action: #selector(VizCubeMenuTarget.toggle), keyEquivalent: "")
        toggle.target = target
        toggle.state = cube == nil ? .off : .on
        menu.addItem(toggle)
        menu.addItem(.separator())

        let engines = VizCubeState.engines
        let front = cube?.turntable.front ?? VizCubeState.front
        for face in CubeFace.allCases {
            let item = NSMenuItem(title: "Face \(face.rawValue + 1): \(engines[face.rawValue].displayName)",
                                  action: nil, keyEquivalent: "")
            // Checked: the face in front, which hovering the item turns the cube to.
            item.representedObject = face
            item.state = face == front ? .on : .off
            let submenu = NSMenu()
            for type in VisualizationType.allCases {
                let choice = NSMenuItem(title: type.displayName, action: #selector(VizCubeMenuTarget.chooseEngine(_:)),
                                        keyEquivalent: "")
                choice.target = target
                choice.representedObject = VizCubeMenuTarget.Choice(face: face, engine: type)
                choice.state = engines[face.rawValue] == type ? .on : .off
                submenu.addItem(choice)
            }
            item.submenu = submenu
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let sizes = NSMenu()
        for (title, edge) in CubeSize.menuEdges {
            let choice = NSMenuItem(title: "\(title) (\(Int(edge)))", action: #selector(VizCubeMenuTarget.chooseSize(_:)),
                                    keyEquivalent: "")
            choice.target = target
            choice.representedObject = edge
            choice.state = VizCubeState.edge == edge ? .on : .off
            sizes.addItem(choice)
        }
        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)

        let speeds = NSMenu()
        for speed in CubeIdleRotation.allCases {
            let choice = NSMenuItem(title: speed.title, action: #selector(VizCubeMenuTarget.chooseIdleRotation(_:)),
                                    keyEquivalent: "")
            choice.target = target
            choice.tag = speed.rawValue
            choice.state = VizCubeState.idleRotation == speed ? .on : .off
            speeds.addItem(choice)
        }
        let idleItem = NSMenuItem(title: "Idle Rotation", action: nil, keyEquivalent: "")
        idleItem.submenu = speeds
        menu.addItem(idleItem)

        if cube != nil {
            let centre = NSMenuItem(title: "Center on Screen", action: #selector(VizCubeMenuTarget.centreOnScreen),
                                    keyEquivalent: "")
            centre.target = target
            menu.addItem(centre)
        }
        return menu
    }
}

/// The Viz Cube menu's target: menus are built before, and outlive, any one cube.
final class VizCubeMenuTarget: NSObject, NSMenuDelegate {
    static let shared = VizCubeMenuTarget()

    struct Choice {
        let face: CubeFace
        let engine: VisualizationType
    }

    /// Hovering "Face N" turns an open cube to that face, so the engine is picked for a face you see.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard let face = item?.representedObject as? CubeFace,
              let cube = VizCubeWindowController.current else { return }
        cube.turntable.turn(to: face)
        for other in menu.items where other.representedObject is CubeFace {
            other.state = other === item ? .on : .off
        }
    }

    @objc func toggle() { VizCubeWindowController.toggle() }

    @objc func chooseEngine(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? Choice else { return }
        if let cube = VizCubeWindowController.current { return cube.setEngine(choice.engine, for: choice.face) }
        var engines = VizCubeState.engines
        engines[choice.face.rawValue] = choice.engine
        VizCubeState.engines = engines
    }

    @objc func chooseSize(_ sender: NSMenuItem) {
        guard let edge = sender.representedObject as? CGFloat else { return }
        if let cube = VizCubeWindowController.current { return cube.setEdge(edge) }
        VizCubeState.edge = edge
    }

    @objc func chooseIdleRotation(_ sender: NSMenuItem) {
        VizCubeState.idleRotation = CubeIdleRotation(rawValue: sender.tag) ?? .off
        VizCubeWindowController.current?.turntable.idleRotationDidChange()
    }

    @objc func centreOnScreen() { VizCubeWindowController.current?.centreOnScreen() }
}
