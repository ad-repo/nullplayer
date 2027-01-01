import CoreGraphics
import Foundation

/// The navigator's display: the menu, visual mode and audio enhancement screens and the status line under them.
extension SoniqueSkinPainter {
    /// The visual mode screen (`SoniqueSkinScene.VisualScreen`); the window lays the effects surface
    /// over the vis panel's well.
    func visualModePanel() {
        typealias Screen = SoniqueSkinScene.VisualScreen
        guard let display = scene.visualScreenDisplay else { return }
        let x = display.bounds.left, top = display.bounds.top, bottom = display.bounds.bottom
        context.saveGState()
        clip(to: display.rects)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(Screen.visBlack.offset(x, top).cgRect)
        if skin.settings.colour(.systemBkColor2) != 0 {
            context.setFillColor(colour(.systemBkColor2))
            for frame in [Screen.visFrame.offset(x, top), Screen.fileFrame.offset(x, top), Screen.songFrame.offset(x, bottom)] {
                context.addPath(CGPath(roundedRect: frame.cgRect, cornerWidth: Screen.panelRadius, cornerHeight: Screen.panelRadius,
                                       transform: nil))
            }
            context.fillPath()
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(Screen.well.offset(x, top).cgRect)
        }
        text(SoniqueSkinText(string: scene.state.visualModeTitle, x: x + Screen.well.left, baseline: top + Screen.titleBaseline,
                             size: 8, colour: .systemColor1).centred(on: x + Screen.titleCentre))

        let s = host.elapsedSeconds
        let digits = { (string: String, left: Int) in
            SoniqueSkinText(string: string, x: x + left, baseline: bottom + Screen.digitsBaseline, size: Screen.digitSize,
                            colour: .systemColor1, font: Screen.digitFont)
        }
        text(digits(String(format: "%03d", host.trackNumber), Screen.trackX))
        text(digits(String(format: "%02d:%02d:%02d.%02d", s / 3600, s / 60 % 60, s % 60, host.elapsedHundredths), Screen.timeX))
        let label = { (string: String, left: Int, baseline: Int) in
            SoniqueSkinText(string: string, x: left, baseline: baseline, size: 9, colour: .systemColor2, spacing: Screen.labelSpacing)
        }
        for (string, centre) in Screen.labels {
            text(label(string, x, bottom + Screen.labelBaseline).centred(on: x + centre))
        }
        // The dots fill with progress as the mid rings do, each lit dot its place's colour along the
        // row's gradient, over `ProgressBkColor`.
        for (row, (progress, fill)) in zip(Screen.progressRows, [(host.listProgress, SoniqueProgressGradient.playList), (host.songProgress, .track)]) {
            let lit = Int((progress * Double(Screen.dots)).rounded(.down))
            for dot in 0..<Screen.dots {
                context.setFillColor(dot < lit ? colour(along: fill, at: Double(dot) / Double(Screen.dots - 1))
                                               : colour(.progressBkColor))
                context.fillEllipse(in: CGRect(x: x + Screen.dotLeft + dot * Screen.dotSize, y: bottom + row.top,
                                               width: Screen.dotSize, height: Screen.dotSize))
            }
            text(label(row.label, x + Screen.dotLeft + 2, bottom + row.baseline))
        }

        text(label("file:", x + Screen.fileLeft, top + Screen.fileBaseline))
        var file = SoniqueSkinText(string: host.fileName, x: x + Screen.fileLeft, baseline: 0, size: 8, colour: .systemColor1)
        for (i, line) in wrapped(file, width: { _ in CGFloat(Screen.fileFrame.right - Screen.fileLeft - 3) }).enumerated() {
            let baseline = Screen.fileBaseline + (i + 1) * Screen.fileLineHeight
            guard baseline <= Screen.fileFrame.bottom - 3 else { break }
            file.string = line
            file.baseline = top + baseline
            text(file)
        }
        context.restoreGState()
    }

