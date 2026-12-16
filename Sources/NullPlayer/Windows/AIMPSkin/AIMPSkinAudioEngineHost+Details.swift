import AppKit

/// What only the library and the file system know of the playing track, looked up once per track, off main.
extension AIMPSkinAudioEngineHost {
    /// The playing track as the library and the file system know it.
    struct Details {
        var year = 0
        var size: Int64 = 0
        var rating: Int?
        var playCount: Int?
        var lastPlayed: Date?
        var trackNumber = 0
        var discNumber = 0
        var created: Date?
        var modified: Date?
        /// The file's own tags no `Track` carries (`%Composer`, `%Comment`, `%BPM`, `%Publisher`).
        var tags = AIMPSkinPlayerSnapshot.Tags()
        /// Whether the library knew the track; a file it did not is looked up again after a scan.
        var inLibrary = false
    }

    /// The playing track's library details are looked up again, after its rating changed.
    func reloadPlayingDetails() {
        detailsTrack = nil
        playbackDidChange()
    }

    /// A library lookup for the playing track that found nothing is made again (`playbackDidChange`).
    func retryMissingDetails() {
        guard details?.inLibrary != true, detailsTrack != nil else { return }
        detailsTrack = nil
        playbackDidChange()
    }

    /// A file's composer, comment, BPM and publisher, in the library scan's one read of its tags.
    /// Reads the file: off main.
    nonisolated static func tags(of url: URL) -> AIMPSkinPlayerSnapshot.Tags {
        var read = LibraryTrack(url: url)
        LibraryMetadataReader.parseMetadata(for: &read)
        return .init(composer: read.composer ?? "", comment: read.comment ?? "", bpm: read.bpm ?? 0, publisher: read.publisher ?? "")
    }
}
