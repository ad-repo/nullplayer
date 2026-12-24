import Foundation

/// Shuffle by Album: with Shuffle on, whole albums play in random order, each in its queue order.
///
/// An album is a run of neighbouring queue rows with the same album name. A run rather than every row
/// with that name, so a compilation stays whole and two albums called "Greatest Hits" stay apart unless
/// they are neighbours. A row without an album is a run of its own, as every row is in a plain shuffle.
extension AudioEngine {
    /// What Shuffle mixes: albums, or songs. It has no effect while `shuffleEnabled` is off.
    var shuffleByAlbum: Bool {
        get { UserDefaults.standard.bool(forKey: "shuffleByAlbum") }
        set {
            guard newValue != shuffleByAlbum else { return }
            UserDefaults.standard.set(newValue, forKey: "shuffleByAlbum")
            guard shuffleEnabled else { return }
            invalidateShufflePlaybackStateAfterPlaylistMutation()
            reconcileLocalSuccessorWithPlaybackOrder()
            notifyPlaybackOptionsChanged()
        }
    }

    /// The rows that shuffle moves together with the one at `index`: its album, or the row alone.
    func shuffleRun(around index: Int) -> Range<Int> {
        guard shuffleByAlbum else { return index..<(index + 1) }
        var start = index, end = index + 1
        while start > 0, isSameAlbum(start - 1, start) { start -= 1 }
        while end < playlist.count, isSameAlbum(end - 1, end) { end += 1 }
        return start..<end
    }

    /// `indices` cut into the runs that shuffle moves as one, the runs in random order.
    func shuffledRuns(of indices: [Int]) -> [[Int]] {
        guard shuffleByAlbum else { return indices.shuffled().map { [$0] } }
        var runs: [[Int]] = []
        for index in indices {
            if let previous = runs.last?.last, previous + 1 == index, isSameAlbum(previous, index) {
                runs[runs.count - 1].append(index)
            } else {
                runs.append([index])
            }
        }
        return runs.shuffled()
    }

    private func isSameAlbum(_ first: Int, _ second: Int) -> Bool {
        let (a, b) = (playlist[first], playlist[second])
        guard let album = a.album, !album.isEmpty else { return false }
        return album == b.album && a.plexServerId == b.plexServerId
    }
}
