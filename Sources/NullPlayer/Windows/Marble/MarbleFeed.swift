import AppKit

/// A window's picture, and the same made ready for a marble of `style`, which takes a while.
struct MarblePicture {
    let picture: CGImage
    let style: MarbleStyle
    let art: CGImage

    init(_ picture: CGImage, for style: MarbleStyle) {
        self.picture = picture
        self.style = style
        art = MarbleMaterial.squareArt(picture, for: style)
    }
}

/// Keeps the marbles' pictures live: photographs each hidden window over and over, and hands on the pictures that changed.
/// The windows go on drawing at alpha 0 because of `WindowStandIn.begin(keepsDrawing:)`. Main thread only.
final class MarbleFeed {
    /// The shorter side of a picture, in pixels: the biggest marble is about 310 across, and Full Face fills it with that side.
    static let maxSide: CGFloat = 320
    /// The main thread's share of each turn; the windows it does not reach go first in the next.
    private static let budget: TimeInterval = 0.008

    /// How long a window may stay the same before it is looked at only every `stillInterval`.
    private static let stillAfter: TimeInterval = 1
    private static let stillInterval: TimeInterval = 0.25

    private final class Source {
        weak var window: NSWindow?
        /// One is being made into a marble's picture.
        var isBusy = false
        /// When it last had something new, and when it was last looked at.
        var changed = ProcessInfo.processInfo.systemUptime, seen: TimeInterval = 0
        /// Written on `queue` only.
        var last: CFData?
        #if DEBUG
        var changes = 0
        #endif
        init(_ window: NSWindow) { self.window = window }
    }

    private let sources: [Source]
    private let style: () -> MarbleStyle
    private let onPicture: (Int, MarblePicture) -> Void
    private let queue = DispatchQueue(label: "NullPlayer.MarbleFeed", qos: .userInitiated)
    private let tapped = NSHashTable<NSView>.weakObjects()
    private var timer: Timer?
    private var next = 0

    /// `onPicture` gets a window's index and its new picture, made for `style`.
    init(windows: [NSWindow], style: @escaping () -> MarbleStyle, onPicture: @escaping (Int, MarblePicture) -> Void) {
        self.style = style
        sources = windows.map(Source.init)
        self.onPicture = onPicture
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1 / FrameTap.rate, repeats: true) { [weak self] _ in self?.turn() }
        // In a menu or a drag too.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        for case let view as any GPUPicturedView in tapped.allObjects { view.frameTap.isOn = false }
        tapped.removeAllObjects()
    }

    private func turn() {
        let start = ProcessInfo.processInfo.systemUptime
        #if DEBUG
        defer { trace(spent: ProcessInfo.processInfo.systemUptime - start) }
        #endif
        for _ in sources.indices {
            photograph(next)
            next = (next + 1) % sources.count
            if ProcessInfo.processInfo.systemUptime - start > Self.budget { return }
        }
    }

    private func photograph(_ index: Int) {
        let source = sources[index]
        let now = ProcessInfo.processInfo.systemUptime
        let isStill = now - source.changed > Self.stillAfter
        guard !source.isBusy, !isStill || now - source.seen > Self.stillInterval,
              let view = source.window?.contentView else { return }
        source.seen = now
        // Each time: a window may change what it shows.
        for gpu in view.gpuPicturedViews where !gpu.frameTap.isOn {
            gpu.frameTap.isOn = true
            tapped.add(gpu)
        }
        guard let picture = autoreleasepool(invoking: { view.shownPicture(maxSide: Self.maxSide) }) else { return }
        source.isBusy = true
        let style = style()
        queue.async { [weak self] in
            let new = autoreleasepool { () -> MarblePicture? in
                let bytes = picture.dataProvider?.data
                guard bytes == nil || bytes != source.last else { return nil }
                source.last = bytes
                return MarblePicture(picture, for: style)
            }
            DispatchQueue.main.async {
                source.isBusy = false
                guard let self, self.timer != nil, let new else { return }
                source.changed = ProcessInfo.processInfo.systemUptime
                self.onPicture(index, new)
                #if DEBUG
                source.changes += 1
                #endif
            }
        }
    }

    #if DEBUG
    /// `MARBLE_FEED_TRACE=1`: every two seconds, how many new pictures a second each window gave, and the main thread's
    /// share. A folder in its place gets each window's newest picture too.
    private static let traceTarget = ProcessInfo.processInfo.environment["MARBLE_FEED_TRACE"]
    private var traceStart = ProcessInfo.processInfo.systemUptime
    private var traceSpent: TimeInterval = 0

    private func trace(spent: TimeInterval) {
        guard let target = Self.traceTarget else { return }
        traceSpent += spent
        let elapsed = ProcessInfo.processInfo.systemUptime - traceStart
        guard elapsed >= 2 else { return }
        let rates = sources.enumerated().map { index, source in
            "\(index) \(source.window?.title ?? "gone") \(Int((Double(source.changes) / elapsed).rounded()))"
        }
        NSLog("Marble feed: main %.1f%%, a second: %@", traceSpent / elapsed * 100, rates.joined(separator: " | "))
        if target.hasPrefix("/") {
            for (index, source) in sources.enumerated() {
                guard let picture = source.window?.contentView?.shownPicture(maxSide: Self.maxSide) else { continue }
                try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(target)/\(index).png"))
            }
        }
        sources.forEach { $0.changes = 0 }
        traceStart = ProcessInfo.processInfo.systemUptime
        traceSpent = 0
    }
    #endif
}
