import CoreGraphics
import CoreText
import Foundation

extension AIMPSkinPainter {
    /// NullPlayer's playlist in the skin's colours and fonts, as AIMP lays its list out: a header over
    /// each group (its expand button, switch, name, and its run's count and length, `headers`), then
    /// each track on two lines, its switch, number, title and length, its format and size under the
    /// title with its rating marks at the right; the playing row and the selected one lit. `shown` are
    /// the rows the quick search leaves, `rows` those in view (`AIMPSkinLayout.Look.playlist`).
    func drawPlaylist(_ style: AIMPSkinControl.Playlist, rows: AIMPSkinLayout.Rows, shown: [Int],
                      headers: [Int: AIMPSkinLayout.GroupHeader], in rect: CGRect) {
        // Its background colour, then its own background picture over it (GX-77's paper sheet; Crysis 2
        // Nanosuite's hex wallpaper, 47 % opaque over its slate `BK`, as AIMP 5.40's conversion
        // keeps both, ad-repo/nullplayer#855).
        canvas.fill(rect, argb: argb(style.background))
        if let picture = image(style.picture), picture.hasPixels {
            paint(picture, in: rect)
            canvas.fill(rect, argb: argb(style.overlay).map { color in
                style.overlayAlpha.map { color & 0x00FF_FFFF | UInt32(clamping: max(0, min(255, $0))) << 24 } ?? color
            })
        }
        context.saveGState()
        context.clip(to: rect)
        drawGroupedRows(style, rows: rows, shown: shown, headers: headers, in: rect)
        context.restoreGState()
    }

    /// A row's track, its line's rect under any header, and its look by its state and where the
    /// keyboard is; its picture and fill painted over `lit` (the whole line unless given), and round
    /// it the focused row's dotted rectangle.
    private func beginRow(_ slot: AIMPSkinLayout.Rows.Slot, style: AIMPSkinControl.Playlist, shown: [Int], in rect: CGRect,
                          lit: (CGRect) -> CGRect = { $0 }) -> (index: Int, row: AIMPSkinPlayerSnapshot.Playlist.Row, line: CGRect,
                                                                  look: AIMPSkinControl.Playlist.Look) {
        let index = shown[slot.row], row = host.player.playlist.rows[index]
        let line = CGRect(x: rect.minX, y: rect.minY + slot.top + slot.header, width: rect.width, height: slot.height - slot.header)
        let playing = index == host.player.playlistIndex, selected = flow.state.lists.playlistSelection.contains(index)
        let state: AIMPSkinControl.Playlist.Row = playing && selected ? .playingSelected : playing ? .playing : selected ? .selected : .normal
        if let rowPicture = image(style.rowPicture), rowPicture.hasPixels { paint(rowPicture, in: line) }
        let look = style.look(state, listFocus)
        canvas.fill(lit(line), argb: argb(look.fill))
        drawFocusRect(style, index: index, around: lit(line))
        return (index, row, line, look)
    }

    /// The dotted rectangle round the focused row, on its fill's outermost pixels, every other one
    /// lit from its top left corner, in the skin's `FocusRectColor`; drawn wherever the keyboard
    /// is, as AIMP 5.40 draws it (4X's orange, 2026-12-18).
    private func drawFocusRect(_ style: AIMPSkinControl.Playlist, index: Int, around rect: CGRect) {
        guard index == flow.state.lists.playlistFocus, let color = argb(style.focusRect) else { return }
        canvas.dots(around: rect.integral, argb: color)
    }

    private static func time(_ seconds: Int) -> String {
        seconds > 0 ? AIMPSkinFormat.minutes(seconds) : ""
    }

    private static func timeWidth(_ time: String, font: AIMPSkinFont) -> CGFloat {
        CGFloat(time.count) * CGFloat(font.height) * 0.55 + 6
    }

