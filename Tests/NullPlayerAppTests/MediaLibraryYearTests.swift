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
        // A full v2.3 date is split into TYER (2018) and TDAT (day and month, "0403"); AVFoundation reports TDAT
        // as the creation date, which once read as the year 403, and a tag save then wrote 403 to the file.
        for (id3Version, date, year) in [("4", "2026", 2026), ("3", "2019", 2019), ("3", "2018-03-04", 2018)] {
            let file = folder.appendingPathComponent("v2.\(id3Version)-\(date).mp3")
            let made = try RipProcess.run(ffmpeg, ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "sine=d=1", "-c:a", "libmp3lame",
                                                   "-id3v2_version", id3Version, "-metadata", "date=\(date)", file.path])
            XCTAssertEqual(made.status, 0, made.stderr)
            // A re-read into a row that already holds another year (a file changed in another app) takes the file's.
            var track = LibraryTrack(url: file)
            track.year = 1900
            LibraryMetadataReader.parseMetadata(for: &track)
            XCTAssertEqual(track.year, year, "ID3v2.\(id3Version) \(date)")
        }
    }
}
