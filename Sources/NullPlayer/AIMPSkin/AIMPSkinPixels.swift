import CoreGraphics
import Foundation
import os

/// The decoded pixels of one skin's pictures, never more than `limit` at once
/// (`AIMPSkinPolicy.residentPixels`). A picture decodes when it is first drawn, not as the skin
/// loads: the photo-realistic decks carry up to four times the budget in pictures (Mayak-203's
/// alternative reels, one set shown at a time), of which a window draws a fraction. When a decode
/// would pass the budget, the pictures drawn longest ago are let go, to decode again if drawn again.
///
/// One frame (one layout pass, `beginFrame`) whose own pictures pass the budget would let go of
/// pictures it drew and decode them all again every frame: a crafted skin's gigabyte a frame. The
/// first such frame starves the budget: from then on no picture decodes, those not resident draw
/// nothing, and it is logged once. The photo-realistic decks draw well under it a frame (IZOT's
/// playing frame ~295 Mpx of its 1.1 Gpx).
///
/// One lock for all of a skin's pictures: a skin loads and measures its forms off the main thread
/// and draws on a background queue, and a decode must not race the eviction it causes. Unchecked,
/// unlike the skin's other caches (each a value behind its own `OSAllocatedUnfairLock`): this lock
/// guards state spread over every `AIMPSkinPixels` of the skin (a decode evicts other pictures),
/// which no lock owning one value can hold.
final class AIMPSkinPixelBudget: @unchecked Sendable {
    let limit: Int
    /// A condition as well as the lock: a picture another thread is decoding is waited for, not decoded twice.
    private let lock = NSCondition()
    private var resident = 0
    private var clock = 0
    private var decoded: [ObjectIdentifier: Resident] = [:]
    /// The layout pass under way (`beginFrame`), 0 before the first.
    fileprivate private(set) var frame = 0
    /// Whether a frame has needed more than `limit`: nothing decodes after.
    fileprivate private(set) var starved = false

    private struct Resident {
        weak var pixels: AIMPSkinPixels?
        let count: Int
    }

    init(limit: Int = AIMPSkinPolicy.residentPixels) {
        self.limit = limit
    }

    /// The pixels decoded and not let go.
    var residentPixels: Int { lock.withLock { resident } }

    fileprivate func locked<T>(_ body: () -> T) -> T { lock.withLock(body) }

    /// A layout pass begins (`AIMPSkinLayout.tree`): what it draws is one frame's pictures.
    func beginFrame() { lock.withLock { frame += 1 } }

    /// Whether a frame has needed more pixels than the budget holds (`starved`).
    var isStarved: Bool { lock.withLock { starved } }

    /// Waits, under the lock, for a decode under way on another thread to end (`decodeEnded`).
    fileprivate func waitForDecode() { lock.wait() }
    /// A decode has ended. Under the lock.
    fileprivate func decodeEnded() { lock.broadcast() }

    /// Gives back `pixels`' charge (its decode failed). Under the lock.
    fileprivate func release(_ pixels: AIMPSkinPixels) {
        if let entry = decoded.removeValue(forKey: ObjectIdentifier(pixels)) { resident -= entry.count }
    }

    /// A tick of the clock that orders pictures by when they were last drawn. Under the lock.
    fileprivate func tick() -> Int {
        clock += 1
        return clock
    }

