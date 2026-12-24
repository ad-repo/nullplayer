import XCTest
@testable import NullPlayer

/// Drives `BPMDetector.process` the way the audio tap does, with synthetic click tracks, so the
/// vendored aubio tempo path is exercised end to end.
final class BPMDetectorTests: XCTestCase {
    private var beatHops: [Bool] = []
    private var beatObserver: NSObjectProtocol?
    private var bpmReadings: [Int] = []
    private var bpmObserver: NSObjectProtocol?

    override func setUp() {
        super.setUp()
        beatHops = []
        bpmReadings = []
        beatObserver = NotificationCenter.default.addObserver(
            forName: .audioBeatsUpdated, object: nil, queue: nil) { [weak self] note in
            guard let beats = note.userInfo?["beats"] as? [Bool] else { return }
            self?.beatHops.append(contentsOf: beats)
        }
        bpmObserver = NotificationCenter.default.addObserver(
            forName: .bpmUpdated, object: nil, queue: .main) { [weak self] note in
            guard let bpm = note.userInfo?["bpm"] as? Int else { return }
            self?.bpmReadings.append(bpm)
        }
    }

    override func tearDown() {
        if let beatObserver { NotificationCenter.default.removeObserver(beatObserver) }
        if let bpmObserver { NotificationCenter.default.removeObserver(bpmObserver) }
        super.tearDown()
    }

    /// A mono click train: a 1 kHz decaying burst on every beat.
    private func clickTrack(bpm: Double, sampleRate: Double, seconds: Double) -> [Float] {
        let count = Int(sampleRate * seconds)
        var samples = [Float](repeating: 0, count: count)
        let burstLength = Int(0.02 * sampleRate)
        let burst: [Float] = (0..<burstLength).map { i in
            let t = Double(i) / sampleRate
            return Float(sin(2 * Double.pi * 1000 * t) * exp(-t * 300) * 0.8)
        }
        let period = sampleRate * 60 / bpm
        var beat = 0.0
        while Int(beat) + burstLength < count {
            let start = Int(beat)
            for i in 0..<burstLength { samples[start + i] += burst[i] }
            beat += period
        }
        return samples
    }

    /// Calls `process` with one mono buffer, as the audio tap does.
    private func process(_ detector: BPMDetector, _ frames: UnsafeMutablePointer<Float>, count: Int,
                         sampleRate: Double, postBeats: Bool) {
        let channels = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: 1)
        defer { channels.deallocate() }
        channels[0] = frames
        detector.process(channels: UnsafePointer(channels), channelCount: 1, frameCount: count,
                         sampleRate: sampleRate, postBeats: postBeats)
    }

    /// Feeds the samples in tap-sized buffers, then waits out the 1 s display throttle and makes
    /// one empty call so the detector posts its current reading. Returns the last reading posted.
    @discardableResult
    private func feed(_ detector: BPMDetector, _ samples: [Float], sampleRate: Double) -> Int? {
        let chunk = 1024
        let buffer = UnsafeMutablePointer<Float>.allocate(capacity: chunk)
        defer { buffer.deallocate() }
        var start = 0
        while start < samples.count {
            let n = min(chunk, samples.count - start)
            for i in 0..<n { buffer[i] = samples[start + i] }
            process(detector, buffer, count: n, sampleRate: sampleRate, postBeats: true)
            start += n
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1.1))
        process(detector, buffer, count: 0, sampleRate: sampleRate, postBeats: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return bpmReadings.last
    }

    func testClickTrackAt120BPMReportsTempoAndPostsBeats() {
        let detector = BPMDetector()
        let bpm = feed(detector, clickTrack(bpm: 120, sampleRate: 44_100, seconds: 20), sampleRate: 44_100)

        let beats = beatHops.filter { $0 }.count
        // aubio marks only some clicks as beats (10 of 40 here, on 0.5 s multiples), so this is a floor.
        XCTAssertGreaterThanOrEqual(beats, 8, "a 120 BPM click train over 20 s must post beats")
        let reported = try? XCTUnwrap(bpm)
        XCTAssertNotNil(reported, "a confident 120 BPM reading should be posted")
        XCTAssertEqual(Double(reported ?? 0), 120, accuracy: 3)
    }

    func testSilenceReportsNoBPM() {
        let detector = BPMDetector()
        let bpm = feed(detector, [Float](repeating: 0, count: 44_100 * 10), sampleRate: 44_100)

        XCTAssertNil(bpm, "silence has no tempo and must not post a reading")
        XCTAssertFalse(beatHops.contains(true), "silence must not produce beats")
    }

    func testSampleRateChangeAndResetRecoverTheTempo() {
        let detector = BPMDetector()
        let first = feed(detector, clickTrack(bpm: 120, sampleRate: 44_100, seconds: 20), sampleRate: 44_100)
        XCTAssertEqual(Double(first ?? 0), 120, accuracy: 3)

        // A new sample rate re-creates aubio's state; the same tempo must come back.
        bpmReadings = []
        let resampled = feed(detector, clickTrack(bpm: 120, sampleRate: 48_000, seconds: 20), sampleRate: 48_000)
        XCTAssertEqual(Double(resampled ?? 0), 120, accuracy: 3)

        // reset() clears the reading (posted as 0) and the next audio starts from scratch.
        bpmReadings = []
        detector.reset()
        feed(detector, [Float](repeating: 0, count: 1024), sampleRate: 48_000)
        XCTAssertEqual(bpmReadings.last, 0, "reset() must post a zero BPM")

        bpmReadings = []
        let afterReset = feed(detector, clickTrack(bpm: 120, sampleRate: 44_100, seconds: 20), sampleRate: 44_100)
        XCTAssertEqual(Double(afterReset ?? 0), 120, accuracy: 3)
    }
}
