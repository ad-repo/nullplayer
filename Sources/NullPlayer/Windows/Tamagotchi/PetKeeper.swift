import Foundation

/// Keeps the pet: its file and its meals, whether or not it is on screen. Main thread only.
///
/// It eats what the player plays second by second (`listen`). The play history gives it the rest: plays from before this
/// launch and videos, whole; of a track or a radio session it heard, only that it is finished.
final class PetKeeper {
    static let shared = PetKeeper()
    static let didChange = Notification.Name("PetDidChange")

    struct Tombstone: Codable, Equatable {
        let name: String
        let age: TimeInterval
        let secondsHeard: TimeInterval
        let topArtist: String?
        let died: Date
    }

    private struct Saved: Codable {
        var life: PetLife
        /// The last play the pet has had, and the last one before it was born.
        var lastPlay: Int64
        var bornAfterPlay: Int64
        var graveyard: [Tombstone]
    }

    private static let names = ["Riff", "Mochi", "Treble", "Pip", "Vinyl", "Bop", "Fermata", "Disco", "Waffle", "Opus", "Hum", "Echo"]
    private var saved: Saved?
    private var timer: Timer?
    /// Runs while the player does.
    private var listening: Timer?
    /// The player's position at the last look, and when that was.
    private var heard: (position: TimeInterval, at: Date)?
    /// Since when it hears the player: later tracks in the play history have been eaten already.
    private var hearsSince = Date.distantFuture
    /// Set when a file is there that can be neither read nor moved aside: nothing is written over it.
    private var blocked = false

    var life: PetLife? { saved?.life }
    /// The dead pet's stone, while the pet on show is dead.
    var tombstone: Tombstone? { saved?.life.stage() == .dead ? saved?.graveyard.last : nil }

    // MARK: - The clock

    #if DEBUG
    /// `-petSpeed 2000` runs the pet's clock that much faster, on a life and file of its own.
    private static let speed = UserDefaults.standard.double(forKey: "petSpeed")
    #else
    private static let speed = 0.0
    #endif
    private static let launched = Date()

    private static func petTime(_ date: Date) -> Date {
        speed > 0 ? launched.addingTimeInterval(date.timeIntervalSince(launched) * speed) : date
    }