    /// AIMP's rows: group headers, and two lines a track, or its title's alone (`playlistShowsDetails`).
    private func drawGroupedRows(_ style: AIMPSkinControl.Playlist, rows: AIMPSkinLayout.Rows, shown: [Int],
                                 headers: [Int: AIMPSkinLayout.GroupHeader], in rect: CGRect) {
        let drawn = { (name: String?) in self.image(name).flatMap { $0.hasPixels ? $0 : nil } }
        let expand = drawn(style.expandButtons), switches = drawn(style.switches)
        let headerSwitches = drawn(style.headerSwitches) ?? switches, marks = drawn(style.marks)
        // The switches stand in a column after the expand buttons', from the skin's indents where it
        // gives them; the text after them. An expand button at the right takes no room here.
        let expandRoom = style.expandOnRight ? 0 : expand.map { $0.frameSize.width + 3 } ?? 0
        let switchX = rect.minX + (style.itemIndents.map { CGFloat($0.left) } ?? 3) + expandRoom
        let textX = switchX + (switches.map { $0.frameSize.width + 4 } ?? 0)
        let headerSwitchX = style.headerIndents.map { rect.minX + CGFloat($0.left) + expandRoom } ?? switchX
        // A header's name clears its own switch (a skin may give headers one and rows none).
        let headerTextX = style.headerIndents == nil
            ? max(textX, switchX + (headerSwitches.map { $0.frameSize.width + 4 } ?? 0))
            : headerSwitchX + (headerSwitches.map { $0.frameSize.width + 4 } ?? 0)
        // A skin that indents its rows lights the whole row, its switch inside (Soot in AIMP 5.40);
        // one that does not, from its text, its switches in a column outside (4X).
        let litFrom = { (x: CGFloat) in style.itemIndents == nil ? x - 2 : rect.minX }
        let selection = flow.state.lists.playlistSelection
        // Hidden details take the number, the second line and the rating with them: all three are one flag.
        let details = host.player.playlistShowsDetails
        for slot in rows.slots {
            if slot.header > 0, let header = headers[slot.row] {
                let band = CGRect(x: rect.minX, y: rect.minY + slot.top, width: rect.width, height: slot.header)
                // Lit while every row of its group is selected.
                let group = slot.row..<min(shown.count, slot.row + header.count)
                if !group.isEmpty, group.allSatisfy({ selection.contains(shown[$0]) }), let fill = style.headerSelected[listFocus] {
                    let from = litFrom(headerTextX)
                    canvas.fill(CGRect(x: from, y: band.minY, width: max(0, band.maxX - from), height: band.height), argb: argb(fill))
                }
                drawGroupHeader(header, style: style, expand: expand, switches: headerSwitches, switchX: headerSwitchX, textX: headerTextX,
                                in: band)
            }
            let (index, row, full, look) = beginRow(slot, style: style, shown: shown, in: rect) { line in
                let from = litFrom(textX)
                return CGRect(x: from, y: line.minY, width: max(0, line.maxX - from), height: line.height)
            }
            // The time and marks end the skin's right indent in.
            let line = CGRect(x: full.minX, y: full.minY, width: max(0, full.width - CGFloat(style.itemIndents?.right ?? 0)), height: full.height)
            guard let font = look.font.map({ self.font($0) }) else { continue }
            let detail = look.detailFont.map { self.font($0) } ?? font
            let (above, below) = AIMPSkinPlaylistMetrics.padding(style)
            // Alone, the title is centred in its line, which is the tallest state's (`AIMPSkinPlaylistMetrics`).
            let titleLine = details ? CGFloat(font.height) : line.height - above - below
            let first = AIMPSkinPlaylistMetrics.titleMiddle(top: line.minY, line: titleLine, above: above)
            let second = AIMPSkinPlaylistMetrics.detailsMiddle(top: line.minY, line: CGFloat(font.height), detail: CGFloat(detail.height),
                                                               above: above)
            if let switches {
                let size = switches.frameSize
                paint(switches, in: CGRect(x: switchX, y: (first - size.height / 2).rounded(), width: size.width, height: size.height),
                      frame: Self.switchedOn(switches))
            }
            // The number, the title after it, and the details under the title.
            let number = details ? "\(index + 1). " : ""
            let titleX = textX + canvas.width(number, font: font)
            let time = Self.time(row.seconds), timeWidth = Self.timeWidth(time, font: font)
            canvas.draw(time, font: font, at: CGPoint(x: line.maxX - timeWidth, y: first), centeredIn: nil, clippedTo: line)
            let room = CGRect(x: textX, y: line.minY, width: max(0, line.maxX - timeWidth - 4 - textX), height: line.height)
            canvas.draw(number + row.title, font: font, at: CGPoint(x: textX, y: first), centeredIn: nil, clippedTo: room)
            guard details else { continue }
            // The rating's five marks at the right of the second line; NullPlayer's rows carry none.
            var detailRight = line.maxX - 4
            if let marks {
                let size = marks.frameSize
                for mark in 0..<5 {
                    let x = line.maxX - 6 - CGFloat(5 - mark) * size.width
                    paint(marks, in: CGRect(x: x, y: (second - size.height / 2).rounded(), width: size.width, height: size.height))
                }
                detailRight = line.maxX - 10 - 5 * size.width
            }
            canvas.draw(row.details, font: detail, at: CGPoint(x: titleX, y: second), centeredIn: nil,
                        clippedTo: CGRect(x: titleX, y: line.minY, width: max(0, detailRight - titleX), height: line.height))
        }
    }

