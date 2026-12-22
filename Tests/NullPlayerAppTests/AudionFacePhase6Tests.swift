import CoreGraphics
import XCTest
@testable import NullPlayer

/// Phase 6: the face window redraws only what changed, and what it holds is still the full render.
final class AudionFacePhase6Tests: XCTestCase {
    /// Every kind of change the window sees, in a row: after each, the canvas equals a full render of
    /// the same scene, byte for byte, and redrew only the rects that change touches.
    func testTheCanvasMatchesAFullRenderThroughEveryChange() async throws {
        let face = try await AudionFaceFuzzTests.everyElementFixture().load()
        var host = AudionFaceHostState()
        var interaction = AudionFaceInteractionState()
        let canvas = AudionFaceCanvas()
        let whole = AudionFaceRect(x: 0, y: 0, width: face.base.width, height: face.base.height)
        let albumBox = try XCTUnwrap(face.album?.rect.intersection(whole))

        func step(_ what: String, frame: Int = 0, scale: Int = 2,
                  rects expected: [AudionFaceRect]? = nil, outline: Bool? = nil) throws {
            let scene = AudionFaceScene(face: face, host: host, interaction: interaction, frame: frame, scale: scale)
            let change = canvas.draw(scene)
            let full = try XCTUnwrap(AudionFaceRenderer.render(scene))
            XCTAssertEqual(Self.bytes(try XCTUnwrap(canvas.image)), Self.bytes(full), what)
            if let expected { XCTAssertEqual(change.rects, expected, what) }
            if let outline { XCTAssertEqual(change.outlineChanged, outline, what) }
        }

        try step("first draw", rects: [whole], outline: true)
        try step("nothing changed", rects: [])
        host.playState = .playing
        host.durationSeconds = 300
        host.trackIndex = 4
        host.title = "A title long enough to need cutting from the middle"
        host.artist = "An artist with a long name"
        try step("a track starts")
        try step("the marquee holds", frame: 40, rects: [])
        try step("the marquee moves only the album box", frame: 200, rects: [albumBox], outline: false)
        host.elapsedSeconds = 61
        try step("the clock ticks", frame: 200)
        interaction.hovered = .stop
        try step("hover", frame: 200)
        interaction.pressed = .stop
        try step("press", frame: 200)
        interaction = .init()
        host.streamPhase = .streaming
        for frame in [201, 202, 203, 204] { try step("the stream animation at \(frame)", frame: frame) }
        host.isWindowActive = false
        try step("the inactive mask", frame: 204, rects: [whole], outline: true)
        host.isWindowActive = true
        try step("the active mask", frame: 204, rects: [whole], outline: true)
        try step("a new scale", frame: 204, scale: 3, rects: [whole])
    }

    /// Smooth Pixel Art: the face draws at once, as authored, and again once its copies are ready,
    /// though the scene has not changed.
    func testASmoothFaceDrawsAgainWhenItsArtworkIsReady() async throws {
        let face = try await AudionFaceFuzzTests.everyElementFixture().load()
        let canvas = AudionFaceCanvas()
        let scene = AudionFaceScene(face: face, host: .init(), scale: 3, smooth: true)
        let landed = expectation(forNotification: PixelArtSmoothing.didMagnifyNotification, object: nil)
        XCTAssertEqual(canvas.draw(scene).rects.count, 1)
        let plain = try XCTUnwrap(AudionFaceRenderer.render(AudionFaceScene(face: face, host: .init(), scale: 3)))
        XCTAssertEqual(Self.bytes(try XCTUnwrap(canvas.image)), Self.bytes(plain), "as authored, not blurred")
        await fulfillment(of: [landed], timeout: 10)
        XCTAssertEqual(canvas.draw(scene).rects, [], "the ops are the same")
        canvas.invalidate()
        XCTAssertEqual(canvas.draw(scene).rects.count, 1)
        XCTAssertEqual(Self.bytes(try XCTUnwrap(canvas.image)),
                       Self.bytes(try XCTUnwrap(AudionFaceRenderer.render(scene))))
    }

    /// ⌥-drag scales the face, but an ⌥-press on a button is the button's.
    @MainActor func testAnOptionPressOnAButtonPressesIt() async throws {
        let face = try await AudionFaceFuzzTests.everyElementFixture().load()
        let size = NSSize(width: face.base.width, height: face.base.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = AudionFaceMainView(frame: NSRect(origin: .zero, size: size))
        window.contentView = view
        view.face = face
        var commands: [AudionFaceCommand] = []
        view.onCommand = { commands.append($0) }
        let rect = try XCTUnwrap(face.buttons[.play]?.rect)
        // The fixture's buttons overlap: the topmost there takes the press.
        let role = try XCTUnwrap(AudionFaceScene.button(atX: rect.x + rect.width / 2, y: rect.y + rect.height / 2,
                                                        face: face, host: view.host))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: rect.x + rect.width / 2, y: face.base.height - rect.y - rect.height / 2),
                modifierFlags: .option, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
        }
        XCTAssertEqual(commands, [.button(role)])
    }

    func testALineIsRasterizedOnce() async throws {
        let face = try await AudionFaceFuzzTests.everyElementFixture().load()
        let line = try XCTUnwrap(face.album)
        let first = AudionFaceText.image("text", line: line, scale: 2, reduceMotion: false)
        let again = AudionFaceText.image("text", line: line, scale: 2, reduceMotion: false)
        let other = AudionFaceText.image("text", line: line, scale: 3, reduceMotion: false)
        XCTAssertTrue(first === again)
        XCTAssertFalse(first === other)
    }

    /// Premultiplied RGBA, top row first.
    private static func bytes(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                      bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }
}