    /// Room for `count` pixels of `pixels`, letting the least recently drawn others go first; false,
    /// and the budget starved, when that would let go of one this frame drew. Asked before `pixels`
    /// decodes, so a decode is never past the budget; one decoding is not let go. Under the lock.
    fileprivate func admit(_ pixels: AIMPSkinPixels, count: Int) -> Bool {
        // A picture released since it was admitted gives back its charge: left in, a new picture at
        // its address would replace its entry and the charge would never be subtracted.
        for (id, entry) in decoded where entry.pixels == nil {
            resident -= entry.count
            decoded[id] = nil
        }
        while resident + count > limit {
            // Scanned in place: no filtered copy of the table per picture let go.
            guard let (id, oldest) = decoded.lazy.filter({ $0.key != ObjectIdentifier(pixels) && $0.value.pixels?.decoding != true })
                .min(by: { ($0.value.pixels?.lastUse ?? 0) < ($1.value.pixels?.lastUse ?? 0) }) else { break }
            if frame > 0, oldest.pixels?.lastFrame == frame {
                starved = true
                NSLog("AIMPSkin: one frame draws more than %d pixels of pictures; pictures no longer decode", limit)
                return false
            }
            oldest.pixels?.evict()
            resident -= oldest.count
            decoded[id] = nil
        }
        resident += count
        decoded[ObjectIdentifier(pixels)] = Resident(pixels: pixels, count: count)
        return true
    }
}

/// One picture's pixels, decoded on demand within its skin's `AIMPSkinPixelBudget` and cut into
/// frames: premultiplied BGRA, top row first, `frameCount` frames side by side or stacked.
/// Unchecked: its mutable state is under its budget's lock (`AIMPSkinPixelBudget`). The lock is
/// held only to look up, admit or let go of a decode, never while decoding: a picture decodes on
/// the thread that first draws it, and the window drawing beside it is not held up (unless it draws
/// the same picture: it waits for that decode rather than making a second).
final class AIMPSkinPixels: @unchecked Sendable {
    /// Where a picture's pixels come from: the whole strip's premultiplied BGRA, top row first,
    /// `width × height × 4` bytes or more, decoded within `budget`.
    struct Source {
        let budget: AIMPSkinPixelBudget
        let decode: () throws -> Data

        /// Rows `range` of a `width`-wide strip alone (AIMP 2's `BottomDock`: the docked one of its
        /// two stacked states).
        func rows(_ range: Range<Int>, width: Int) -> Source {
            let decode = decode
            return Source(budget: budget) { try decode().dropFirst(range.lowerBound * width * 4).prefix(range.count * width * 4) }
        }

        /// A `width`×`height` picture on a transparent `toWidth`×`toHeight` one, at its top-left
        /// (Hameleon's 46×7 `Speed_sel` under its 47×8 track).
        func padded(width: Int, height: Int, toWidth: Int, toHeight: Int) -> Source {
            let decode = decode
            return Source(budget: budget) {
                let pixels = try decode()
                var out = Data(count: toWidth * toHeight * 4)
                for row in 0..<min(height, toHeight) {
                    let from = pixels.startIndex + row * width * 4, length = min(width, toWidth) * 4
                    guard from + length <= pixels.endIndex else { break }
                    out.replaceSubrange((row * toWidth * 4)..<(row * toWidth * 4 + length), with: pixels[from..<(from + length)])
                }
                return out
            }
        }

        /// Strips of `length` bytes each, one after another (AIMP 2's slider track over its lit
        /// twin, `VolumeBar` and `VolumeBar_sel`).
        static func stacking(_ parts: [Source], length: Int) -> Source? {
            guard let first = parts.first else { return nil }
            return Source(budget: first.budget) {
                try parts.reduce(into: Data(capacity: length * parts.count)) { $0 += try $1.decode().prefix(length) }
            }
        }
    }

    let width: Int
    let height: Int
    let frameCount: Int
    let stacked: Bool
    let source: Source
    private var budget: AIMPSkinPixelBudget { source.budget }

    // Under the budget's lock.
    fileprivate var lastUse = 0
    /// The budget's frame it was last drawn in.
    fileprivate var lastFrame = 0
    private var strip: Strip?
    /// A thread is decoding it, its pixels admitted to the budget already.
    fileprivate var decoding = false
    private var failed = false
    private var measured: Flags?

    /// What `flags` reads from the frames.
    struct Flags {
        /// Nothing drawn in the first of several frames.
        let firstFrameBlank: Bool
        /// Nothing drawn in the first frame, of however many: a single-frame picture too.
        let firstFrameDrawsNothing: Bool
        let lastFrameFlat: Bool
        let lastFrameBlank: Bool
        let lastFrameGrey: Bool
        /// Nothing drawn in the third frame, a key's pressed one.
        let pressedFrameBlank: Bool
    }

