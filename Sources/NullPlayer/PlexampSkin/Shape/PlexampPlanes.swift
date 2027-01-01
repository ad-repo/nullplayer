import CoreGraphics
import Metal

/// Which part of a scene one pass of the renderer draws.
enum PlexampPass {
    /// All of it, as Boxed shows it.
    case whole
    /// Its backdrop alone: the root's own paint and the children laid over the whole of it that hold nothing to read
    /// or touch (skins.md § `queueBackdrop`).
    case backdrop
    /// The same, laid out for the whole window, behind the queue's column.
    case columnBackdrop
    /// All but its backdrop.
    case objects

    var isBackdrop: Bool { self == .backdrop || self == .columnBackdrop }
}

/// One part of the player on a clear picture of the window's size, which the GPU reads where Core Graphics drew it.
struct PlexampPlane {
    enum Kind: CaseIterable {
        case backdrop, player, queue
        /// All three in one, as Boxed shows them: for a shape that keeps the player in one piece.
        case whole
        /// The track's cover alone, filling it: the back of a sleeve.
        case cover
        /// The track's artist and title down the back of a shut sleeve (`PlexampSpine`).
        case spine
    }

    let context: CGContext
    let texture: MTLTexture

    init?(width: Int, height: Int) {
        guard width > 0, height > 0, let device = PlexampBufferPool.device else { return nil }
        let align = max(64, device.minimumLinearTextureAlignment(for: .rgba8Unorm))
        let rowBytes = (width * 4 + align - 1) / align * align
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        format.usage = .shaderRead
        format.storageMode = .shared
        guard let buffer = PlexampBufferPool.shared.take(rowBytes * height, device),
              let texture = buffer.makeTexture(descriptor: format, offset: 0, bytesPerRow: rowBytes),
              let context = CGContext.premultipliedSRGB(over: buffer, width: width, height: height, rowBytes: rowBytes, cleared: true) else { return nil }
        self.context = context
        self.texture = texture
    }
}

/// A frame of the player in planes, back to front: what a shape puts on its meshes (`PlexampSkinStage.planes`).
struct PlexampPlanes {
    /// The planes with something on them: `whole` alone, or the others, the queue's only while it shows; and the cover's where asked for.
    private(set) var planes: [PlexampPlane.Kind: PlexampPlane] = [:]

    subscript(kind: PlexampPlane.Kind) -> PlexampPlane? { planes[kind] }

    /// What is on each plane there is, back to front.
    var pictures: [CGImage?] { PlexampPlane.Kind.allCases.compactMap { planes[$0] }.map { $0.context.picture() } }

    /// A plane kept from an earlier frame.
    mutating func add(_ kept: PlexampPlane?, as kind: PlexampPlane.Kind) { planes[kind] = kept }

    mutating func add(_ kind: PlexampPlane.Kind, width: Int, height: Int) -> CGContext? {
        if let made = planes[kind] { return made.context }
        planes[kind] = PlexampPlane(width: width, height: height)
        return planes[kind]?.context
    }
}
