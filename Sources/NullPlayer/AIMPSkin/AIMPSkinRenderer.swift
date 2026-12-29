import CoreGraphics
import CoreText
import Foundation

/// Draws a form (or one layout item of it) into an image, top-left origin, one skin pixel per
/// point. The layout rules are `reference/layout.md`:
/// - an `item` docks by `Alignment`, each edge's items by `AlignmentLevel`; items with none run
///   down from the top; `laClient` items share what is left along the parent's `LayoutDirection`;
///   `AlignmentMargins` then insets it (`AIMPSkinAlignment`). `AutoHide` takes an item out while its
///   parent is too small for it; a dock site holds a form of the skin's (`AIMPSkinDockSites`);
/// - a `control` is placed by `PlaceInfo`: Delphi anchors (left, top, right, bottom), margins from
///   each side of the parent, and a size;
/// - a `LayoutTabbedGroup` shows its active page; `Visible`/`InitialVisible` `False` hides; a
///   `Visibility` binding hides when its source (an item's visibility, a provider's pin), shaped by
///   its `Expression`, is 0.
///
/// It runs on a thread with a deep stack (`AIMPSkinWorker.hasDeepStack`): a skin's layout reads
/// through itself many levels down. How big each window is drawn is `AIMPSkinWindowMeasure.swift`'s.
enum AIMPSkinRenderer {
    static func frame(_ skin: AIMPSkin, size: CGSize, item rootName: String? = nil, form formName: String? = nil,
                      host: AIMPSkinHostState = .init(), state: AIMPSkinState = .init(),
                      interaction: AIMPSkinInteraction = .init(), windowIsKey: Bool = false, scale: CGFloat = 1) -> AIMPSkinFrame? {
        precondition(AIMPSkinWorker.hasDeepStack, "AIMP skin layout needs a deep stack (AIMPSkinWorker)")
        let flow = AIMPSkinDataflow(skin: skin, host: host, state: state)
        // `scale` device pixels per skin pixel: drawn at the screen's resolution, what NullPlayer
        // draws itself (text, the VU meters, the spectrum) is sharp at any UI size.
        let scale = max(1, scale)
        // Checked as doubles first: an infinite or NaN size would trap converting to `Int`.
        let sides = 0...CGFloat(AIMPSkinPolicy.frameSide)
        guard sides.contains(size.width * scale), sides.contains(size.height * scale) else { return nil }
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, width * height <= AIMPSkinPolicy.decodedPixels,
              let layout = AIMPSkinLayout(flow: flow, form: formName, interaction: interaction).tree(size: size, item: rootName, form: formName),
              let context = canvas(width: width, height: height, scale: scale) else { return nil }
        AIMPSkinPainter(flow: flow, context: context, windowIsKey: windowIsKey).paint(layout.root, asItem: layout.rootIsItem)
        guard var frame = context.makeImage().map({ AIMPSkinFrame(image: $0, layout: layout, scale: scale) }) else { return nil }
        // A running effect is drawn by the window over the display: what the skin draws over the display
        // is painted again, alone, to go over the effect.
        if state.script.visualMode == .effects, !frame.visualizations.isEmpty, let context = canvas(width: width, height: height, scale: scale) {
            context.clip(to: frame.visualizations)
            AIMPSkinPainter(flow: flow, context: context, windowIsKey: windowIsKey, coversEffects: true)
                .paint(layout.root, asItem: layout.rootIsItem)
            frame.effectsCover = context.makeImage()
        }
        return frame
    }

    /// A clear canvas of `width` x `height` device pixels, drawn on in skin pixels from its top left.
    private static func canvas(width: Int, height: Int, scale: CGFloat) -> CGContext? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        // The skin's pictures keep their pixels at a whole-number scale, as the window showed them
        // scaled up before; smoothed in between.
        context.interpolationQuality = scale == 1 || scale != scale.rounded() ? .high : .none
        return context
    }
}
