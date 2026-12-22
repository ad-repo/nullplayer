import CoreGraphics
import Foundation

// The items and bindings of a skin's XML forms, read into the model (`AIMPSkinItem`, `AIMPSkinBindings`).

extension AIMPSkinItem {
    /// `parentIsRow`: the direction of the item it sits in (a form's root sits in none: across).
    convenience init(_ node: AIMPNode, parentIsRow: Bool, compile: (AIMPNode) -> AIMPSkinControl, names: AIMPSkinIndex.Names) {
        let props = node.properties
        let layout = Layout(node, parentIsRow: parentIsRow)
        let order = node.children.map(\.tag)
        self.init(name: node["name"], className: node["class"], isItem: node.tag == "item", layout: layout,
                  bindings: AIMPSkinBindings(node, names: names), texture: props["Texture"]?.reference,
                  color: AIMPSkinColor(props["Color"]), declaresColor: !(props["Color"]?.reference ?? "").isEmpty,
                  items: (node.child("items")?.children("item") ?? []).map { AIMPSkinItem($0, parentIsRow: layout.isRow, compile: compile, names: names) },
                  controls: (node.child("controls")?.children("control") ?? []).map(compile),
                  itemsFirst: (order.firstIndex(of: "items") ?? .max) < (order.firstIndex(of: "controls") ?? .max),
                  tag: props["Tag"]?["value"], writtenMargins: AIMPNode.writtenNumbers(props["PlaceInfo"]?["margins"]),
                  clipsChildren: props["ClipChildren"]?.reference != "False",
                  resizeHandler: props["OnResize"]?["value"].flatMap { $0.isEmpty ? nil : $0 })
    }
}

extension AIMPSkinItem.Layout {
    /// Whether a script's property path is one `scripted` lays out by: a `SizeMinimal`, `SizeMaximal`
    /// or `AlignmentMargins` side.
    static func isScripted(_ path: String) -> Bool {
        let parts = path.lowercased().split(separator: ".")
        guard parts.count == 2 else { return false }
        switch parts[0] {
        case "sizeminimal", "sizemaximal": return ["width", "height", "all"].contains(parts[1])
        case "alignmentmargins": return ["left", "top", "right", "bottom", "all"].contains(parts[1])
        default: return false
        }
    }

    /// Whether a script's property path is one the layout reads at run time: `isScripted`'s sizes and
    /// margins, and the `Alignment` and `AutoHideParentSizeThreshold` `scripted` applies. Load-time
    /// assignments to the sizes and margins stay with `isScripted` alone.
    static func isLayoutPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        return isScripted(lower) || lower == "alignment" || lower == "autohideparentsizethreshold"
    }

    /// `parentIsRow`: its parent's direction, which a `laClient` item with no `LayoutDirection` takes. A site
    /// that reads no direction (only `savedShown` or `isTabbedGroup`) passes `true`.
    init(_ node: AIMPNode, parentIsRow: Bool) {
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
        // With none written, by how it docks: a left or right panel stacks its clients down, a top or
        // bottom bar or an item with no `Alignment` sets them across, and a client goes its parent's
        // way, whatever its shape (AIMP 5.40, black-box: Soot's side pane, `reference/layout.md` § Items).
        // As written: a script that docks an item elsewhere (`scripted`) leaves its direction.
        switch (props["LayoutDirection"]?.reference, dock) {
        case ("ldVertical"?, _): isRow = false
        case ("ldHorizontal"?, _): isRow = true
        case (_, .left?), (_, .right?): isRow = false
        case (_, .client?): isRow = parentIsRow
        default: isRow = true
        }
        fixedWidth = props["AllowResizeByWidth"]?.reference == "False"
        fixedHeight = props["AllowResizeByHeight"]?.reference == "False"
        splitter = node["class"] == "LayoutSplitView" ? props["TextureSplitter"]?.reference : nil
        savedShown = (props["Visible"]?.reference != "False" && props["InitialVisible"]?.reference != "False") || autoHide
    }

    /// The layout as a script set its `SizeMinimal` and `SizeMaximal` (`AIMPSkinState.Object.properties`,
    /// `Set('SizeMinimal.Width', …)`): `.Width`, `.Height`, or `.All` for both, a side not set kept as
    /// the skin wrote it (0 where it wrote none); and its `AlignmentMargins` (`.Left`, `.Top`,
    /// `.Right`, `.Bottom`, or `.All`), a side not set as written. Flo 4K's slip widens its empty
    /// `LayoutTexture` panel to the screen less 24 px, leaving its bar a 24-px stub at the right
    /// (AIMP 5.40, its window kept as wide as it was). Soot's settings window sets its dialog layer
    /// to the window's width, pulled back over it by as much (`SizeMinimal.Width` W, margin −W), so
    /// it takes no room beside its panes. The scripts of 63 installed skins set `SizeMinimal`, 14
    /// `SizeMaximal`, 13 `AlignmentMargins` (2026-12-14); none sets `Size`. One set as the skin loads
    /// is not kept (`AIMPSkinScript.HostBridge`). A size or margins set to 0 on every side where the
    /// skin wrote none stay none: a 0 bounds or moves nothing, and the measures tell none from one written.
    func scripted(_ set: [String: String]) -> Self {
        var layout = self
        // In key order, any case, so `.All` comes before the side a script set too (each path keeps only
        // its last value).
        for (path, text) in set.sorted(by: { $0.key.lowercased() < $1.key.lowercased() }) {
            let parts = path.lowercased().split(separator: ".")
            // Its `Alignment` and `AutoHideParentSizeThreshold`: Soot's all-in-one mode docks its
            // playlist's tab column on the right, and hides it below 500 px rather than 450, as AIMP
            // 5.40 shows the wide deck.
            if parts.count == 1 {
                switch parts[0] {
                case "alignment": layout.dock = AIMPSkinDock(text)
                case "autohideparentsizethreshold":
                    if let value = Double(text), value.isFinite { layout.autoHideThreshold = value > 0 ? value : nil }
                default: break
                }
            }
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
            // A margin may be negative (Soot's −W); a skin's is held within a frame's side either way.
            func moved(_ margins: AIMPSkinImage.Margins?) -> AIMPSkinImage.Margins? {
                let bound = Double(AIMPSkinPolicy.frameSide), margin = Int(min(max(value, -bound), bound))
                var margins = margins ?? AIMPSkinImage.Margins()
                switch side {
                case "left": margins.left = margin
                case "top": margins.top = margin
                case "right": margins.right = margin
                case "bottom": margins.bottom = margin
                case "all": margins = AIMPSkinImage.Margins(left: margin, top: margin, right: margin, bottom: margin)
                default: return nil
                }
                return margins
            }
            // 0 on every side over none written is none (`resized` and `moved` give nil for no side).
            func applied<Value: Equatable>(_ written: Value?, _ change: (Value?) -> Value?, none: Value) -> Value? {
                guard let value = change(written) else { return written }
                return written == nil && value == none ? nil : value
            }
            switch parts[0] {
            case "sizeminimal": layout.sizeMinimal = applied(layout.sizeMinimal, resized, none: .zero)
            case "sizemaximal": layout.sizeMaximal = applied(layout.sizeMaximal, resized, none: .zero)
            case "alignmentmargins": layout.margins = applied(layout.margins, moved, none: AIMPSkinImage.Margins())
            default: break
            }
        }
        return layout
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
