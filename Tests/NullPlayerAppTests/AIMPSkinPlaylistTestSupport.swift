import CoreGraphics
import Foundation
@testable import NullPlayer

/// What the playlist focus and follow tests share: the probe's playlist played row by row, and a
/// playlist drawn at a number of rows.
extension AIMPSkinPlayerSnapshot {
    /// Plays the probe playlist's row `index`, an entry of its own (`entry(_:)`).
    mutating func play(_ index: Int) {
        playlistIndex = index
        playingEntry = Self.entry(index)
    }

    /// The ID of the probe playlist's entry `index`: one per row, the same each time.
    static func entry(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!
    }
}

extension AIMPSkinPlaylistViewport {
    /// A playlist of `rows` rows, ten points each, in as many points of room.
    static func rows(_ rows: Int) -> Self {
        .init(rows: rows, room: CGFloat(rows) * 10, metrics: .init(item: 10, header: 0))
    }
}
