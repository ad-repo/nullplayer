// sckrec.swift <window-id> <secs> <out.mov> [fps] [scale] — records one window with its alpha (ScreenCaptureKit, no
// shadow, no cursor, at the backing scale) to hardware ProRes 4444, so a transparent window such as the cube composites
// cleanly into a promo. Frames are written at a fixed rate, repeating the last one while the window is unchanged.
// Window ids come from `skills/app-control/scripts/winhelper windows`. Run: swift marketing/tools/sckrec.swift …
import AppKit
import ScreenCaptureKit

let args = CommandLine.arguments
guard args.count >= 4, let wid = UInt32(args[1]), let secs = Double(args[2]) else {
    FileHandle.standardError.write("usage: sckrec.swift <window-id> <secs> <out.mov> [fps] [scale]\n".data(using: .utf8)!)
    exit(2)
}
let out = args[3], fps = args.count > 4 ? Int(args[4])! : 50

_ = NSApplication.shared   // connects to the window server, which ScreenCaptureKit asserts on
let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
guard let window = content.windows.first(where: { $0.windowID == wid }) else {
    FileHandle.standardError.write("no on-screen window \(wid)\n".data(using: .utf8)!)
    exit(1)
}
let scale = args.count > 5 ? Double(args[5])! : Double(NSScreen.main?.backingScaleFactor ?? 2)
let w = Int(window.frame.width * scale) / 2 * 2, h = Int(window.frame.height * scale) / 2 * 2

let config = SCStreamConfiguration()
config.width = w
config.height = h
config.pixelFormat = kCVPixelFormatType_32BGRA
config.showsCursor = false
config.ignoreShadowsSingleWindow = true
config.shouldBeOpaque = false
config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
config.queueDepth = 6

let ffmpeg = Process()
ffmpeg.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
ffmpeg.arguments = ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(w)x\(h)", "-r", "\(fps)", "-i", "-",
                    "-c:v", "prores_videotoolbox", "-profile:v", "4444", "-pix_fmt", "bgra", out]
let pipe = Pipe()
ffmpeg.standardInput = pipe
try ffmpeg.run()

final class Sink: NSObject, SCStreamOutput {
    let lock = NSLock()
    var latest: Data?
    let w: Int, h: Int
    init(w: Int, h: Int) { self.w = w; self.h = h }
    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let px = sb.imageBuffer else { return }
        // ScreenCaptureKit marks unchanged frames idle and sends no new pixels: keep the last one.
        if let info = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) != .complete { return }
        guard CVPixelBufferGetWidth(px) == w, CVPixelBufferGetHeight(px) == h else { return }
        CVPixelBufferLockBaseAddress(px, .readOnly)
        let base = CVPixelBufferGetBaseAddress(px)!, stride = CVPixelBufferGetBytesPerRow(px)
        var d = Data(count: w * h * 4)
        d.withUnsafeMutableBytes { dst in
            for y in 0..<h { memcpy(dst.baseAddress! + y * w * 4, base + y * stride, w * 4) }
        }
        CVPixelBufferUnlockBaseAddress(px, .readOnly)
        lock.lock(); latest = d; lock.unlock()
    }
}

let sink = Sink(w: w, h: h)
let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: nil)
try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: DispatchQueue(label: "sck"))
try await stream.startCapture()

// Start the clock on the first picture, so the clip never opens on empty frames.
while (sink.lock.withLock { sink.latest == nil }) { usleep(5_000) }
let blank = Data(count: w * h * 4)
let total = Int(secs * Double(fps))
let start = Date()
var late = 0
for n in 0..<total {
    let due = start.addingTimeInterval(Double(n) / Double(fps))
    if due > Date() { Thread.sleep(until: due) } else if Date().timeIntervalSince(due) > 1 / Double(fps) { late += 1 }
    sink.lock.lock(); let frame = sink.latest ?? blank; sink.lock.unlock()
    pipe.fileHandleForWriting.write(frame)
}
try await stream.stopCapture()
try pipe.fileHandleForWriting.close()
ffmpeg.waitUntilExit()
print("sckrec \(out) \(w)x\(h) \(total) frames, \(late) late (the encoder fell behind: lower the scale)")
exit(ffmpeg.terminationStatus)
