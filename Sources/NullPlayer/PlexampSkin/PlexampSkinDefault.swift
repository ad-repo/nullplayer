import Foundation

/// NullPlayer's own Plexamp skin, worn when none is selected or the selected one fails: the cover,
/// the titles, a seek bar and the transport, in the format the family reads, so the fallback runs
/// the same engine as every other skin.
enum PlexampSkinDefault {
    static let json = #"""
    {
      "format": 0, "name": "NullPlayer", "author": "NullPlayer",
      "program": "out color ink, dim;\nvoid main() { ink = #f2f2f2; dim = #8c8c8c; }",
      "landscape": "root",
      "root": { "type": "box", "fill": "#141414", "style": { "flex": 1, "padding": 24, "gap": 16 },
        "landscape": { "style": { "flexDirection": "row", "alignItems": "center" } },
        "children": [
          { "type": "box", "style": { "flex": 1, "minHeight": 0, "minWidth": 0, "alignItems": "center", "justifyContent": "center" },
            "children": [ { "type": "art", "contain": true, "radius": 6, "style": { "width": "100%", "height": "100%", "aspectRatio": 1 } } ] },
          { "type": "box", "style": { "gap": 14 }, "landscape": { "style": { "flex": 1 } }, "children": [
            { "type": "box", "children": [
              { "type": "text", "text": "{title}", "size": 20, "weight": "700", "lines": 1, "color": "=ink" },
              { "type": "text", "text": "{artist}[ · {album}]", "size": 14, "lines": 1, "color": "=dim" } ] },
            { "type": "seek", "color": "=ink", "track": "#3a3a3a", "style": { "height": 20 } },
            { "type": "box", "style": { "flexDirection": "row", "justifyContent": "space-between" }, "children": [
              { "type": "text", "text": "{time}", "size": 12, "color": "=dim" },
              { "type": "text", "text": "{end}", "size": 12, "color": "=dim" } ] },
            { "type": "box", "style": { "flexDirection": "row", "justifyContent": "center", "alignItems": "center", "gap": 28 }, "children": [
              { "type": "button", "action": "prev", "label": "Previous", "style": { "width": 40, "height": 40, "alignItems": "center", "justifyContent": "center" },
                "children": [ { "type": "icon", "icon": "previous", "color": "=ink", "style": { "width": 22, "height": 22 } } ] },
              { "type": "button", "action": "toggle", "label": "Play or pause", "style": { "width": 52, "height": 52, "alignItems": "center", "justifyContent": "center" },
                "children": [ { "type": "icon", "icon": "=playing ? \"pause\" : \"play\"", "color": "=ink", "style": { "width": 30, "height": 30 } } ] },
              { "type": "button", "action": "next", "label": "Next", "style": { "width": 40, "height": 40, "alignItems": "center", "justifyContent": "center" },
                "children": [ { "type": "icon", "icon": "next", "color": "=ink", "style": { "width": 22, "height": 22 } } ] },
              { "type": "button", "action": "menu", "label": "Menu", "style": { "width": 40, "height": 40, "alignItems": "center", "justifyContent": "center" },
                "children": [ { "type": "icon", "icon": "more", "color": "=dim", "style": { "width": 22, "height": 22 } } ] } ] },
            { "type": "volume", "color": "=dim", "track": "#2a2a2a", "style": { "height": 16 } } ] } ] }
    }
    """#

    static func skin() throws -> PlexampSkin {
        guard let json = try JSONSerialization.jsonObject(with: Data(Self.json.utf8)) as? [String: Any] else {
            throw PlexampSkinLoadError(code: "PLX0002", message: "the default skin isn't JSON")
        }
        return try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/default.json"), name: "NullPlayer", json: json, root: nil))
    }
}
