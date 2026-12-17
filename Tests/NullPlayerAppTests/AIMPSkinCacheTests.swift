import CoreGraphics
import XCTest
@testable import NullPlayer

/// `AIMPSkinCache`'s check on a kept value, which the canvas's slicings rely on to hold their source
/// weakly: a value whose source is gone is made again, not handed back.
final class AIMPSkinCacheTests: XCTestCase {
    private final class Box: @unchecked Sendable {
        weak var source: CGImage?
        let made: Int
        init(source: CGImage, made: Int) { (self.source, self.made) = (source, made) }
    }

    private static func image() -> CGImage? {
        CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }

    func testAValueWhoseSourceIsGoneIsMadeAgain() throws {
        let cache = AIMPSkinCache<Int, Box>(limit: 4)
        var makes = 0
        var source: CGImage? = try XCTUnwrap(Self.image())
        let first = cache.value(1, isValid: { $0.source === source }) { makes += 1; return Box(source: source!, made: makes) }
        XCTAssertEqual(cache.value(1, isValid: { $0.source === source }) { makes += 1; return Box(source: source!, made: makes) }.made,
                       first.made, "kept while its source lives")
        source = nil
        XCTAssertNil(first.source, "the cache does not keep the source alive")
        let other = try XCTUnwrap(Self.image())
        let again = cache.value(1, isValid: { $0.source === other }) { makes += 1; return Box(source: other, made: makes) }
        XCTAssertEqual(again.made, 2, "made again for another source")
        XCTAssertEqual(cache.count, 1)
    }

    // MARK: - The caches

    /// A value is made outside the cache's lock: another window's lookup goes through while one is
    /// being made (a blur, a mask), rather than waiting on the lock for it.
    func testCacheMakesOutsideItsLock() {
        let cache = AIMPSkinCache<Int, Int>(limit: 4)
        XCTAssertEqual(cache.value(1) { 10 }, 10)
        let looked = DispatchSemaphore(value: 0)
        let made = cache.value(2) { () -> Int in
            DispatchQueue.global().async {
                XCTAssertEqual(cache.value(1) { 0 }, 10)
                looked.signal()
            }
            XCTAssertEqual(looked.wait(timeout: .now() + 2), .success, "a lookup waited for a value being made")
            return 20
        }
        XCTAssertEqual(made, 20)
        XCTAssertEqual(cache.value(2) { 0 }, 20, "made once, then kept")
    }

    /// At most `limit` values are kept, the oldest stored let go first.
    func testCacheKeepsAtMostItsLimit() {
        let cache = AIMPSkinCache<Int, Int>(limit: 3)
        for key in 1...5 { _ = cache.value(key) { key } }
        XCTAssertEqual(cache.count, 3)
        XCTAssertEqual(cache.value(5) { -1 }, 5, "the newest kept")
        XCTAssertEqual(cache.value(3) { -1 }, 3)
        XCTAssertEqual(cache.value(1) { -1 }, -1, "the oldest let go, and made again")
        XCTAssertEqual(cache.count, 3)
    }
}
