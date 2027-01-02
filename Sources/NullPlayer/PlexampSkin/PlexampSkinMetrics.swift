import CoreGraphics
import Foundation

/// How big a skin is laid out for a window, and how much it is then scaled (`skins.md` § `scale`, `fit`).
struct PlexampSkinMetrics {
    /// The skin's own size, in its points.
    var layoutSize: CGSize
    /// Window points per skin point.
    var scale: Double

    /// `zoom`: window points per skin point before the skin's own scale rules, the desktop's Font Size
    /// (Plexamp's Normal is 0.8: "a skin lays out in the window's size over 0.8", skins.md § `scale`).
    /// A `fit` design is drawn as large as fits under the `topInset`, whatever the zoom.
    static func compute(_ json: [String: Any], window: CGSize, zoom: Double = 1, topInset: CGFloat = 0) -> PlexampSkinMetrics {
        let w = max(Double(window.width), 1), h = max(Double(window.height), 1)
        // `fit` is one of the `scale` settings (skins.md § *A skin grows with a big window*).
        if let fit = (json["scale"] as? [String: Any])?["fit"] as? [NSNumber], fit.count == 2 {
            let fw = fit[0].doubleValue, fh = fit[1].doubleValue
            let s = min(w / fw, max(h - Double(topInset), 1) / fh)
            return PlexampSkinMetrics(layoutSize: CGSize(width: w / s, height: h / s), scale: s)
        }
        let z = max(zoom, 0.1)
        let m = unzoomed(json, w: w / z, h: h / z)
        return PlexampSkinMetrics(layoutSize: m.layoutSize, scale: m.scale * z)
    }

    private static func unzoomed(_ json: [String: Any], w: Double, h: Double) -> PlexampSkinMetrics {
        let window = CGSize(width: w, height: h)
        if json["scale"] as? Bool == false { return PlexampSkinMetrics(layoutSize: window, scale: 1) }
        let config = (json["scale"] as? [String: Any]) ?? [:]
        func value(_ k: String, _ d: Double) -> Double { (config[k] as? NSNumber)?.doubleValue ?? d }
        let reference = value("reference", 600), maxScale = value("max", 2.5)
        let below = value("below", 360), minScale = value("min", 0.75)
        let belowLong = value("belowLong", below * 16 / 9)
        let shorter = min(w, h), longer = max(w, h)
        var s = 1.0
        if shorter > reference {
            s = min(shorter / reference, maxScale)
            // A design that says how tall it needs (`belowLong`) grows no further than its longer side
            // allows: measured with probe skins in Plexamp's desktop window at four sizes (`reference/harness.md`
            // § *The oracle*); without one it grows by its shorter side alone.
            if config["belowLong"] != nil { s = min(s, longer / belowLong) }
        } else if shorter < below || longer < belowLong {
            s = max(min(shorter / below, longer / belowLong, 1), minScale)
        }
        return PlexampSkinMetrics(layoutSize: CGSize(width: w / s, height: h / s), scale: s)
    }
}
