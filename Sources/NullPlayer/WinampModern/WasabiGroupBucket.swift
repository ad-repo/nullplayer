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
        object.preorder.filter(isGroupBucket)
    }

    /// Place the members from the scrolled-to one on. A bucket whose members state no size
    /// (ClassicPro's hidden widget loaders) is only a list for a script to walk, and is left alone.
    static func layOut(_ bucket: WasabiObject) {
        let strip = WinampModernComponentBucketLayout(object: bucket, frame: .zero)
        guard let pitch = pitch(of: bucket, in: strip) else { return }
        let offset = bucket.bucketScrollOffset
        for (index, member) in bucket.children.enumerated() {
            let position = strip.leadingMargin + CGFloat(index - offset) * pitch
            // A margin or pitch no Int holds (1e20, a sliver) leaves that member where it is.
            guard let pixel = Int(exactly: position.rounded()) else { continue }
            _ = member.setAttribute(strip.isVertical ? "y" : "x", value: String(pixel))
        }
    }

    /// `CB_NEXT`/`CB_PREV` and, a boxful at a time, `CB_NEXTPAGE`/`CB_PREVPAGE`.
    static func scroll(_ bucket: WasabiObject, frame: CGRect, by delta: Int, page: Bool) {
        let strip = WinampModernComponentBucketLayout(object: bucket, frame: frame)
        guard let pitch = pitch(of: bucket, in: strip) else { return }
        // Rounded, not floored: Winamp Modern's 55-tall box is four 14-tall entries less one pixel.
        guard let fitting = Int(exactly: ((strip.axisLength + strip.spacing) / pitch).rounded()) else { return }
        // Capped at the member count first: a margin the parser accepts can make `fitting` near Int.max,
        // and the page advance's `offset + visible` would then trap.
        let visible = max(1, min(fitting, bucket.children.count))
        let offset = bucket.bucketScrollOffset
        bucket.bucketScrollOffset = max(0, min(bucket.children.count - visible, offset + (page ? delta * visible : delta)))
        layOut(bucket)
    }

    /// The bucket a `CB_*` button sits beside, when that is one of these. `cbtarget` cannot say:
    /// Winamp Modern's arrows write `cbtarget="bucket"` beside `id="my.bucket"`. In the nearest scope
    /// that holds any bucket, the bucket nearest the button in document order decides, of either
    /// kind, so a thinger's arrows never turn a config menu beside them, nor a menu's arrows a thinger.
    static func beside(_ button: WasabiObject) -> WasabiObject? {
        var scope = button.parent
        while let current = scope {
            let order = layoutOrder(of: current)
            let bucketIndices = order.indices.filter { order[$0].tag.is(.componentBucket) }
            if !bucketIndices.isEmpty {
                guard let here = order.firstIndex(where: { $0 === button }),
                      let nearest = bucketIndices.min(by: { abs($0 - here) < abs($1 - here) }) else { return nil }
                return isGroupBucket(order[nearest]) ? order[nearest] : nil
            }
            scope = current.parent
        }
        return nil
    }

    /// The scope's objects in document order, a bucket's members left out: the bucket is one entry.
    private static func layoutOrder(of object: WasabiObject) -> [WasabiObject] {
        [object] + (object.tag.is(.componentBucket) ? [] : object.children.flatMap(layoutOrder(of:)))
    }

    private static func pitch(of bucket: WasabiObject, in strip: WinampModernComponentBucketLayout) -> CGFloat? {
        guard let extent = bucket.children.first?.attributes[strip.isVertical ? "h" : "w"].flatMap(Double.init),
              extent > 0, extent + strip.spacing > 0 else { return nil }
        return extent + strip.spacing
    }
}