    init(width: Int, height: Int, frameCount: Int, stacked: Bool, source: Source) {
        self.width = width
        self.height = height
        self.frameCount = frameCount
        self.stacked = stacked
        self.source = source
    }

    /// One frame, decoding the picture if it is not resident; nil when it does not decode.
    func frame(_ index: Int) -> CGImage? { residentStrip()?.frame(index) }

    /// Whether the first of several frames draws nothing, and whether the last is one flat colour
    /// or draws nothing, read from the decoded frames the first time it is asked and kept after (the decode itself
    /// can be let go of); nil when the picture does not decode. Asked as the picture is first laid
    /// out, not as the skin loads: a deck's hundreds of megabytes of pictures do not all decode
    /// before its first frame.
    func flags() -> Flags? {
        if let known = budget.locked({ measured }) { return known }
        guard let strip = residentStrip() else { return nil }
        let firstBlank = strip.blank(0)
        let found = Flags(firstFrameBlank: strip.count > 1 && firstBlank, firstFrameDrawsNothing: firstBlank,
                          lastFrameFlat: strip.lastFrameFlat, lastFrameBlank: strip.count > 1 && strip.blank(strip.count - 1),
                          lastFrameGrey: strip.lastFrameGrey, pressedFrameBlank: strip.count > 2 && strip.blank(2))
        budget.locked { measured = found }
        return found
    }

    /// Let go of the decoded pixels. Under the budget's lock.
    fileprivate func evict() { strip = nil }

    /// The decoded strip: resident, or admitted to the budget (room made first) and then decoded
    /// outside the lock. A second thread that wants it while it decodes waits for that decode.
    private func residentStrip() -> Strip? {
        let admitted = budget.locked { () -> Bool in
            lastUse = budget.tick()
            lastFrame = budget.frame
            while decoding { budget.waitForDecode() }
            guard strip == nil, !failed, !budget.starved, budget.admit(self, count: width * height) else { return false }
            decoding = true
            return true
        }
        guard admitted else { return budget.locked { strip } }
        let made = (try? source.decode()).flatMap { pixels in
            pixels.count >= width * height * 4 ? Strip(pixels, width: width, height: height, frames: frameCount, stacked: stacked) : nil
        }
        return budget.locked {
            decoding = false
            budget.decodeEnded()
            if let made { strip = made } else {
                failed = true
                budget.release(self)
            }
            return made
        }
    }

    /// The decoded strip, each frame handed out as a picture of its own over its bytes in place (a
    /// side-by-side frame's rows a strip's row apart): never a second copy of the strip. A frame
    /// cropped from the strip (`CGImage.cropping`) made Core Graphics copy it out of the whole strip
    /// again at every draw, 30 times a second for each reel, meter and lamp: the most of a playing
    /// deck's drawing time (GX-77 Grey). A view over the bytes draws as fast as a packed frame.
    private final class Strip: @unchecked Sendable {
        let bytes: CFData
        let frameWidth: Int
        let frameHeight: Int
        let count: Int
        /// Bytes from one row of a frame to the next, and from one frame's first byte to the next's.
        let rowBytes: Int
        let frameStep: Int
        /// Frames as pictures over their bytes, each made when first drawn: a header may claim
        /// millions of 1×1 frames, and a picture made for each up front ran out of memory. At most
        /// `viewLimit` are kept; past that the cache starts again.
        private let views = OSAllocatedUnfairLock<[Int: CGImage]>(uncheckedState: [:])
        private static let viewLimit = 1_024

        init(_ pixels: Data, width: Int, height: Int, frames: Int, stacked: Bool) {
            let frameWidth = stacked ? width : width / frames, frameHeight = stacked ? height / frames : height
            count = frames
            self.frameWidth = frameWidth
            self.frameHeight = frameHeight
            rowBytes = width * 4
            frameStep = stacked ? frameHeight * width * 4 : frameWidth * 4
            bytes = (pixels.count == width * height * 4 ? pixels : pixels.prefix(width * height * 4)) as CFData
        }

