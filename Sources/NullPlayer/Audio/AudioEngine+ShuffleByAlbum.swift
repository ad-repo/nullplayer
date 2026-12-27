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

    /// Whether albums are being shuffled now. Turning it on turns Shuffle on too; turning it off leaves a
    /// shuffle of songs.
    var isShufflingAlbums: Bool {
        get { shuffleEnabled && shuffleByAlbum }
        set {
            shuffleByAlbum = newValue
            if newValue && !shuffleEnabled { shuffleEnabled = true }
        }
    }

    /// Shuffle's two settings as one choice.
    enum ShuffleMode: String, Codable { case off, songs, albums }

    /// Setting the mode it already has keeps the order drawn, and a change draws one order, not two.
    var shuffleMode: ShuffleMode {
        get { !shuffleEnabled ? .off : shuffleByAlbum ? .albums : .songs }
        set {
            // First, while Shuffle may still be off: switching it on draws the order at once.
            if newValue != .off { shuffleByAlbum = newValue == .albums }
            if shuffleEnabled != (newValue != .off) { shuffleEnabled.toggle() }
        }
    }

    /// The rows that shuffle moves together with the one at `index`: its album, or the row alone.
    func shuffleRun(around index: Int) -> Range<Int> {
        var start = index, end = index + 1
        guard shuffleByAlbum else { return start..<end }
        while start > 0, albumContinues(from: start - 1, to: start) { start -= 1 }
        while end < playlist.count, albumContinues(from: end - 1, to: end) { end += 1 }
        return start..<end
    }

    /// `indices` cut into the runs that shuffle moves as one, the runs in random order.
    func shuffledRuns(of indices: [Int]) -> [[Int]] {
        guard shuffleByAlbum else { return indices.shuffled().map { [$0] } }
        var runs: [[Int]] = []
        for index in indices {
            if let previous = runs.last?.last, albumContinues(from: previous, to: index) {
                runs[runs.count - 1].append(index)
            } else {
                runs.append([index])
            }
        }
        return runs.shuffled()
    }

    /// A shuffle order carried through a move of rows, each album whole again and in queue order where
    /// its first row came up. A shuffle of songs has nothing to put back.
    func keepingAlbumsWhole(_ order: [Int]) -> [Int] {
        guard shuffleByAlbum else { return order }
        var placed = Set<Int>()
        return order.flatMap { index -> [Int] in
            guard !placed.contains(index) else { return [] }
            let run = shuffleRun(around: index)
            placed.formUnion(run)
            return Array(run)
        }
    }

    /// Skips the rest of the current album: to the next in the queue, or a random one under Shuffle by
    /// Album. A shuffle of songs has no albums to skip, so there it is Next.
    func nextAlbum() {
        stepQueue("nextAlbum", forward: true) { nextQueueIndex(from: playedAlbum(around: currentIndex).last) }
    }

    /// To the current album's first song or, from there, the first song of the album played before it.
    func previousAlbum() {
        stepQueue("previousAlbum", forward: false, passingOverForward: true) {
            let first = playedAlbum(around: currentIndex).first
            guard first == currentIndex else { return first }
            return previousQueueIndex(from: first).map { playedAlbum(around: $0).first }
        }
    }

    /// The first and last row of the album at `index` as play order has it, which is what an album skip
    /// steps over: Play Now can split an album of the queue in two. The row alone in a shuffle of songs.
    private func playedAlbum(around index: Int) -> (first: Int, last: Int) {
        let order = playOrder
        guard !shuffleEnabled || shuffleByAlbum, let position = order.firstIndex(of: index) else { return (index, index) }
        var first = position, last = position
        while first > 0, albumContinues(from: order[first - 1], to: order[first]) { first -= 1 }
        while last + 1 < order.count, albumContinues(from: order[last], to: order[last + 1]) { last += 1 }
        return (order[first], order[last])
    }

    /// Whether `next` is the row after `index` and of the same album: its name, from the same server.
    private func albumContinues(from index: Int, to next: Int) -> Bool {
        guard index + 1 == next, let album = playlist[index].album, !album.isEmpty else { return false }
        let (a, b) = (playlist[index], playlist[next])
        return album == b.album && a.plexServerId == b.plexServerId && a.subsonicServerId == b.subsonicServerId
            && a.jellyfinServerId == b.jellyfinServerId && a.embyServerId == b.embyServerId
    }
}
