import CoreGraphics
import Vision

/// `focus: face` (skins.md § `art`): the part of a picture shown, from the picture cropped to fill to right round its biggest face.
enum PlexampFace {
    /// The biggest face in a picture, in its pixels from its top left; nil without one.
    // ponytail: run on the frame thread, once a picture, so a new cover costs one late frame; a queue of its own if that shows.
    static func biggest(in image: CGImage) -> CGRect? {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return request.results?.map(\.boundingBox).max { $0.width * $0.height < $1.width * $1.height }
            .map { CGRect(x: $0.minX * w, y: (1 - $0.maxY) * h, width: $0.width * w, height: $0.height * h) }
    }

    /// The part of a picture `size` large that fills a node of `aspect` (width over height): at `zoom` 0 as large as fits, at 1
    /// `margin` times the face, in between by a steady zoom, each step the same share closer.
    static func crop(_ size: CGSize, aspect: CGFloat, face: CGRect, zoom: Double, margin: Double) -> CGRect {
        let full = size.width / size.height > aspect ? CGSize(width: size.height * aspect, height: size.height)
                                                     : CGSize(width: size.width, height: size.width / aspect)
        let side = max(face.width, face.height) * max(1, margin)
        // The share of the widest crop the closest one is: its short side takes the face in.
        let closest = min(1, side / min(full.width, full.height)), t = min(1, max(0, zoom)), share = pow(closest, t)
        // The middle moves as the crop's edges do, so the face keeps still in the picture as it grows.
        // At `closest` 1 the crop can't grow closer, but its limit there is `t`: the face still pulls it across.
        let way = closest < 1 ? (1 - share) / (1 - closest) : t
        let crop = CGSize(width: full.width * share, height: full.height * share)
        func middle(_ whole: CGFloat, _ face: CGFloat, _ crop: CGFloat) -> CGFloat {
            min(whole - crop / 2, max(crop / 2, whole / 2 + (face - whole / 2) * way))
        }
        let x = middle(size.width, face.midX, crop.width), y = middle(size.height, face.midY, crop.height)
        return CGRect(x: x - crop.width / 2, y: y - crop.height / 2, width: crop.width, height: crop.height)
    }
}
