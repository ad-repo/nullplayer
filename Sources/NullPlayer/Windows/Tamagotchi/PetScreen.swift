import AppKit

/// What the pet is up to, from its life and the player.
enum PetActivity: Equatable {
    case dead, egg, sick, eating, asleep, hungry, content

    init(_ life: PetLife, isPlaying: Bool, now: Date) {
        switch life.stage() {
        case .dead: self = .dead
        case .egg: self = .egg
        default:
            if life.isSick() { self = .sick }
            else if isPlaying { self = .eating }
            else if PetLife.isAsleep(now) { self = .asleep }
            else if life.isHungry() { self = .hungry }
            else { self = .content }
        }
    }

    var words: String {
        switch self {
        case .dead: "has died"
        case .egg: "is an egg. Play something to hatch it"
        case .sick: "is sick and needs feeding"
        case .eating: "is eating"
        case .asleep: "is asleep"
        case .hungry: "is hungry"
        case .content: "is content"
        }
    }
}

/// The egg's LCD: the pet and its meters, or its stats. Drawn in screen dots of 2 points.
final class PetScreen: NSView {
    static let size = CGSize(width: 144, height: 136)
    private static let dot: CGFloat = 2
    private static let paper = NSColor(srgbRed: 0.77, green: 0.81, blue: 0.63, alpha: 1)
    private static let ink = NSColor(srgbRed: 0.16, green: 0.2, blue: 0.13, alpha: 1)

    /// The pet's look; its frames as LCD dots are made as they are first shown.
    var pack: PetPack? { didSet { lcdFrames = [:]; needsDisplay = true } }
    var isLCD = true { didSet { needsDisplay = true } }
    var showsStats = false { didSet { needsDisplay = true; describe() } }
    /// A pet with one set of pictures for its whole life grows on the screen instead.
    var growsInSize = false

    private var lcdFrames: [PetAnimation: [CGImage]] = [:]
    private let egg = PetScreen.picture("egg.png"), grave = PetScreen.picture("grave.png")
    private var timer: Timer?
    private var animation = PetAnimation.idle
    private var frameIndex = 0
    /// Where it stands, in dots from the middle.
    private var place: CGFloat = 0
    /// Something it does once before going on as it was.
    private var once: PetAnimation?
    private var meals: Int?

    override var isFlipped: Bool { true }

    // MARK: - Animation

    /// Animates while it can be seen. Still, with Reduce Motion on: then it changes only as the pet does.
    var isRunning = false {
        didSet {
            timer?.invalidate()
            timer = nil
            if isRunning { step() }
        }
    }

    private var activity: PetActivity? {
        PetKeeper.shared.life.map { PetActivity($0, isPlaying: isPlaying, now: PetKeeper.now) }
    }

    private var isPlaying: Bool { WindowManager.shared.audioEngine.state == .playing }

    /// It waves, being poked.
    func greet() { play(.waving) }

    private func play(_ animation: PetAnimation) {
        guard activity != .dead, activity != .egg else { return }
        once = animation
        begin(animation)
    }

    /// The pet has changed: a meal is jumped for. Still, its pose is the activity's, set afresh so a one-shot pose does not linger.
    func petChanged() {
        if !isRunning { once = nil; begin(wanted.first ?? .idle) }
        let now = PetKeeper.shared.life?.meals
        if let meals, let now, now > meals { play(.jumping) }
        meals = now
        describe()
        needsDisplay = true
    }

    /// What VoiceOver reads: the stats page's lines, or the pet's activity.
    private func describe() {
        setAccessibilityLabel(PetKeeper.shared.life.flatMap { life in
            showsStats ? statLines(life).joined(separator: ", ") : activity.map { "\(life.name) \($0.words)" }
        })
    }

    private func begin(_ animation: PetAnimation) {
        self.animation = animation
        frameIndex = 0
        needsDisplay = true
    }

