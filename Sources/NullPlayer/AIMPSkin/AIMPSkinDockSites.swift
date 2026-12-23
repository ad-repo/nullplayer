import Foundation

/// Dock sites: a `LayoutDockSite` item in the main form holds another of the skin's forms (Bliss
/// Compact Dark's and Telos's playlist, Acubens' library and visualization) where AIMP would
/// otherwise open it as a window. `.acs4` names the form by `ControlName`, `.acs5` by its
/// `AllowedForms`' `default`; `InitialDocked` `False` starts it as a window. Scripts move it
/// between the two (`form.Dock`, `form.Undock`: A4 3.2's layouts, Red Bias's).
///
/// While docked, the painter lays the form out in its site inside one item named after the form
/// (`holder`), so the keys that show and hide the form (`PlaylistFrame.Visible`) show and hide it
/// in place, and its window stays closed. `ContentExtends` (l, t, r, b) lays the form out that much
/// past the site's edges, and the site clips it: the docked form's own window frame falls outside
/// (KibTech's 48 px, DEFIX Hi-End's 6).
enum AIMPSkinDockSites {
    struct Site: Sendable {
        /// The form the site holds.
        let form: String
        let initiallyDocked: Bool
    }

    /// A site as the main form's XML gives it, with the markup of the item the painter lays the
    /// form out in while it is docked (`AIMPSkinIndex.holders`).
    struct Marked: Sendable {
        let site: Site
        let holder: AIMPNode
    }

    /// The form a site names, and whether it starts docked; nil for an item that is no site.
    static func form(ofSite item: AIMPNode) -> (name: String, docked: Bool)? {
        guard item.tag == "item", item["class"] == "LayoutDockSite" else { return nil }
        let props = item.properties
        guard let name = props["ControlName"]?["value"] ?? props["AllowedForms"]?["default"], !name.isEmpty else { return nil }
        return (name, props["InitialDocked"]?["value"] != "False")
    }

    /// The main form's sites by name, for the forms `reading` finds, each under the name `reading`
    /// gives it (the companion's spelling where the skin names one form two ways: its documents and
    /// forms are found without regard to case). A form takes the first site that names it, however
    /// it is spelled.
    static func sites(in main: AIMPNode, reading: (String) -> (name: String, form: AIMPNode)?) -> [String: Marked] {
        var sites: [String: Marked] = [:]
        var placed: Set<String> = []
        for item in main.descendants() {
            // A name an earlier site took keeps that site; checked before `reading` registers the form.
            // A site naming the main form itself would hold the form that holds it, without end.
            // The two folds stay as they are: `lowercased()` for the forms taken, `caseInsensitiveCompare`
            // for the main form. Folding both one way would change which site wins for non-ASCII names.
            guard let site = item["name"], sites[site] == nil, let named = form(ofSite: item), !placed.contains(named.name.lowercased()),
                  named.name.caseInsensitiveCompare(main["name"] ?? AIMPFormRole.mainForm) != .orderedSame,
                  named.name.caseInsensitiveCompare(AIMPFormRole.mainForm) != .orderedSame,
                  let read = reading(named.name) else { continue }
            // `reading` (the caller's registration of the form) is last: it runs only once every check above holds.
            placed.insert(named.name.lowercased())
            sites[site] = Marked(site: Site(form: read.name, initiallyDocked: named.docked),
                                 holder: holder(read.name, of: read.form, extends: AIMPNode.numbers(item.properties["ContentExtends"]?["value"])))
        }
        return sites
    }

    /// The item a docked form's items and controls sit in, filling the site.
    private static func holder(_ name: String, of form: AIMPNode, extends: [Int]) -> AIMPNode {
        var props = [AIMPNode.property("Alignment", "laClient")]
        if extends.count == 4 { props.append(AIMPNode.property("AlignmentMargins", extends.map { String(-$0) }.joined(separator: ","))) }
        return AIMPNode.element("item", ["class": "LayoutItem", "name": name],
                                [AIMPNode.propertyList(props)] + form.children.filter { $0.tag == "items" || $0.tag == "controls" })
    }
}
