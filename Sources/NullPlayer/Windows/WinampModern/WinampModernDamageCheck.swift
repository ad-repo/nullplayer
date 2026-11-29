import AppKit

/// `WINAMP_MODERN_DAMAGE_CHECK=1`: the live check for partial repaints (B488).
///
/// A `.wal` window repaints only the rects something asked for, so a change nobody asked to repaint
/// leaves stale pixels on screen, and no headless sweep can see it (the harness draws every frame
/// whole). With this on, every partial frame is also recorded whole and drawn into a second canvas,
/// and the window's picture is compared with it pixel for pixel. The window's own frame is exactly
/// the one it draws without the check: its rects, and what `WasabiDrawList.mayDraw` keeps of them.
///
/// **A pixel counts once it has differed for `staleAfter`.** A difference on its own is normal:
/// content that moves on its own clock — a scrolling playlist row, a vis's caps, a clock readout —
/// is recorded fresh into the whole picture but repainted on its own tick, so between ticks the
/// whole picture is a few milliseconds ahead of the window. Nothing ticks slower than once a second,
/// so a pixel still wrong after that is one no repaint is coming for.
///
/// Logs `DAMAGE-CHECK STALE <window> box=<x,y,w,h> pixels=<n> age=<s>` (canvas pixels, top-left
/// origin) at most once a second while any pixel is stale, and `DAMAGE-CHECK <window> frames=<n>
/// stale=<n>` every 500 frames, so a quiet log is a check that ran. With
/// `WINAMP_MODERN_DAMAGE_CHECK_DUMP=<dir>`, the first five stale frames are written there as
/// `stale<n>-window.png` and `stale<n>-whole.png`. It doubles the raster work: a measuring
/// instrument, never a mode to profile.
final class WinampModernDamageCheck {
    static let isEnabled = ProcessInfo.processInfo.environment["WINAMP_MODERN_DAMAGE_CHECK"] == "1"
    static let staleAfter: CFTimeInterval = 1

    private let label: String
    private let truth = WinampModernCanvas()
    private let dumpDirectory = ProcessInfo.processInfo.environment["WINAMP_MODERN_DAMAGE_CHECK_DUMP"]
    /// Per pixel, when it started to differ; 0 while it matches.
    private var since: [CFTimeInterval] = []
    /// Per row, whether any of its pixels has a `since`, so a matching row is cleared only once.
    private var rowsDiffering: [Bool] = []
    private var checked = 0
    private var staleFrames = 0
    private var lastReport: CFTimeInterval = 0

    init(label: String) {
        self.label = label
    }

    /// A whole frame redrew every pixel: nothing differs any longer.
    func canvasRedrawnWhole() {
        since = []
        rowsDiffering = []
    }

    /// On the canvas queue, after the window's canvas drew `job` over the frame's rects only into
    /// `partial`.
    func verify(_ job: WinampModernCanvas.Job, partial: WinampModernCanvas.Frame) {
        guard let whole = truth.render(job) else { return }
        checked += 1
        let now = CACurrentMediaTime()
        if let stale = stalePixels(partial.picture, whole.picture, now: now) {
            staleFrames += 1
            if now - lastReport >= 1 {
                lastReport = now
                NSLog("%@", "DAMAGE-CHECK STALE \(label) box=\(NSStringFromRect(stale.box)) pixels=\(stale.pixels) "
                    + String(format: "age=%.1f", stale.age))
                dump(partial.picture, whole.picture)
            }
        }
        if checked % 500 == 0 { NSLog("%@", "DAMAGE-CHECK \(label) frames=\(checked) stale=\(staleFrames)") }
    }

    /// The box around every pixel that has differed for `staleAfter`, how many, and the oldest's age.
    private func stalePixels(_ window: CGImage, _ whole: CGImage,
                             now: CFTimeInterval) -> (box: CGRect, pixels: Int, age: CFTimeInterval)? {
        guard window.width == whole.width, window.height == whole.height, window.bitsPerPixel == 32,
              whole.bitsPerPixel == 32, window.bytesPerRow == whole.bytesPerRow,
              let left = window.dataProvider?.data as Data?, let right = whole.dataProvider?.data as Data?,
              left.count == right.count else {
            canvasRedrawnWhole()
            return nil
        }
        let width = window.width, height = window.height, stride = window.bytesPerRow / 4
        if since.count != width * height {
            since = Array(repeating: 0, count: width * height)
            rowsDiffering = Array(repeating: false, count: height)
        }
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1, pixels = 0, oldest: CFTimeInterval = 0
        left.withUnsafeBytes { (l: UnsafeRawBufferPointer) in
            right.withUnsafeBytes { (r: UnsafeRawBufferPointer) in
                let a = l.bindMemory(to: UInt32.self), b = r.bindMemory(to: UInt32.self)
                for y in 0..<height {
                    let row = y * stride
                    guard memcmp(l.baseAddress! + row * 4, r.baseAddress! + row * 4, width * 4) != 0 else {
                        if rowsDiffering[y] {
                            for x in 0..<width { since[y * width + x] = 0 }
                            rowsDiffering[y] = false
                        }
                        continue
                    }
                    rowsDiffering[y] = true
                    for x in 0..<width {
                        let pixel = y * width + x
                        guard a[row + x] != b[row + x] else {
                            since[pixel] = 0
                            continue
                        }
                        guard since[pixel] > 0 else {
                            since[pixel] = now
                            continue
                        }
                        let age = now - since[pixel]
                        guard age >= Self.staleAfter else { continue }
                        pixels += 1
                        oldest = max(oldest, age)
                        minX = min(minX, x); maxX = max(maxX, x)
                        minY = min(minY, y); maxY = max(maxY, y)
                    }
                }
            }
        }
        guard pixels > 0 else { return nil }
        return (CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1), pixels, oldest)
    }

    private var dumped = 0

    private func dump(_ window: CGImage, _ whole: CGImage) {
        guard let dumpDirectory, dumped < 5 else { return }
        dumped += 1
        for (name, image) in [("window", window), ("whole", whole)] {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(dumpDirectory)/stale\(dumped)-\(name).png"))
        }
    }
}