    private func step() {
        let count = max(1, pack?.frames(animation).count ?? 1)
        frameIndex += 1
        if frameIndex >= count {
            once = nil
            begin(next())
        } else if once == nil, !wanted.contains(animation) {
            begin(next())
        }
        if animation == .runningLeft { place = max(-12, place - 1) }
        if animation == .runningRight { place = min(12, place + 1) }
        needsDisplay = true
        let timer = Timer(timeInterval: animation.duration / Double(max(1, pack?.frames(animation).count ?? 1)), repeats: false) { [weak self] _ in
            guard let self, self.isRunning else { return }
            self.step()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// What it may be seen doing now.
    private var wanted: [PetAnimation] {
        switch activity {
        case .sick: [.failed]
        case .eating: [.review]
        case .hungry: [.waiting]
        case .content: [.idle, .runningLeft, .runningRight]
        case .asleep, .dead, .egg, nil: [.idle]
        }
    }

    private func next() -> PetAnimation {
        guard wanted.count > 1 else { return wanted[0] }
        // Mostly it stands; a walk goes on towards the middle from an edge.
        guard animation == .idle, Int.random(in: 0..<3) == 0 else { return .idle }
        return place > 6 ? .runningLeft : place < -6 ? .runningRight : Bool.random() ? .runningLeft : .runningRight
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        Self.paper.setFill()
        bounds.fill()
        guard let life = PetKeeper.shared.life, let activity else { return }
        if showsStats { drawStats(life) } else { drawPet(life, activity) }
        // The gaps between the dots.
        Self.paper.withAlphaComponent(0.18).setFill()
        for x in stride(from: 0, to: bounds.width, by: Self.dot) { NSRect(x: x, y: 0, width: 0.5, height: bounds.height).fill(using: .sourceOver) }
        for y in stride(from: 0, to: bounds.height, by: Self.dot) { NSRect(x: 0, y: y, width: bounds.width, height: 0.5).fill(using: .sourceOver) }
    }

    private func drawPet(_ life: PetLife, _ activity: PetActivity) {
        switch activity {
        case .egg:
            // It rocks to the music, and cracks as it warms.
            let wobble: CGFloat = isPlaying ? [-2, 0, 2, 0][frameIndex % 4] : frameIndex == 3 ? 1 : 0
            draw(egg, wobble: wobble, scale: 1)
            drawCracks(life.warmth(), wobble: wobble)
        case .dead:
            draw(grave, wobble: 0, scale: 1)
            write("\(life.name) · \(Self.days(life.age))", at: CGPoint(x: 6, y: 5))
            write("● new egg", at: CGPoint(x: 6, y: 20))  // the middle button
            return
        default:
            let scale: CGFloat = !growsInSize ? 1 : life.stage() == .baby ? 0.6 : life.stage() == .teen ? 0.8 : 1
            draw(frame(), wobble: place, scale: scale, alpha: activity == .asleep ? 0.45 : 1)
            if activity == .asleep { write("z Z", at: CGPoint(x: 112, y: 22)) }
        }
        // Eating, the note being filled blinks: a whole one takes some minutes.
        meter(Self.noteGlyph, life.food, x: 3, blinks: activity == .eating && frameIndex % 2 == 1)
        meter(Self.heartGlyph, life.mood, x: 39, blinks: false)
    }

    private func frame() -> CGImage? {
        guard let pack else { return nil }
        let frames: [CGImage]
        if isLCD {
            if lcdFrames[animation] == nil { lcdFrames[animation] = pack.frames(animation).compactMap(Self.lcd) }
            frames = lcdFrames[animation] ?? []
        } else {
            frames = pack.frames(animation)
        }
        return frames.isEmpty ? nil : frames[min(frameIndex, frames.count - 1)]
    }

    /// The cracks, in the egg picture's own dots of 4 points; more of them the warmer it is.
    private func drawCracks(_ warmth: Double, wobble: CGFloat) {
        let cracks: [[(CGFloat, CGFloat)]] = [[(10, 6), (11, 7), (10, 8), (11, 9)], [(12, 10), (13, 11), (12, 12), (9, 10), (8, 11)],
                                              [(7, 12), (6, 13), (13, 13), (14, 14), (15, 13), (16, 14)]]
        Self.ink.setFill()
        let left = (bounds.width - 96) / 2 + wobble * Self.dot, top = bounds.height - 108
        for (x, y) in cracks.prefix(Int(warmth * Double(cracks.count + 1))).joined() {
            NSRect(x: left + x * 4, y: top + y * 4, width: 4, height: 4).fill()
        }
    }

    /// Stands `image` on the bottom of the screen.
    private func draw(_ image: CGImage?, wobble: CGFloat, scale: CGFloat, alpha: CGFloat = 1) {
        guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
        let size = CGSize(width: 96 * scale, height: 104 * scale)
        let origin = CGPoint(x: (bounds.width - size.width) / 2 + wobble * Self.dot, y: bounds.height - size.height - 4)
        context.saveGState()
        context.setAlpha(alpha)
        context.interpolationQuality = isLCD ? .none : .high
        context.translateBy(x: origin.x, y: origin.y + size.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: size))
        context.restoreGState()
    }

    private func write(_ text: String, at point: CGPoint) {
        (text as NSString).draw(at: point, withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 10, weight: .bold), .foregroundColor: Self.ink])
    }

    private func drawStats(_ life: PetLife) {
        for (row, line) in statLines(life).enumerated() { write(line, at: CGPoint(x: 8, y: 8 + CGFloat(row) * 17)) }
    }

    private func statLines(_ life: PetLife) -> [String] {
        let stone = PetKeeper.shared.tombstone
        var lines = [life.name, "Age   \(Self.days(life.age))", "Meals \(life.meals)", "Heard \(Self.hours(life.secondsHeard))"]
        if let artist = stone?.topArtist { lines += ["Loved", String(artist.prefix(20))] }
        else { lines += ["Food  \(Int((life.food * 100).rounded()))%", "Mood  \(Int((life.mood * 100).rounded()))%"] }
        if life.hasSitter { lines.append("With the sitter") }
        return lines
    }

    static func days(_ age: TimeInterval) -> String {
        let days = Int(age / PetRules.day)
        return days == 1 ? "1 day" : "\(days) days"
    }

    static func hours(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(Int(seconds)) s" : seconds < 3600 ? "\(Int(seconds / 60)) min" : String(format: "%.1f h", seconds / 3600)
    }

    private static let noteGlyph = ["..##.", "..#.#", "..#..", "###..", "###.."]
    private static let heartGlyph = [".#.#.", "#####", "#####", ".###.", "..#.."]

    /// Four glyphs, the empty ones faint.
    private func meter(_ glyph: [String], _ value: Double, x: CGFloat, blinks: Bool) {
        let full = value <= 0 ? 0 : Int((value * 4).rounded(.up))
        for mark in 0..<4 {
            Self.ink.withAlphaComponent(mark < full - (blinks ? 1 : 0) ? 1 : 0.18).setFill()
            for (row, line) in glyph.enumerated() {
                for (column, dot) in line.enumerated() where dot == "#" {
                    NSRect(x: (x + CGFloat(mark * 8 + column)) * Self.dot, y: CGFloat(3 + row) * Self.dot, width: Self.dot, height: Self.dot).fill(using: .sourceOver)
                }
            }
        }
    }

    private static func picture(_ name: String) -> CGImage? {
        PetPack.bundled(name).flatMap { NSImage(contentsOf: $0) }?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(lcd)
    }

    /// `image` as the LCD shows it: 48x52 dots in three shades.
    static func lcd(_ image: CGImage) -> CGImage? {
        let width = 48, height = 52
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4) else { return nil }
        let shades: [(UInt8, UInt8, UInt8)] = [(41, 51, 33), (104, 118, 78), (160, 173, 122)]
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Double(pixels[i + 3])
            guard alpha >= 110 else {
                for c in 0..<4 { pixels[i + c] = 0 }
                continue
            }
            // The colours are premultiplied, so against their own alpha.
            let light = (0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])) / alpha
            let shade = shades[light < 0.36 ? 0 : light < 0.6 ? 1 : 2]
            (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) = (shade.0, shade.1, shade.2, 255)
        }
        return context.makeImage()
    }
}