    /// The audio enhancement screen (`SoniqueSkinScene.AudioScreen`). Each colour's part is read off
    /// Trigun and metrobin, whose system colours all differ.
    func audioScreen() {
        typealias Screen = SoniqueSkinScene.AudioScreen
        guard let display = scene.audioScreenDisplay, let graph = scene.equalizerGraph else { return }
        let x = display.bounds.left, top = display.bounds.top, bottom = display.bounds.bottom
        context.saveGState()
        clip(to: display.rects)
        bracket(x, top, bottom)
        Screen.title.forEach { text($0.offset(x, top)) }

        context.setFillColor(colour(.systemColor3))
        context.fill((0..<SoniqueSkinScene.eqSliders).map { index in
            CGRect(x: graph.left + index * Screen.pitch, y: graph.top, width: 1, height: graph.bottom - graph.top)
        } + [CGRect(x: graph.left, y: (graph.top + graph.bottom) / 2, width: graph.right - graph.left + 1, height: 1)])
        context.setStrokeColor(colour(.systemColor1))
        context.setLineWidth(1.5)
        context.addPath(scene.equalizerCurve(in: graph))
        context.strokePath()
        context.setLineWidth(1)

        for (row, on) in [host.eqEnabled, scene.state.splineTension].enumerated() {
            let box = Screen.box.offset(x, bottom + row * Screen.boxPitch).cgRect.insetBy(dx: 0.5, dy: 0.5)
            context.stroke(box)
            guard on else { continue }
            // The cross reaches a pixel past the box.
            let cross = box.insetBy(dx: -1, dy: -1)
            context.strokeLineSegments(between: [CGPoint(x: cross.minX, y: cross.minY), CGPoint(x: cross.maxX, y: cross.maxY),
                                                 CGPoint(x: cross.minX, y: cross.maxY), CGPoint(x: cross.maxX, y: cross.minY)])
        }
        text(Screen.enabledLabel.offset(x, bottom))
        text(Screen.tensionLabel.offset(x, bottom))

        presetTab(x, bottom)
        // An item of the row lights in the curve's colour while it is pressed.
        func lit(_ item: Screen.Item) -> SoniqueColour { scene.state.pressed == .audio(item) ? .systemColor1 : .systemColor3 }
        for (label, item) in zip(Screen.rowLabels, [Screen.Item.presets, .reset]) {
            var label = label.offset(x, bottom)
            label.colour = lit(item)
            text(label)
        }
        let slot = Screen.nameSlot.offset(x, bottom)
        for (arrow, item) in zip(Screen.arrows, [Screen.Item.previousPreset, .nextPreset]) {
            context.setFillColor(colour(lit(item)))
            context.move(to: CGPoint(x: x + arrow.point, y: bottom + (Screen.arrowTop + Screen.arrowBottom) / 2))
            context.addLine(to: CGPoint(x: x + arrow.back, y: bottom + Screen.arrowTop))
            context.addLine(to: CGPoint(x: x + arrow.back, y: bottom + Screen.arrowBottom))
            context.fillPath()
        }
        var name = Screen.presetName.offset(x, bottom)
        name.string = host.eqPreset
        context.clip(to: slot.cgRect)
        text(name)
        context.restoreGState()
    }

    /// The double line round the title's start and down the left, in `SystemColor_2`.
    private func bracket(_ x: Int, _ top: Int, _ bottom: Int) {
        let p = { (dx: CGFloat, y: CGFloat) in CGPoint(x: CGFloat(x) + dx + 0.5, y: y + 0.5) }
        let upper = CGFloat(top), lower = CGFloat(bottom)
        let path = CGMutablePath()
        path.move(to: p(40, upper + 5))
        path.addArc(tangent1End: p(5, upper + 5), tangent2End: p(5, lower - 28), radius: 5)
        path.addArc(tangent1End: p(5, lower - 28), tangent2End: p(22, lower - 28), radius: 5)
        path.addLine(to: p(22, lower - 28))
        path.addLine(to: p(22, lower - 31))
        path.addArc(tangent1End: p(8, lower - 31), tangent2End: p(8, upper + 8), radius: 3)
        path.addArc(tangent1End: p(8, upper + 8), tangent2End: p(40, upper + 8), radius: 3)
        path.addLine(to: p(40, upper + 8))
        path.closeSubpath()
        context.addPath(path)
        context.setStrokeColor(colour(.systemColor2))
        context.setLineWidth(1)
        context.strokePath()
    }

