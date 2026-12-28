import Foundation
import SQLite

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
        guard let last = heard, var life = saved?.life, life.stage() != .dead else { return }
        let position = player.currentTime, now = Date()
        heard = (position, now)
        // A longer gap is the Mac asleep, not music.
        let span = min(2, now.timeIntervalSince(last.at))
        guard position != last.position, span > 0 else { return }
        let wasEgg = life.stage() == .egg
        life.listen(seconds: span, at: Self.petTime(now))
        saved?.life = life
        if wasEgg, life.stage() != .egg {
            NSLog("Tamagotchi: %@ hatched", life.name)
            save()
        } else {
            announce()
        }
    }

    func newEgg() {
        let last = Self.lastPlayID()
        let name = Self.names.filter { $0 != saved?.life.name }.randomElement() ?? Self.names[0]
        saved = Saved(life: PetLife(name: name, born: Self.now), lastPlay: last, bornAfterPlay: last, graveyard: saved?.graveyard ?? [])
        save()
    }

    func rename(_ name: String) {
        saved?.life.name = name
        save()
    }

    func setSitter(_ on: Bool) {
        update()
        saved?.life.hasSitter = on
        save()
    }

    /// Eats what has been played since, in order, then lives up to now.
    private func update() {
        guard var next = saved, next.life.stage() != .dead else { return }
        let before = next
        // A play history started over counts from 1 again: waiting for the old number would starve the pet.
        next.lastPlay = min(next.lastPlay, Self.lastPlayID())
        next.bornAfterPlay = min(next.bornAfterPlay, next.lastPlay)
        for play in Self.plays(after: next.lastPlay) {
            if play.isAudio, play.at >= hearsSince { next.life.finishMeal() } else { next.life.eat(seconds: play.seconds, at: Self.petTime(play.at)) }
            next.lastPlay = play.id
        }
        next.life.advance(to: Self.now)
        if next.life.stage() == .dead {
            next.graveyard.append(Tombstone(name: next.life.name, age: next.life.age, secondsHeard: next.life.secondsHeard,
                                            topArtist: Self.topArtist(after: next.bornAfterPlay, through: next.lastPlay), died: Self.now))
            NSLog("Tamagotchi: %@ died", next.life.name)
        }
        saved = next
        // Time alone needs no writing down: the next launch lives through it again. What it hears does.
        if listening != nil || next.lastPlay != before.lastPlay || next.life.stage() != before.life.stage() { save() } else { announce() }
    }

    private func announce() { NotificationCenter.default.post(name: Self.didChange, object: nil) }

    // MARK: - The file

    private func load() {
        guard let data = try? Data(contentsOf: Self.file) else { return }
        do {
            saved = try JSONDecoder().decode(Saved.self, from: data)
        } catch {
            // Kept, not written over: it is somebody's pet.
            let aside = Self.file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: Self.file, to: aside)
            NSLog("Tamagotchi: the pet's file could not be read (%@); moved aside", error.localizedDescription)
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: Self.file, options: .atomic)
        } catch {
            NSLog("Tamagotchi: the pet could not be saved: %@", error.localizedDescription)
        }
        announce()
    }

    // MARK: - The play history

    private struct Play { let id: Int64, at: Date, seconds: TimeInterval, isAudio: Bool }

    private static func query(_ sql: String, _ bindings: [Binding?] = []) -> [Statement.Element] {
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        do {
            return try db.prepare(sql, bindings).map { $0 }
        } catch {
            NSLog("Tamagotchi: the play history could not be read: %@", error.localizedDescription)
            return []
        }
    }

    private static func lastPlayID() -> Int64 {
        query("SELECT max(id) FROM play_events").first?[0] as? Int64 ?? 0
    }

    private static func plays(after id: Int64) -> [Play] {
        query("SELECT id, played_at, duration_listened, content_type FROM play_events WHERE id > ? AND skipped = 0 ORDER BY id", [id]).compactMap { row in
            guard let id = row[0] as? Int64, let at = row[1] as? Double else { return nil }
            return Play(id: id, at: Date(timeIntervalSince1970: at), seconds: row[2] as? Double ?? 0,
                        isAudio: ["music", "radio"].contains(row[3] as? String ?? "music"))
        }
    }

    private static func topArtist(after first: Int64, through last: Int64) -> String? {
        query("""
            SELECT event_artist FROM play_events WHERE id > ? AND id <= ? AND trim(coalesce(event_artist, '')) != ''
            GROUP BY event_artist ORDER BY count(*) DESC, max(id) DESC LIMIT 1
            """, [first, last]).first?[0] as? String
    }
}
