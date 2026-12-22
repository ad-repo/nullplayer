import CoreGraphics

/// xBR 2x pixel-art magnification (Hyllian's xBR, level 2 — the variant FFmpeg's `xbr=2` filter
/// implements), applied in passes: 2 passes give 4x, 3 give 8x.
///
/// Used by the classic skin renderer's "Smooth Pixel Art" option: each sprite is magnified once,
/// cached, and drawn with smooth interpolation, so a skin keeps clean diagonal edges at any UI Size
/// instead of showing uneven nearest-neighbour pixels at fractional scales.
enum PixelArtUpscaler {

    /// `image` magnified by 2^passes, or nil when it cannot be read.
    static func upscale(_ image: CGImage, passes: Int) -> CGImage? {
        var width = image.width
        var height = image.height
        guard width > 0, height > 0, var pixels = readRGBA(image) else { return nil }
        for _ in 0..<max(1, passes) {
            pixels = xbr2x(pixels, width: width, height: height)
            width *= 2
            height *= 2
        }
        return makeImage(pixels, width: width, height: height)
    }

    // MARK: - Pixel buffers (premultiplied RGBA8, one UInt32 per pixel: R | G<<8 | B<<16 | A<<24)

    private static let colorSpace = CGColorSpaceCreateDeviceRGB()
    /// Bytes R, G, B, A in memory, which a (little-endian) `UInt32` reads as the layout above.
    /// `byteOrder32Little` would put R in the top byte, where `yuv` reads alpha.
    private static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        | CGBitmapInfo.byteOrder32Big.rawValue

