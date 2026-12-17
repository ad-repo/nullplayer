import XCTest
@testable import NullPlayer

/// An MP3's year reaches the library from either ID3 date frame, neither of which AVFoundation maps
/// to a common key: v2.4's `TDRC` (what ffmpeg writes) and v2.3's `TYER` (M124).
final class MediaLibraryYearTests: XCTestCase {
    func testYearFromEitherID3DateFrame() throws {
        guard let ffmpeg = StreamRipper.resolveTool("ffmpeg") else { throw XCTSkip("ffmpeg not installed") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MediaLibraryYearTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (id3Version, year) in [("4", 2026), ("3", 2019)] {
            let file = folder.appendingPathComponent("v2.\(id3Version).mp3")
            let made = try RipProcess.run(ffmpeg, ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "sine=d=1", "-c:a", "libmp3lame",
                                                   "-id3v2_version", id3Version, "-metadata", "date=\(year)", file.path])
            XCTAssertEqual(made.status, 0, made.stderr)
            var track = LibraryTrack(url: file)
            LibraryMetadataReader.parseMetadata(for: &track)
            XCTAssertEqual(track.year, year, "ID3v2.\(id3Version)")
        }
    }
}
