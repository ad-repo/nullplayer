import CoreGraphics
import Foundation

// The items and bindings of a skin's XML forms, read into the model (`AIMPSkinItem`, `AIMPSkinBindings`).

extension AIMPSkinItem {
    convenience init(_ node: AIMPNode, compile: (AIMPNode) -> AIMPSkinControl, names: AIMPSkinIndex.Names) {
        let props = node.properties
        let order = node.children.map(\.tag)
        self.init(name: node["name"], className: node["class"], isItem: node.tag == "item", layout: Layout(node),
                  bindings: AIMPSkinBindings(node, names: names), texture: props["Texture"]?.reference,
                  color: AIMPSkinColor(props["Color"]), declaresColor: !(props["Color"]?.reference ?? "").isEmpty,
                  items: (node.child("items")?.children("item") ?? []).map { AIMPSkinItem($0, compile: compile, names: names) },
                  controls: (node.child("controls")?.children("control") ?? []).map(compile),
                  itemsFirst: (order.firstIndex(of: "items") ?? .max) < (order.firstIndex(of: "controls") ?? .max),
                  tag: props["Tag"]?["value"], writtenMargins: AIMPNode.writtenNumbers(props["PlaceInfo"]?["margins"]),
                  clipsChildren: props["ClipChildren"]?.reference != "False")
    }
}

extension AIMPSkinItem.Layout {
    init(_ node: AIMPNode) {
        let props = node.properties
        isTabbedGroup = node["class"] == "LayoutTabbedGroup"
        dock = props["Alignment"].map { AIMPSkinDock($0.reference) }
        level = Int(props["AlignmentLevel"]?.reference ?? "") ?? 0
        margins = AIMPSkinImage.Margins(props["AlignmentMargins"]?.reference)
        size = AIMPNode.size(props["Size"]?.reference)
        sizeMinimal = AIMPNode.size(props["SizeMinimal"]?.reference)
        sizeMaximal = AIMPNode.size(props["SizeMaximal"]?.reference)
        autoHide = props["AutoHide"]?.reference == "True"
        autoHideThreshold = Double(props["AutoHideParentSizeThreshold"]?.reference ?? "").flatMap { $0 > 0 ? $0 : nil }
        autoSize = props["AutoSize"]?.reference != "False"
        isRow = props["LayoutDirection"]?.reference != "ldVertical"
        fixedWidth = props["AllowResizeByWidth"]?.reference == "False"
        fixedHeight = props["AllowResizeByHeight"]?.reference == "False"
        splitter = node["class"] == "LayoutSplitView" ? props["TextureSplitter"]?.reference : nil
        savedShown = (props["Visible"]?.reference != "False" && props["InitialVisible"]?.reference != "False") || autoHide
    }

    /// The layout as a script set its `SizeMinimal` and `SizeMaximal` (`AIMPSkinState.Object.properties`,
    /// `Set('SizeMinimal.Width', …)`): `.Width`, `.Height`, or `.All` for both, a side not set kept as
    /// the skin wrote it (0 where it wrote none). Flo 4K's slip widens its empty `LayoutTexture`
    /// panel to the screen less 24 px, leaving its bar a 24-px stub at the right (AIMP 5.40, its
    /// window kept as wide as it was). The scripts of 63 installed skins set `SizeMinimal`, 14
    /// `SizeMaximal` (2026-12-14); none sets `Size`. One set as the skin loads is not kept
    /// (`AIMPSkinScript.HostBridge`). A size set to 0 on both sides where the skin wrote none stays
    /// none: a 0 minimum or maximum bounds nothing, and the measures tell none from a written one.
    func scripted(_ set: [String: String]) -> Self {
        var layout = self
        // In key order, so `.All` comes before the side a script set too (each path keeps only its last value).
        for (path, text) in set.sorted(by: { $0.key < $1.key }) {
            let parts = path.lowercased().split(separator: ".")
            guard parts.count == 2, let value = Double(text), value.isFinite else { continue }
            let side = parts[1], number = CGFloat(max(0, value))
            func resized(_ size: CGSize?) -> CGSize? {
                var size = size ?? .zero
                switch side {
                case "width": size.width = number
                case "height": size.height = number
                case "all": size = CGSize(width: number, height: number)
                default: return nil
                }
                return size
            }
            func applied(_ written: CGSize?) -> CGSize? {
                guard let size = resized(written) else { return written }
                return written == nil && size == .zero ? nil : size
            }
            switch parts[0] {
            case "sizeminimal": layout.sizeMinimal = applied(layout.sizeMinimal)
            case "sizemaximal": layout.sizeMaximal = applied(layout.sizeMaximal)
            default: break
            }
        }
        return layout
    }

    /// Whether a script's property path is one of the sizes `scripted` lays out by.
    static func isScriptedSize(_ path: String) -> Bool {
        let parts = path.lowercased().split(separator: ".")
        return parts.count == 2 && ["sizeminimal", "sizemaximal"].contains(parts[0]) && ["width", "height", "all"].contains(parts[1])
    }
}

extension AIMPSkinLink {
    init(_ node: AIMPNode, names: AIMPSkinIndex.Names) {
        self.init(source: node["Source"], pin: node["SourcePin"], target: node["TargetPin"], expression: node["Expression"],
                  textFormat: node["TextFormat"], names: names)
    }
}

extension AIMPSkinBindings {
    init(_ node: AIMPNode, names: AIMPSkinIndex.Names) {
        let property = node.properties["Bindings"]
        let links = (property?.children("link") ?? []).flatMap { link -> [AIMPSkinLink] in
            // A link that names only an action (`<link Source="acPlayerPlayPause"/>`, AIMP 3 skins'
            // AyonPlayer) binds the control to it: its Action, and its State for a key that lights.
            guard let source = link["Source"], link["SourcePin"] == nil, link["TargetPin"] == nil, AIMPAction(source) != nil else {
                return [AIMPSkinLink(link, names: names)]
            }
            // Its other attributes come along (`Expression="not Value"` shapes the lamp).
            return ["Action", "State"].map { pin in
                AIMPSkinLink(source: source, pin: pin, target: pin, expression: link["Expression"], textFormat: link["TextFormat"], names: names)
            }
        }
        self.init(links: links, declared: property != nil)
    }
}