        /// The bytes from frame `i`'s first pixel to its last.
        private var frameSpan: Int { (frameHeight - 1) * rowBytes + frameWidth * 4 }

        /// Frame `index`, clamped to the last; nil when the frames have no size (a header claiming
        /// more frames than the strip has pixels across).
        func frame(_ index: Int) -> CGImage? {
            guard frameWidth > 0, frameHeight > 0, count > 0 else { return nil }
            let index = min(max(index, 0), count - 1)
            if let made = views.withLockUnchecked({ $0[index] }) { return made }
            guard let made = view(index) else { return nil }
            views.withLockUnchecked { views in
                if views.count >= Self.viewLimit { views.removeAll(keepingCapacity: true) }
                views[index] = made
            }
            return made
        }

        private func view(_ i: Int) -> CGImage? {
            guard frameWidth > 0, frameHeight > 0 else { return nil }
            guard let base = CFDataGetBytePtr(bytes) else { return nil }
            let owner = Unmanaged.passRetained(bytes).toOpaque()
            guard let provider = CGDataProvider(dataInfo: owner, data: base + i * frameStep, size: frameSpan,
                                                releaseData: { owner, _, _ in Unmanaged<CFData>.fromOpaque(owner!).release() })
            else {
                Unmanaged<CFData>.fromOpaque(owner).release()
                return nil
            }
            // BGRA in memory is ARGB read little-endian.
            let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            return CGImage(width: frameWidth, height: frameHeight, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: rowBytes, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info,
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }

        /// Nothing drawn in frame `index`: every alpha byte 0. Callers say whether a single frame counts.
        func blank(_ index: Int) -> Bool {
            withFrame(index) { bytes in
                !stride(from: 3, to: bytes.count, by: 4).contains { bytes[$0] != 0 }
            }
        }

        /// The last of several frames one colour (within 8 a channel) wherever it is opaque, over
        /// more than 16 pixels.
        var lastFrameFlat: Bool {
            guard count > 1 else { return false }
            return withFrame(count - 1) { bytes in
                var colour: (Int, Int, Int)?
                var drawn = 0
                for at in stride(from: 0, to: bytes.count, by: 4) where bytes[at + 3] == 255 {
                    let here = (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
                    if let colour, abs(colour.0 - here.0) > 8 || abs(colour.1 - here.1) > 8 || abs(colour.2 - here.2) > 8 {
                        return false
                    }
                    colour = colour ?? here
                    drawn += 1
                }
                return drawn > 16
            }
        }

        /// The last of several frames grey wherever it is opaque (each channel within 12 of the
        /// others): a mask, grey by angle, rather than one more picture of the control.
        var lastFrameGrey: Bool {
            guard count > 1 else { return false }
            return withFrame(count - 1) { bytes in
                for at in stride(from: 0, to: bytes.count, by: 4) where bytes[at + 3] > 0 {
                    let (a, b, c) = (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
                    if abs(a - b) > 12 || abs(b - c) > 12 || abs(a - c) > 12 { return false }
                }
                return true
            }
        }

        /// Frame `index`'s bytes, its rows one after another: in place when they are (a stacked
        /// strip's), else gathered (read once per picture, by `flags`).
        private func withFrame(_ index: Int, _ body: (UnsafeBufferPointer<UInt8>) -> Bool) -> Bool {
            let row = frameWidth * 4
            guard row > 0, frameHeight > 0, let base = CFDataGetBytePtr(bytes) else { return false }
            let first = base + index * frameStep
            if row == rowBytes { return body(UnsafeBufferPointer(start: first, count: row * frameHeight)) }
            var rows = [UInt8](); rows.reserveCapacity(row * frameHeight)
            for y in 0..<frameHeight { rows.append(contentsOf: UnsafeBufferPointer(start: first + y * rowBytes, count: row)) }
            return rows.withUnsafeBufferPointer(body)
        }
    }
}
