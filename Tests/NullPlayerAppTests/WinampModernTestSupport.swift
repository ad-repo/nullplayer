import AppKit
import Foundation
import XCTest
import ZIPFoundation
@testable import NullPlayer

/// A host with nothing playing, for a test that needs a scene or a runtime and no audio.
final class WinampModernStubHost: WinampModernHost {
    var playbackState: PlaybackState = .stopped
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var volume: Double = 0.5
    var shuffleEnabled = false
    var repeatEnabled = false
    var trackTitle = ""
    var trackInfo = ""
    var spectrumLevels: [Float] = []
    /// The transport calls made, in order.
    var transport: [String] = []

    func play() { transport.append("play") }
    func pause() { transport.append("pause") }
    func stop() { transport.append("stop") }
    func previous() { transport.append("previous") }
    func next() { transport.append("next") }
    func seek(to seconds: TimeInterval) {}
    func openFiles() {}
    func beginVisualizationConsumption() {}
    func endVisualizationConsumption() {}
}

extension XCTestCase {
    /// A synthetic `.wal` holding `xml` as its `skin.xml`, plus `files` by archive path, loaded
    /// through the same loader the app uses. The archive and the loaded skin are torn down with the test.
    func makeWinampModernSkin(xml: String, files: [String: Data] = [:]) throws -> WinampModernLoadedSkin {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(type(of: self))-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        // A name of its own: what the host remembers about a skin is keyed on it.
        let url = directory.appendingPathComponent("\(type(of: self))-\(UUID().uuidString).wal")
        let archive = try Archive(url: url, accessMode: .create)
        for (path, payload) in [("skin.xml", Data(xml.utf8))] + files.sorted(by: { $0.key < $1.key }) {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(payload.count),
                                 compressionMethod: .none) { position, size in
                let start = Int(position)
                guard start < payload.count else { return Data() }
                return payload.subdata(in: start..<min(payload.count, start + size))
            }
        }
        let loaded = try WinampModernSkinLoader(engineStore: nil).load(from: url)
        addTeardownBlock { loaded.teardown() }
        return loaded
    }

    /// An opaque white PNG of `width`x`height` pixels, for a fixture bitmap the resource cache has to
    /// serve from a file. A `$solid` bitmap needs no file: the cache generates its pixels from its `color`.
    func whitePNG(width: Int, height: Int) throws -> Data {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let image = try pixels.withUnsafeMutableBytes { bytes -> CGImage in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
                                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            return try XCTUnwrap(context.makeImage())
        }
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }
}

extension WinampModernConfiguration {
    /// `WINAMP_MODERN_RENDER_CONFIG=<section>;<key>=<value>[|…]`, the render dump's and the sweep's.
    func seed(renderConfig spec: String) {
        for entry in spec.split(separator: "|") {
            let parts = entry.split(separator: ";", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let assignment = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
            guard assignment.count == 2 else { continue }
            setString(assignment[1], section: parts[0], key: assignment[0])
            print("CONFIG set [\(parts[0])] \(assignment[0]) = \(assignment[1])")
        }
    }
}