    static var now: Date { petTime(Date()) }

    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(speed > 0 ? "NullPlayer/Pets/life-debug.json" : "NullPlayer/Pets/life.json")
    }

    // MARK: - Living

    /// Once, at launch. Without a pet yet there is nothing to do until one is asked for.
    func start() {
        guard saved == nil else { return }
        load()
        guard saved != nil else { return }
        keep()
    }

    /// The pet, from an egg if there is none.
    func ensurePet() {
        start()
        if saved == nil {
            newEgg()
            keep()
        }
        update()
    }

    private func keep() {
        NotificationCenter.default.addObserver(forName: MediaLibraryStore.playHistoryDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.update()
        }
        let timer = Timer(timeInterval: Self.speed > 0 ? 1 : 60, repeats: true) { [weak self] _ in
            self?.update()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update()
        hearsSince = Date()
        NotificationCenter.default.addObserver(forName: .audioPlaybackStateChanged, object: nil, queue: .main) { [weak self] _ in self?.followPlayer() }
        followPlayer()
    }

    // MARK: - Listening

    private var player: AudioEngine { WindowManager.shared.audioEngine }

    private func followPlayer() {
        let isPlaying = player.state == .playing
        guard isPlaying != (listening != nil) else { return }
        listening?.invalidate()
        listening = nil
        guard isPlaying else {
            listen()
            heard = nil
            save()
            return
        }
        heard = (player.currentTime, Date())
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.listen() }
        RunLoop.main.add(timer, forMode: .common)
        listening = timer
    }

    /// Eats the time since the last look, if the player got on with its track: a stalled stream feeds nobody.
    private func listen() {
        guard let last = heard, var next = saved, next.life.stage() != .dead else { return }
        let position = player.currentTime, now = Date()
        heard = (position, now)
        // A longer gap is the Mac asleep, not music.
        let span = min(2, now.timeIntervalSince(last.at))
        guard position != last.position, span > 0 else { return }
        let wasEgg = next.life.stage() == .egg
        // Without the history the meals behind the clock are unknown, so the clock waits (`update`). An egg owes no meals,
        // and an egg that hatches on a stale clock would be charged the whole gap as a hatched pet.
        let waits = Self.lastPlayID() == nil && !wasEgg
        next.life.listen(seconds: span, at: waits ? next.life.clock : Self.petTime(now))
        if next.life.stage() == .dead { bury(&next) }
        let hatched = wasEgg && next.life.stage() != .egg
        if hatched { NSLog("Tamagotchi: %@ hatched", next.life.name) }
        saved = next
        if hatched || next.life.stage() == .dead { save() } else { announce() }
    }

    func newEgg() {
        // Unknown, it is past every play until `eatPlays` learns better.
        let last = Self.lastPlayID() ?? .max
        let name = Self.names.filter { $0 != saved?.life.name }.randomElement() ?? Self.names[0]
        saved = Saved(life: PetLife(name: name, born: Self.now), lastPlay: last, bornAfterPlay: last, graveyard: saved?.graveyard ?? [])
        save()
    }

    func rename(_ name: String) {
        saved?.life.name = name
        save()
    }

    /// Whether the sitter can be turned on now: not while the history is unreadable (`setSitter`).
    var sitterCanStart: Bool { Self.lastPlayID() != nil }

    func setSitter(_ on: Bool) {
        let readable = sitterCanStart
        // Time waits for the history, so a sitter starts only while it is readable: the unknown time before it would be held with it.
        guard readable || !on else { return }
        update()
        // Unreadable, the held time is moved past here, uncharged, before the sitter lets go.
        if !readable, saved?.life.hasSitter == true { saved?.life.advance(to: Self.now) }
        saved?.life.hasSitter = on
        save()
    }

    /// Eats what has been played since, in order, then lives up to now.
    private func update() {
        guard var next = saved, next.life.stage() != .dead else { return }
        let before = next
        // Without the history, the meals behind the clock are unknown: starving on that guess would be final, so time waits.
        guard let newest = Self.lastPlayID() else { return }
        eatPlays(newest: newest, &next)
        next.life.advance(to: Self.now)
        if next.life.stage() == .dead { bury(&next) }
        saved = next
        // Time alone needs no writing down: the next launch lives through it again. What it hears does.
        if listening != nil || next.lastPlay != before.lastPlay || next.life.stage() != before.life.stage() { save() } else { announce() }
    }

    private func eatPlays(newest: Int64, _ next: inout Saved) {
        // A play history started over counts from 1 again: waiting for the old number would starve the pet.
        next.lastPlay = min(next.lastPlay, newest)
        next.bornAfterPlay = min(next.bornAfterPlay, next.lastPlay)
        for play in Self.plays(after: next.lastPlay) {
            if play.isAudio, play.playedAt >= hearsSince {
                next.life.finishMeal()
            } else {
                next.life.eat(seconds: play.durationListened, at: Self.petTime(play.playedAt))
            }
            next.lastPlay = play.id
        }
    }

    /// Writes the stone of a pet that has just died: the graveyard, and the log.
    private func bury(_ next: inout Saved) {
        next.graveyard.append(Tombstone(name: next.life.name, age: next.life.age, secondsHeard: next.life.secondsHeard,
                                        topArtist: Self.topArtist(after: next.bornAfterPlay, through: next.lastPlay), died: Self.now))
        NSLog("Tamagotchi: %@ died", next.life.name)
    }

    private func announce() { NotificationCenter.default.post(name: Self.didChange, object: nil) }

    // MARK: - The file

    private func load() {
        do {
            saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: Self.file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return
        } catch {
            NSLog("Tamagotchi: the pet's file could not be read: %@", error.localizedDescription)
            // Kept, not written over: it is somebody's pet.
            let aside = Self.file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            do {
                try FileManager.default.moveItem(at: Self.file, to: aside)
            } catch {
                blocked = true
                NSLog("Tamagotchi: nor could it be moved aside, so the new pet is not saved: %@", error.localizedDescription)
            }
        }
    }

    private func save() {
        defer { announce() }
        guard !blocked else { return }
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: Self.file, options: .atomic)
        } catch {
            NSLog("Tamagotchi: the pet could not be saved: %@", error.localizedDescription)
        }
    }

    // MARK: - The play history

    /// The store's answer, or `fallback` with a line in the log when it cannot be read.
    private static func history<T>(_ fallback: T, _ read: (PlayHistoryStore) throws -> T) -> T {
        do {
            return try read(PlayHistoryStore())
        } catch {
            NSLog("Tamagotchi: the play history could not be read: %@", error.localizedDescription)
            return fallback
        }
    }

    /// Nil when it cannot be read, which is not an empty history: taken for one, the pet would later eat all of it.
    private static func lastPlayID() -> Int64? {
        history(nil) { try $0.lastEventID() }
    }

    private static func plays(after id: Int64) -> [PlayEventMeal] {
        history([]) { try $0.events(after: id) }
    }

    // ponytail: a GROUP BY over the pet's whole life, read once at death. Ceiling: a very long history makes that one read slow; cap the id range then.
    private static func topArtist(after first: Int64, through last: Int64) -> String? {
        history(nil) { try $0.topArtist(after: first, through: last) }
    }
}

private extension PlayEventMeal {
    var isAudio: Bool { ["music", "radio"].contains(contentType) }
}
