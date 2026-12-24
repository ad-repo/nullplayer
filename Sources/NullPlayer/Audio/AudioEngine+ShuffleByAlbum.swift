import Foundation

/// Albums in the queue: Shuffle by Album, which plays whole albums in random order, each in its queue
/// order, and Next and Previous Album.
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
        shuffleByAlbum ? albumRun(around: index) : index..<(index + 1)
    }

    /// The album at `index`, or the row alone when it has none.
    private func albumRun(around index: Int) -> Range<Int> {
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

    /// Skips the rest of the current album: to the next in the queue, or a random one under Shuffle by
    /// Album. A shuffle of songs has no albums to skip, so there it is Next.
    func nextAlbum() {
        stepQueue("nextAlbum") {
            if let run = steppedRun { currentIndex = run.upperBound - 1 }
            return nextQueueIndex()
        }
    }

    /// To the current album's first song or, from there, the first song of the album played before it.
    func previousAlbum() {
        stepQueue("previousAlbum") {
            guard let run = steppedRun else { return previousQueueIndex() }
            if currentIndex == run.lowerBound {
                guard let last = previousQueueIndex() else { return nil }
                currentIndex = albumRun(around: last).lowerBound
            } else {
                currentIndex = run.lowerBound
            }
            alignShufflePlaybackPositionForSelectedTrack(currentIndex)
            return currentIndex
        }
    }

    /// The current album when play order keeps albums whole, else nil.
    private var steppedRun: Range<Int>? {
        guard playlist.indices.contains(currentIndex), !shuffleEnabled || shuffleByAlbum else { return nil }
        return albumRun(around: currentIndex)
    }

    private func isSameAlbum(_ first: Int, _ second: Int) -> Bool {
        let (a, b) = (playlist[first], playlist[second])
        guard let album = a.album, !album.isEmpty else { return false }
        return album == b.album && a.plexServerId == b.plexServerId
    }
}
