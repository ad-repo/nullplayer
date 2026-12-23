import AppKit

/// The colours NullPlayer's own windows wear beside a face, taken from what the face authored:
///
/// - **ground**: the dominant colour of the drawn face under the text display (the album line's box,
///   else the artist line's) — the surface the face itself puts lettering on;
/// - **text / current text**: the face's album and artist colours;
/// - **selection**: the dominant colour of the whole drawn face, its body.
///
/// "Drawn" is the stopped face through `AudionFaceRenderer`, so the mask has cut it to its window;
/// a face that cannot be drawn gets `neutral` whole.
///
/// A role the face cannot answer falls back to `neutral`, which is app-authored, never another
/// family's chrome. `SkinnedSurfaceStyle` runs every foreground through `legible`.
enum AudionFacePalette {
    static let neutral = SkinnedSurfaceStyle(roles: neutralRoles)

    static func surfaceStyle(for face: AudionFace) -> SkinnedSurfaceStyle {
        SkinnedSurfaceStyle(roles: roles(for: face, drawn: drawn(face)))
    }

    /// The style NullPlayer's windows wear: the face's colours, on its metal where the stopped face is metal.
    static func windowStyle(for face: AudionFace) -> SkinnedSurfaceStyle {
        let image = drawn(face)
        return SkinnedSurfaceStyle(roles: roles(for: face, drawn: image)).wearing(face: image)
    }

    /// The face as it stands stopped, mask applied: a pixel the mask cuts away is not the face.
    static func drawn(_ face: AudionFace) -> CGImage? {
        AudionFaceRenderer.render(AudionFaceScene(face: face, host: AudionFaceHostState()))
    }

    /// What the face authored, before `SkinnedSurfaceStyle` runs its foregrounds through `legible`.
    /// `drawn` is `drawn(face)`, passed in so a caller that has drawn it does not draw it again.
    static func roles(for face: AudionFace, drawn: CGImage?) -> SkinnedSurfaceRoles {
        guard let drawn else { return neutralRoles }
        let display = displayed(face.album) ?? displayed(face.artist)
        let body = SkinnedSurfaceStyle.dominantColor(of: drawn)
        let ground = display.flatMap { SkinnedSurfaceStyle.dominantColor(of: drawn, in: $0.rect.cgRect) } ?? body
            ?? neutralRoles.background
        let text = display.flatMap { NSColor(cgColor: $0.color) } ?? neutralRoles.text
        let current = (displayed(face.artist) ?? display).flatMap { NSColor(cgColor: $0.color) }
            ?? neutralRoles.currentText
        // A face whose body and display are one colour would give selection no contrast with rows;
        // blend toward a text colour that can be read there (the style's own `currentText`), since
        // the authored one may be the ground.
        let readable = SkinnedSurfaceStyle.legible(preferring: [current, text], on: ground)
        let selection = SkinnedSurfaceStyle.legible(
            preferring: [body ?? neutralRoles.selectionBackground,
                         SkinnedSurfaceStyle.blend(ground, toward: readable, by: 0.35)],
            on: ground, threshold: 1.3)
        return roles(background: ground, text: text, currentText: current, selection: selection)
    }

    /// A line that can show text. 85 faces author a 1×1 box at 0,0 as a placeholder for "no display";
    /// its colour is a default and the pixel under it is a corner, so neither is the face's.
    static func displayed(_ line: AudionFace.TextLine?) -> AudionFace.TextLine? {
        line.flatMap { $0.rect.width > 1 && $0.rect.height > 1 ? $0 : nil }
    }

    private static let neutralRoles = roles(
        background: NSColor(calibratedWhite: 0.12, alpha: 1), text: NSColor(calibratedWhite: 0.78, alpha: 1),
        currentText: .white, selection: NSColor(calibratedRed: 0.22, green: 0.36, blue: 0.62, alpha: 1))

    private static func roles(background: NSColor, text: NSColor, currentText: NSColor,
                              selection: NSColor) -> SkinnedSurfaceRoles {
        SkinnedSurfaceRoles(background: background, text: text, currentText: currentText,
                            selectionBackground: selection, selectionText: currentText,
                            treeText: text, treeSelection: selection)
    }
}
