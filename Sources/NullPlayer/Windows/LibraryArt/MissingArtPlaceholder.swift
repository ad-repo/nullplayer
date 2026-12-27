import AppKit

/// The picture the library's art views (Flow, Tiles, the album screen) draw for an item with no art:
/// a quiet CD, or an image the user chose under Libraries ▸ Missing Album Art.
@MainActor
enum MissingArtPlaceholder {
    /// Posted when the user chooses or removes their own image; the open art views redraw.
    static let didChangeNotification = Notification.Name("MissingArtPlaceholderDidChange")

    /// The chosen image's `PictureOverrides` id.
    static let overrideID = "missing-album-art"

    static var isCustom: Bool { PictureOverrides.has(overrideID) }

    /// The image to draw now. Read once, then kept until the choice changes.
    static var image: CGImage? {
        if let loaded { return loaded }
        let custom = isCustom ? PictureOverrides.image(overrideID) : nil
        loaded = custom?.cgImage(forProposedRect: nil, context: nil, hints: nil) ?? MissingArtDisc.image
        return loaded
    }
    private static var loaded: CGImage?

    /// How the image sits in a cover's box: the user's own fills it as a cover does, the CD stays whole.
    static var gravity: CALayerContentsGravity { isCustom ? .resizeAspectFill : .resizeAspect }

    /// The last change queued. Each change waits for it, so changes apply in the order the user chose them.
    private static var queued: Task<Bool, Never>?

    /// Queue a change, `work` (its file read and preview included) running after every earlier change.
    /// Call it at the menu action, before anything awaits: the order is the order of the choices.
    static func queue(_ work: @escaping @MainActor () async -> Bool) -> Task<Bool, Never> {
        let previous = queued
        let task = Task { @MainActor () -> Bool in
            _ = await previous?.value
            return await work()
        }
        queued = task
        return task
    }

    /// Use the image in `data`, or the CD again with nil. False when `data` is not an image or the
    /// file could not be written or deleted; the current picture stays. A preview is what is stored,
    /// so `image`, read on the main thread as the views draw, never decodes a full-size photo.
    static func set(_ data: Data?) async -> Bool {
        var preview: Data?
        if let data {
            preview = await Task.detached { NSImage(data: data)?.libraryPreview() }.value
            guard preview != nil else { return false }
        }
        guard await PictureOverrides.set(preview, for: overrideID) else { return false }
        loaded = nil
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
        return true
    }
}

private extension NSImage {
    /// A PNG at most 400 px on its longer side, the size of the art previews it stands in for.
    func libraryPreview() -> Data? {
        guard let source = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, 400 / CGFloat(max(source.width, source.height)))
        let width = max(1, Int(CGFloat(source.width) * scale)), height = max(1, Int(CGFloat(source.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}
