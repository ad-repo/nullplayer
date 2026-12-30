import Foundation

/// A `<componentbucket wndtype="X">` with its members on screen: Winamp's own config-page menu.
///
/// The members (`populateComponentBuckets`) form a strip along the bucket's axis, in the box
/// arithmetic a thinger's attributes already use. Every slot is the size of the **first** member,
/// whatever the others declare: Big Bento's first entry is 14 tall and its other six 18, and its
/// 100-tall bucket holds all seven only at a 14 pitch, which is what Winamp draws.
enum WasabiGroupBucket {
    static func isGroupBucket(_ object: WasabiObject) -> Bool {
        object.tag.is(.componentBucket) && object.attributes["wndtype"]?.isEmpty == false
    }

    static func buckets(beneath object: WasabiObject) -> [WasabiObject] {
        (isGroupBucket(object) ? [object] : []) + object.children.flatMap(buckets(beneath:))
    }

    private static let offsetKey = "nullplayer.bucketoffset"

    /// Place the members from the scrolled-to one on. A bucket whose members state no size
    /// (ClassicPro's hidden widget loaders) is only a list for a script to walk, and is left alone.
    static func layOut(_ bucket: WasabiObject) {
        let strip = WinampModernComponentBucketLayout(object: bucket, frame: .zero)
        guard let pitch = pitch(of: bucket, in: strip) else { return }
        let offset = Int(bucket.attributes[offsetKey] ?? "") ?? 0
        for (index, member) in bucket.children.enumerated() {
            let position = strip.leadingMargin + CGFloat(index - offset) * pitch
            _ = member.setAttribute(strip.isVertical ? "y" : "x", value: String(Int(position.rounded())))
        }
    }

    /// `CB_NEXT`/`CB_PREV` and, a boxful at a time, `CB_NEXTPAGE`/`CB_PREVPAGE`.
    static func scroll(_ bucket: WasabiObject, frame: CGRect, by delta: Int, page: Bool) {
        let strip = WinampModernComponentBucketLayout(object: bucket, frame: frame)
        guard let pitch = pitch(of: bucket, in: strip) else { return }
        // Rounded, not floored: Winamp Modern's 55-tall box is four 14-tall entries less one pixel.
        let visible = max(1, Int(((strip.axisLength + strip.spacing) / pitch).rounded()))
        let offset = Int(bucket.attributes[offsetKey] ?? "") ?? 0
        let next = max(0, min(bucket.children.count - visible, offset + (page ? delta * visible : delta)))
        _ = bucket.setAttribute(offsetKey, value: String(next))
        layOut(bucket)
    }

    /// The bucket a `CB_*` button sits beside, when that is one of these. `cbtarget` cannot say:
    /// Winamp Modern's arrows write `cbtarget="bucket"` beside `id="my.bucket"`. The nearest bucket of
    /// either kind decides, so a thinger's arrows never turn a config menu elsewhere in the window.
    static func beside(_ button: WasabiObject) -> WasabiObject? {
        var scope = button.parent
        while let current = scope {
            if let bucket = firstBucket(beneath: current) { return isGroupBucket(bucket) ? bucket : nil }
            scope = current.parent
        }
        return nil
    }

    private static func firstBucket(beneath object: WasabiObject) -> WasabiObject? {
        for child in object.children {
            if child.tag.is(.componentBucket) { return child }
            if let found = firstBucket(beneath: child) { return found }
        }
        return nil
    }

    private static func pitch(of bucket: WasabiObject, in strip: WinampModernComponentBucketLayout) -> CGFloat? {
        guard let extent = bucket.children.first?.attributes[strip.isVertical ? "h" : "w"].flatMap(Double.init),
              extent > 0, extent + strip.spacing > 0 else { return nil }
        return extent + strip.spacing
    }
}