    /// A group's header: its picture (else a rule under it in the header's colour), its expand
    /// button shown open, its switch, its name, and at the right its run's count and length
    /// (`24 / 1:35:02`).
    private func drawGroupHeader(_ header: AIMPSkinLayout.GroupHeader, style: AIMPSkinControl.Playlist,
                                 expand: AIMPSkinImage?, switches: AIMPSkinImage?, switchX: CGFloat, textX: CGFloat, in band: CGRect) {
        let font = self.font(style.headerFont)
        if let picture = image(style.headerPicture), picture.hasPixels {
            paint(picture, in: band)
        } else {
            canvas.fill(CGRect(x: band.minX + 3, y: band.maxY - 2, width: band.width - 6, height: 1), argb: font.color & 0x00FF_FFFF | 0x8000_0000)
        }
        let middle = band.midY
        if let expand {
            let size = expand.frameSize
            let x = style.expandOnRight ? band.maxX - size.width - 3 : band.minX + 3
            paint(expand, in: CGRect(x: x, y: (middle - size.height / 2).rounded(), width: size.width, height: size.height),
                  frame: min(1, expand.frameCount - 1))
        }
        if let switches {
            let size = switches.frameSize
            paint(switches, in: CGRect(x: switchX, y: (middle - size.height / 2).rounded(), width: size.width, height: size.height),
                  frame: Self.switchedOn(switches))
        }
        let totals = "\(header.count) / \(AIMPSkinFormat.length(header.seconds))"
        let totalsWidth = canvas.width(totals, font: font)
        // The totals end the right indent in, and clear an expand button drawn at the right.
        let expandAtRight = style.expandOnRight ? expand.map { $0.frameSize.width + 3 } ?? 0 : 0
        let right = min(band.maxX - CGFloat(style.headerIndents?.right ?? 0), band.maxX - expandAtRight)
        canvas.draw(totals, font: font, at: CGPoint(x: right - totalsWidth - 8, y: middle), centeredIn: nil, clippedTo: band)
        canvas.draw(header.name, font: font, at: CGPoint(x: textX, y: middle), centeredIn: nil,
                    clippedTo: CGRect(x: textX, y: band.minY, width: max(0, right - totalsWidth - 16 - textX), height: band.height))
    }

    /// A switch's frame for a track or group that plays: every one does in NullPlayer, which has no
    /// per-track switch. The second frame is the switch on (AIMP 5.40: Soot's filled dot, 4X's tick
    /// and filled square); a picture of one frame has only that.
    private static func switchedOn(_ switches: AIMPSkinImage) -> Int { min(1, switches.frameCount - 1) }
}