    private static func readRGBA(_ image: CGImage) -> [UInt32]? {
        let width = image.width, height = image.height
        var pixels = [UInt32](repeating: 0, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: colorSpace, bitmapInfo: bitmapInfo) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    private static func makeImage(_ pixels: [UInt32], width: Int, height: Int) -> CGImage? {
        var pixels = pixels
        return pixels.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: width, height: height,
                      bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: colorSpace, bitmapInfo: bitmapInfo)?.makeImage()
        }
    }

    // MARK: - xBR

    /// Packed YUV, as FFmpeg's xbr filter computes it: y<<16 | u<<8 | v.
    private static func yuv(_ c: UInt32) -> (Int, Int, Int) {
        let r = Double(c & 0xFF), g = Double((c >> 8) & 0xFF), b = Double((c >> 16) & 0xFF)
        let y = Int(0.299 * r + 0.587 * g + 0.114 * b)
        let u = Int(-0.169 * r - 0.331 * g + 0.5 * b) + 128
        let v = Int(0.5 * r - 0.419 * g - 0.081 * b) + 128
        return (y, u, v)
    }

    /// Blend `a` toward `b` by m / 2^s, per channel.
    @inline(__always)
    private static func blend(_ a: UInt32, _ b: UInt32, _ m: Int, _ s: Int) -> UInt32 {
        var out: UInt32 = 0
        for shift in stride(from: 0, to: 32, by: 8) {
            let ca = Int((a >> UInt32(shift)) & 0xFF), cb = Int((b >> UInt32(shift)) & 0xFF)
            let c = ca + (((cb - ca) * m) >> s)
            out |= UInt32(clamping: max(0, min(255, c))) << UInt32(shift)
        }
        return out
    }

    private static func xbr2x(_ src: [UInt32], width: Int, height: Int) -> [UInt32] {
        let outWidth = width * 2
        var out = [UInt32](repeating: 0, count: outWidth * height * 2)

        // Per-pixel YUV once, for the colour distance.
        var ys = [Int](repeating: 0, count: src.count)
        var us = ys, vs = ys
        for i in 0..<src.count {
            (ys[i], us[i], vs[i]) = yuv(src[i])
        }

        // Rotations of the bottom-right frame (right R, down D), in FFmpeg's order:
        // bottom-right, top-right, top-left, bottom-left.
        let frames: [((Int, Int), (Int, Int))] = [
            ((1, 0), (0, 1)), ((0, -1), (1, 0)), ((-1, 0), (0, -1)), ((0, 1), (-1, 0)),
        ]

        for y in 0..<height {
            for x in 0..<width {
                @inline(__always) func index(_ dx: Int, _ dy: Int) -> Int {
                    let sx = min(max(x + dx, 0), width - 1)
                    let sy = min(max(y + dy, 0), height - 1)
                    return sy * width + sx
                }
                let pe = src[y * width + x]
                // Top-left, top-right, bottom-left, bottom-right: a SIMD value, not an array, so no
                // pixel allocates.
                var block = SIMD4<UInt32>(repeating: pe)

                for ((rx, ry), (dx, dy)) in frames {
                    // Neighbour at r·R + d·D in this frame.
                    @inline(__always) func at(_ r: Int, _ d: Int) -> Int {
                        index(r * rx + d * dx, r * ry + d * dy)
                    }
                    @inline(__always) func df(_ a: Int, _ b: Int) -> Int {
                        abs(ys[a] - ys[b]) + abs(us[a] - us[b]) + abs(vs[a] - vs[b])
                    }
                    @inline(__always) func eq(_ a: Int, _ b: Int) -> Bool { df(a, b) < 155 }
                    @inline(__always) func cell(_ cx: Int, _ cy: Int) -> Int {
                        (cy > 0 ? 2 : 0) + (cx > 0 ? 1 : 0)
                    }

                    let E = at(0, 0), F = at(1, 0), H = at(0, 1), I = at(1, 1)
                    let B = at(0, -1), D = at(-1, 0), C = at(1, -1), G = at(-1, 1)
                    let F4 = at(2, 0), I4 = at(2, 1), H5 = at(0, 2), I5 = at(1, 2)

                    guard src[E] != src[H], src[E] != src[F] else { continue }
                    let e = df(E, C) + df(E, G) + df(I, H5) + df(I, F4) + (df(H, F) << 2)
                    let i = df(H, D) + df(H, I5) + df(F, I4) + df(F, B) + (df(E, I) << 2)
                    guard e <= i else { continue }

                    let px = df(E, F) <= df(E, H) ? src[F] : src[H]
                    let n3 = cell(rx + dx, ry + dy)  // the corner
                    let n1 = cell(rx - dx, ry - dy)  // beside it, toward R
                    let n2 = cell(dx - rx, dy - ry)  // beside it, toward D

                    let sharp = (!eq(F, B) && !eq(H, D))
                        || (eq(E, I) && (!eq(F, I4) && !eq(H, I5)))
                        || eq(E, G) || eq(E, C)
                    if e < i && sharp {
                        let ke = df(F, G), ki = df(H, C)
                        let left = (ke << 1) <= ki && src[E] != src[G] && src[D] != src[G]
                        let up = ke >= (ki << 1) && src[E] != src[C] && src[B] != src[C]
                        if left && up {
                            block[n3] = blend(block[n3], px, 7, 3)
                            block[n2] = blend(block[n2], px, 1, 2)
                            block[n1] = block[n2]
                        } else if left {
                            block[n3] = blend(block[n3], px, 3, 2)
                            block[n2] = blend(block[n2], px, 1, 2)
                        } else if up {
                            block[n3] = blend(block[n3], px, 3, 2)
                            block[n1] = blend(block[n1], px, 1, 2)
                        } else {
                            block[n3] = blend(block[n3], px, 1, 1)
                        }
                    } else {
                        block[n3] = blend(block[n3], px, 1, 1)
                    }
                }

                let o = (y * 2) * outWidth + x * 2
                out[o] = block[0]
                out[o + 1] = block[1]
                out[o + outWidth] = block[2]
                out[o + outWidth + 1] = block[3]
            }
        }
        return out
    }
}