    /// The presets' tab: an outline in `BorderColor`, whose line runs on across the display, round
    /// `SystemBkColor_1` behind the labels and the arrows, and the name's slot in `SystemBkColor_2`. Pure
    /// black is not drawn for the first two: the display shows through (wireframe's outline with nothing in
    /// it). The slot is black whatever the skin (BlueEyes).
    private func presetTab(_ x: Int, _ bottom: Int) {
        typealias Screen = SoniqueSkinScene.AudioScreen
        let tab = Screen.tab.offset(x, bottom).cgRect, slot = Screen.nameSlot.offset(x, bottom).cgRect
        let edge = CGFloat(Screen.tabEdge), line = CGFloat(Screen.tabLine), edged = skin.settings.colour(.borderColor) != 0
        // Round at the top only: each shape runs on below the row and is cut at its foot.
        func shape(_ rect: CGRect, radius: CGFloat) -> CGPath {
            CGPath(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + 2 * radius),
                   cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        let row = CGRect(x: tab.minX, y: tab.minY, width: tab.width, height: tab.height - line)
        let inner = tab.insetBy(dx: edge, dy: edge)
        // The edge shows between the row's three parts; with none, the fill is whole.
        let parts = edged
            ? [CGRect(x: inner.minX, y: inner.minY, width: slot.minX - edge - inner.minX - 1, height: tab.height),
               CGRect(x: slot.maxX + edge, y: inner.minY, width: inner.maxX - slot.maxX - edge, height: tab.height)]
            : [CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: tab.height)]
        context.saveGState()
        context.clip(to: row)
        let insides = CGMutablePath()
        for part in parts { insides.addPath(shape(inner, radius: Screen.tabRadius - edge).intersection(CGPath(rect: part, transform: nil))) }
        if edged {
            context.addPath(shape(tab, radius: Screen.tabRadius).subtracting(insides))
            context.setFillColor(colour(.borderColor))
            context.fillPath()
        }
        if skin.settings.colour(.systemBkColor1) != 0 {
            context.addPath(insides)
            context.setFillColor(colour(.systemBkColor1))
            context.fillPath()
        }
        context.setFillColor(colour(.systemBkColor2))
        context.fill(edged ? slot : slot.insetBy(dx: -edge, dy: 0))
        context.restoreGState()
        if edged, let display = scene.audioScreenDisplay?.bounds {
            context.setFillColor(colour(.borderColor))
            context.fill(CGRect(x: CGFloat(display.left), y: tab.maxY - line, width: CGFloat(display.right - display.left), height: line))
        }
    }

    /// The navigator's status line, Sonique's own, along the display's bottom edge: a band in
    /// `StatusBarBgColor` dotted with `StatusBarFgColor`, and the title (`Sonique 1.96` idle; NullPlayer
    /// writes its own name and version) in `StatusBarTextColor`, centred on the display's span 7 px left of its
    /// middle (Trigun, Danzig and sonique all measure so).
    func statusLine() {
        guard let display = skin.display else { return }
        let bottom = display.bounds.bottom, band = CGRect(x: display.bounds.left, y: bottom - 13,
                                                         width: display.bounds.right - display.bounds.left, height: 13)
        context.saveGState()
        clip(to: display.rects)
        context.clip(to: band)
        context.setFillColor(colour(.statusBarBgColor))
        context.fill(band)
        context.setFillColor(colour(.statusBarFgColor))
        // A 2 px dot grid over the band (stopping 3 rows short, as sonique looks at 6x, made 301
        // captures worse).
        context.fill(stride(from: Int(band.minY), to: bottom, by: 2).flatMap { y in
            stride(from: Int(band.minX), to: Int(band.maxX), by: 2).map { CGRect(x: $0, y: y, width: 1, height: 1) }
        })
        let span = display.rects.filter { $0.top <= bottom - 5 && $0.bottom > bottom - 5 }
        let left = span.map(\.left).min() ?? display.bounds.left, right = span.map(\.right).max() ?? display.bounds.right
        titleLine(SoniqueSkinText(string: "NullPlayer \(host.version)", x: left + 2, baseline: bottom - 3, size: 9,
                                  colour: .statusBarTextColor),
                  centreX: (left + right) / 2 - 7, right: right - 2)
        context.restoreGState()
    }

    /// The menu screen in the display (`SoniqueSkinMenu`): each entry's lettering and boxed icon, the
    /// right column's headings and the version, in the skin's system colours.
    func menuScreen() {
        guard let display = skin.display else { return }
        let dx = display.bounds.left, dy = display.bounds.top
        context.saveGState()
        clip(to: display.rects)
        logo(at: dx, dy)
        for line in [SoniqueSkinMenu.Logo.label] + SoniqueSkinMenu.headings + [SoniqueSkinMenu.version(host.version)] {
            text(line.offset(dx, dy))
        }
        for entry in SoniqueSkinMenu.entries {
            entry.lines.forEach { text($0.offset(dx, dy)) }
            if let icon = entry.icon { menuIcon(entry.item, in: icon.offset(dx, dy).cgRect) }
        }
        context.restoreGState()
    }

    /// NullPlayer's wordmark in the logo's place (`SoniqueSkinMenu.Logo`): the swoosh, then the word
    /// filled black and edged in `LogoColor` over it, as Sonique's letters cross its swoosh.
    private func logo(at dx: Int, _ dy: Int) {
        context.addPath(SoniqueSkinMenu.Logo.swoosh.path(dx: dx, dy: dy))
        context.addPath(SoniqueSkinMenu.Logo.swooshHole.path(dx: dx, dy: dy))
        context.setFillColor(colour(.logoRingColor))
        context.fillPath(using: .evenOdd)
        let word = SoniqueSkinMenu.Logo.word.offset(dx, dy)
        draw(word.attributed(ink: SoniqueSkinRenderer.cgColor(0), outline: colour(word.colour)),
             x: word.x, baseline: word.baseline, lettering: false)
    }
}
