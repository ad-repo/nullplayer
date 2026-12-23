import CoreGraphics
import Foundation

/// The visualization screen's VU mode: two analog meter faces, drawn here at the box's own shape.
extension AIMPSkinPainter {
    /// Analog VU meters for the visualization screen's VU mode, laid out as AIMP 2.6's: two white
    /// faces side by side across the whole box, "VU" in their top corners, an arc of ticks from −20 to
    /// +3 with a red arc over 0…+3, and a black needle from a grey cap at the bottom. AIMP draws its
    /// own from art built into AIMP, which no skin carries; these are drawn here, at a meter's own
    /// shape: each face no taller than `faceAspect` lets it, centred in the box (Bento's 122x99 cover
    /// box stretched its faces to 60x99, the arc a sliver at the bottom).
    func drawMeters(in rect: CGRect, id: AIMPSkinControl.ID) {
        let playing = host.player.playState == .playing
        let gap: CGFloat = 2
        let width = (rect.width - gap) / 2
        let height = min(rect.height, (width / Self.faceAspect).rounded())
        let top = (rect.midY - height / 2).rounded()
        for (index, level) in [host.feedback.levelL, host.feedback.levelR].enumerated() {
            let face = CGRect(x: rect.minX + CGFloat(index) * (width + gap), y: top, width: width, height: height)
            let needle = playing ? host.feedback.gaugeLevels[id.meter(index)] ?? Self.needle(level: level) : 0
            drawMeter(in: face, needle: needle)
        }
    }

    /// A VU face's width over its height: wider than tall, as a meter's face is.
    static let faceAspect: CGFloat = 4.0 / 3.0

    /// Where a VU needle stands for an output `level`, 0 (−20 dB and below) to 1 (+3 dB). A real VU's
    /// scale is even in voltage, so −20…0 dB take most of the arc; 0 dB is a level of about 0.7.
    static func needle(level: Double) -> Double {
        let db = min(3, max(-20, 20 * log10(max(level, 0.0001) / 0.7)))
        return meterFraction(db)
    }

    private static func meterFraction(_ db: Double) -> Double {
        let low = pow(10, -20.0 / 20), high = pow(10, 3.0 / 20)
        return (pow(10, db / 20) - low) / (high - low)
    }

    /// A VU face's fill: AIMP's faces are a soft light grey, a touch darker toward the bottom, not
    /// paper white. Made once, not per face (`drawMeter`).
    private static let faceShade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                              colors: [CGColor(gray: 0.89, alpha: 1), CGColor(gray: 0.78, alpha: 1)] as CFArray,
                                              locations: [0, 1])

    /// One VU face, its needle at `needle` (0–1 along the arc).
    private func drawMeter(in face: CGRect, needle: Double) {
        guard face.width > 8, face.height > 8 else { return }
        let ink = CGColor(gray: 0.15, alpha: 1), red = CGColor(red: 0.72, green: 0.16, blue: 0.12, alpha: 1)
        context.saveGState()
        context.clip(to: face)
        if let shade = Self.faceShade {
            context.drawLinearGradient(shade, start: CGPoint(x: face.midX, y: face.minY),
                                       end: CGPoint(x: face.midX, y: face.maxY), options: [])
        }
        context.setStrokeColor(CGColor(gray: 0.45, alpha: 1))
        context.setLineWidth(1)
        context.stroke(face.insetBy(dx: 0.5, dy: 0.5))

        // The needle's pivot sits below the face; the arc spans 92° about straight up.
        let radius = min(face.width * 0.50, face.height * 1.05)
        let pivot = CGPoint(x: face.midX, y: face.maxY + radius * 0.08)
        let sweep = 46.0 * Double.pi / 180
        func fraction(_ db: Double) -> Double { Self.meterFraction(db) }
        func point(_ t: Double, _ r: CGFloat) -> CGPoint {
            let angle = -sweep + 2 * sweep * min(1, max(0, t))
            return CGPoint(x: pivot.x + CGFloat(sin(angle)) * r, y: pivot.y - CGFloat(cos(angle)) * r)
        }
        let scale = radius * 0.80
        // The arc and its red end.
        let arc = CGMutablePath()
        for step in 0...40 { let p = point(Double(step) / 40, scale); step == 0 ? arc.move(to: p) : arc.addLine(to: p) }
        context.addPath(arc)
        context.setStrokeColor(ink)
        context.setLineWidth(max(0.6, face.height / 70))
        context.strokePath()
        let hot = CGMutablePath()
        for step in 0...12 {
            let p = point(fraction(0) + (1 - fraction(0)) * Double(step) / 12, scale + max(1.5, face.height / 30))
            step == 0 ? hot.move(to: p) : hot.addLine(to: p)
        }
        context.addPath(hot)
        context.setStrokeColor(red)
        context.setLineWidth(max(1.5, face.height / 18))
        context.strokePath()
        // Ticks and their labels.
        let font = AIMPSkinFont(name: "Tahoma", height: Int(max(5, (face.height * 0.11).rounded())), bold: false, color: 0xFF26_2626)
        let tick = max(2, face.height / 16)
        for db in [-20.0, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3] {
            let t = fraction(db)
            context.move(to: point(t, scale))
            context.addLine(to: point(t, scale + tick))
            context.setStrokeColor(db > 0 ? red : ink)
            context.setLineWidth(max(0.6, face.height / 70))
            context.strokePath()
            // Every mark is labelled on a big face; a small one keeps −20, −10, −5, 0 and +3 apart.
            let labelled: Set<Double> = face.width >= 120 ? [-20, -10, -7, -5, -3, -2, 0, 2, 3] : [-20, -10, -5, 0, 3]
            guard face.height >= 30, labelled.contains(db) else { continue }
            let label = point(t, scale + tick + CGFloat(font.height) * 0.9)
            canvas.draw(db > 0 ? "+\(Int(db))" : "\(Int(db))", font: font, at: label,
                        centeredIn: CGRect(x: label.x - 20, y: label.y - 4, width: 40, height: 8))
        }
        canvas.draw("VU", font: font, at: CGPoint(x: face.minX + 4, y: face.minY + CGFloat(font.height) * 0.8), centeredIn: nil)
        let right = face.maxX - 4 - canvas.width("VU", font: font)
        canvas.draw("VU", font: font, at: CGPoint(x: right, y: face.minY + CGFloat(font.height) * 0.8), centeredIn: nil)

        // The needle, and its grey cap.
        context.move(to: pivot)
        context.addLine(to: point(needle, radius * 0.96))
        context.setStrokeColor(CGColor(gray: 0.08, alpha: 1))
        context.setLineWidth(max(0.8, face.height / 45))
        context.strokePath()
        let cap = face.height * 0.22
        context.move(to: CGPoint(x: face.midX - cap * 0.7, y: face.maxY))
        context.addLine(to: CGPoint(x: face.midX, y: face.maxY - cap))
        context.addLine(to: CGPoint(x: face.midX + cap * 0.7, y: face.maxY))
        context.closePath()
        context.setFillColor(CGColor(gray: 0.72, alpha: 1))
        context.fillPath()
        context.restoreGState()
    }
}
