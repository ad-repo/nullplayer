import AppKit

/// The score over the marbles, as an arcade machine has it. Layers, not a view: they take no press from a marble under them.
final class MarbleScoreboard: CALayer {
    static let height: CGFloat = 112

    private let score = CATextLayer(), best = CATextLayer(), message = CATextLayer()
    private let labels = [CATextLayer(), CATextLayer()]
    /// The digits run up to the score rather than jump there.
    private var shown = 0, target = 0, record = 0, step = 1
    private var run: Timer?
    /// Reduce Motion: the digits jump rather than run, and the score does not bump.
    private var isCalm = false
    private static let red = NSColor(srgbRed: 1, green: 0.25, blue: 0.3, alpha: 1)

    /// Whether the digits are running up to a score now.
    var isCounting: Bool { run?.isValid ?? false }

    /// A new game: nothing scored, `record` to beat, and `hint` for what to do.
    func begin(width: CGFloat, scale: CGFloat, record: Int, hint: String, isCalm: Bool) {
        stop()
        (shown, target, self.record, self.isCalm) = (0, 0, record, isCalm)
        quietly {
            let middle = width / 2, column: CGFloat = 220
            for (index, label) in labels.enumerated() {
                label.frame = CGRect(x: middle - column + CGFloat(index) * column, y: 84, width: column, height: 24)
                write(index == 0 ? "SCORE" : "HI-SCORE", 16, Self.red, on: label)
            }
            score.frame = CGRect(x: middle - column, y: 36, width: column, height: 48)
            best.frame = CGRect(x: middle, y: 36, width: column, height: 48)
            message.frame = CGRect(x: 0, y: 4, width: width, height: 28)
            for text in labels + [score, best, message] {
                text.contentsScale = scale
                text.alignmentMode = .center
                // Readable on any desktop.
                text.shadowColor = .black
                text.shadowOpacity = 1
                text.shadowRadius = 2
                text.shadowOffset = CGSize(width: 2, height: -2)
                if text.superlayer == nil { addSublayer(text) }
            }
            draw()
            write(hint.uppercased(), 16, .white, on: message)
        }
    }

    func show(_ total: Int) {
        target = total
        step = max((total - shown) / 12, 1)
        quietly { write(total > record && record > 0 ? "NEW HI-SCORE!" : "", 16, .systemYellow, on: message) }
        guard !isCalm else {
            shown = total
            return quietly(draw)
        }
        let bump = CAKeyframeAnimation(keyPath: "transform.scale")
        bump.values = [1, 1.45, 0.92, 1]
        bump.duration = 0.35
        score.add(bump, forKey: "bump")
        run?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            shown = min(shown + step, target)
            quietly(draw)
            if shown == target { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        run = timer
    }

    /// The saved record rose since `begin` (a score from an earlier game of the same kind arrived late).
    func setRecord(_ record: Int) {
        self.record = record
        quietly(draw)
    }

    /// Stops the digits running on, for when the scoreboard leaves the marbles' view.
    func stop() {
        run?.invalidate()
        run = nil
    }

    private func draw() {
        write(Self.digits(shown), 40, .white, on: score)
        write(Self.digits(max(shown, record)), 40, shown > record ? .systemYellow : .white, on: best)
    }

    static func digits(_ score: Int) -> String { String(format: "%06d", score) }

    private func write(_ words: String, _ size: CGFloat, _ colour: NSColor, on layer: CATextLayer) {
        layer.string = NSAttributedString(string: words, attributes: [.font: ArcadeFont.font(size), .foregroundColor: colour])
    }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
