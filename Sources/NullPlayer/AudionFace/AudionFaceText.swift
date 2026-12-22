/*
Copyright 2020-2021 Panic Inc.

This file is part of Audion.

Audion is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

Audion is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Audion.  If not, see <https://www.gnu.org/licenses/>.
*/
// NullPlayer: adapted from FaceKit `FaceKit/AudionFaceView.swift` `draw(text:…)` at 5b7c847
// (https://gitlab.com/panicinc/facekit).

import AppKit

enum AudionFaceText {
    /// FaceKit `draw(text:…)`: the line rasterized at `scale`, in an image as wide as the whole
    /// string. Under Reduce Motion, a string wider than its box is cut from the middle with an
    /// ellipsis. Nil for a string with no width.
    ///
    /// The same arguments give back the same image instance: a scene rebuilt every tick for the
    /// marquee rasterizes nothing, and `AudionFaceCanvas` sees by identity that the label is unchanged.
    static func image(_ text: String, line: AudionFace.TextLine, scale: Int, reduceMotion: Bool) -> CGImage? {
        let key = Key(text: text, line: line, scale: scale, reduceMotion: reduceMotion)
        lock.lock()
        defer { lock.unlock() }
        if let image = cache[key] { return image }
        // ponytail: dropped whole when full; the window shows two lines, so 16 never thrashes.
        if cache.count >= 16 { cache.removeAll() }
        var image = rasterize(text, line: line, scale: scale, reduceMotion: reduceMotion)
        if line.inverse { image = image.flatMap { inverted($0, color: line.color) } }
        cache[key] = image
        return image
    }

    private struct Key: Hashable {
        let text: String
        let line: AudionFace.TextLine
        let scale: Int
        let reduceMotion: Bool
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [Key: CGImage?] = [:]

    private static func rasterize(_ text: String, line: AudionFace.TextLine, scale: Int, reduceMotion: Bool) -> CGImage? {
        if let image = line.bitmap?.image(text, color: line.color, style: line.style, boxWidth: line.rect.width,
                                          truncate: reduceMotion, scale: scale) {
            return image
        }
        var font = line.font
        if scale > 1 {
            font = CTFontCreateCopyWithAttributes(font, CTFontGetSize(font) * CGFloat(scale), nil, nil)
        }
        func substitute(_ trait: CTFontSymbolicTraits, mask: CTFontSymbolicTraits) {
            if let substituted = CTFontCreateCopyWithSymbolicTraits(font, CTFontGetSize(font), nil, trait, mask) {
                font = substituted
            }
        }
        let style = line.style
        if style.contains(.bold) { substitute(.traitBold, mask: .traitBold) }
        if style.contains(.italic) { substitute(.traitItalic, mask: .traitItalic) }
        if style.contains(.condense) { substitute(.traitCondensed, mask: .traitCondensed) }
        // FaceKit's mask, kept: expanded is requested under the condensed bit.
        if style.contains(.extend) { substitute(.traitExpanded, mask: .traitCondensed) }

        let color = NSColor(cgColor: line.color) ?? .black
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if style.contains(.underline) {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.underlineColor] = color
        }
        if style.contains(.shadow) {
            let shadow = NSShadow()
            shadow.shadowColor = color
            shadow.shadowOffset = CGSize(width: 4, height: 4)
            attributes[.shadow] = shadow
        }
        if style.contains(.outline) {
            attributes[.foregroundColor] = NSColor.clear
            attributes[.strokeColor] = color
        }

        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        guard let context = CGContext.audionFaceBitmap(width: Int(size.width), height: Int(size.height)) else {
            return nil
        }
        let placement = baseline(for: line, font: font, height: size.height)
        context.setShouldAntialias(placement.antialias)
        context.textMatrix = CGAffineTransform(translationX: 0, y: placement.y)

        let boxWidth = CGFloat(line.rect.width * scale)
        guard reduceMotion, size.width > boxWidth else {
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
            return context.makeImage()
        }
        // FaceKit draws only on a strict fit: a cut exactly as wide as the box draws nothing.
        if let cut = middleTruncated(text, toFit: boxWidth, width: {
            NSAttributedString(string: $0, attributes: attributes).size().width
        }), cut.width < boxWidth {
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: cut.text, attributes: attributes)), context)
        }
        return context.makeImage()
    }

    /// Baseline and smoothing for a line in an image `height` pixels tall (`rendering.md` § *Text*, #1155).
    /// `line.font` is the face's unscaled point size, so the 12 pt limit holds at every scale.
    private static func baseline(for line: AudionFace.TextLine, font: CTFont, height: CGFloat)
        -> (y: CGFloat, antialias: Bool) {
        switch line.fontSource {
        case .shipped:
            let unsmoothedMaxPointSize: CGFloat = 12
            let pointSize = CTFontGetSize(line.font)
            return (height.rounded(.down) - CTFontGetAscent(font).rounded(), pointSize > unsmoothedMaxPointSize)
        case .other:
            return ((CTFontGetAscent(font) - CTFontGetDescent(font)) / 2, true)
        }
    }

    /// QuickDraw `notSrcCopy` text: the glyphs in the port's background colour, white, on a box of
    /// the text colour as wide as the image and as tall as the line, as aPop's screenshots show.
    private static func inverted(_ image: CGImage, color: CGColor) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let glyphs = CGContext.audionFaceBitmap(width: image.width, height: image.height),
              let box = CGContext.audionFaceBitmap(width: image.width, height: image.height) else { return nil }
        glyphs.draw(image, in: bounds)
        glyphs.setBlendMode(.sourceIn)
        glyphs.setFillColor(.white)
        glyphs.fill(bounds)
        box.setFillColor(color)
        box.fill(bounds)
        glyphs.makeImage().map { box.draw($0, in: bounds) }
        return box.makeImage()
    }

    /// FaceKit trims one character from each side of the middle until the line is no wider than
    /// the box; this is that cut, with its width. Nil when nothing is left to trim, which is
    /// NullPlayer's: FaceKit would loop forever on a font whose ellipsis alone is wider than the box.
    static func middleTruncated(_ text: String, toFit boxWidth: CGFloat,
                                width: (String) -> CGFloat) -> (text: String, width: CGFloat)? {
        var head = Substring(text.prefix(text.count / 2)), tail = Substring(text.dropFirst(text.count / 2))
        while !head.isEmpty || !tail.isEmpty {
            head = head.dropLast()
            tail = tail.dropFirst()
            let shortened = String(head + "…" + tail)
            let measured = width(shortened)
            if measured <= boxWidth { return (shortened, measured) }
        }
        return nil
    }
}
