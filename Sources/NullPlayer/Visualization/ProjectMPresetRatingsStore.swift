import Foundation
import SQLite

/// SQLite-backed storage for projectM preset ratings and favorites.
/// Ratings are stored on a 0-5 scale (0 = unrated/cleared).
///
/// Reads never touch the disk, so the menu (star titles, favorites) and the rating keys never wait
/// on SQLite on the main thread: the database is opened and read into memory on the store's own
/// queue, and a write updates memory at once and the database on that queue, in order.
final class ProjectMPresetRatingsStore: @unchecked Sendable {  // `lock` guards the memory copy; `db` is the queue's
    static let shared = ProjectMPresetRatingsStore()

    private var db: Connection?
    private let queue = DispatchQueue(label: "NullPlayer.ProjectMPresetRatingsStore")
    private let lock = NSLock()

    /// Path → rating; 0 marks one cleared since launch, so the load cannot bring it back.
    private var ratingByPath: [String: Int] = [:]
    /// Path → favorite; false marks one removed since launch, for the same reason.
    private var favoriteByPath: [String: Bool] = [:]

    private let table = Table("projectm_preset_ratings")
    private let colPresetPath = Expression<String>("preset_path")
    private let colPresetName = Expression<String>("preset_name")
    private let colRating = Expression<Int>("rating")
    private let colUpdatedAt = Expression<Double>("updated_at")

    private let favoritesTable = Table("projectm_preset_favorites")
    private let colFavoritePresetPath = Expression<String>("preset_path")
    private let colFavoritePresetName = Expression<String>("preset_name")
    private let colFavoriteUpdatedAt = Expression<Double>("updated_at")

    /// `databaseURL` nil is the app's own file in Application Support; tests pass their own.
    init(databaseURL: URL? = nil) {
        queue.async { self.openAndLoad(databaseURL) }
    }

    /// Waits until every write so far has reached the database. Called at quit (the process exits
    /// right after, so queued writes would be lost) and by tests. It blocks the caller: never call it
    /// from a menu or render path.
    func flushPendingWrites() {
        queue.sync {}
    }

    // MARK: - Reads (memory only)

    func rating(forPresetPath path: String) -> Int {
        let normalized = normalizedPath(path)
        return lock.withLock { ratingByPath[normalized] ?? 0 }
    }

    func ratings(forPresetPaths presetPaths: [String]) -> [String: Int] {
        let paths = presetPaths.map(normalizedPath)
        return lock.withLock {
            var result: [String: Int] = [:]
            for path in paths {
                if let rating = ratingByPath[path], rating > 0 { result[path] = rating }
            }
            return result
        }
    }

    func isFavorite(forPresetPath path: String) -> Bool {
        let normalized = normalizedPath(path)
        return lock.withLock { favoriteByPath[normalized] == true }
    }

    func favoritePresetPaths(forPresetPaths presetPaths: [String]) -> Set<String> {
        let paths = presetPaths.map(normalizedPath)
        return lock.withLock { Set(paths.filter { favoriteByPath[$0] == true }) }
    }

    // MARK: - Writes (memory now, database on the queue)

    func setRating(_ rating: Int, forPresetPath path: String, presetName: String) {
        let normalized = normalizedPath(path)
        guard !normalized.isEmpty else { return }
        let clamped = clamp(rating)
        lock.withLock { ratingByPath[normalized] = clamped }

        queue.async { [self] in
            guard let db else { return }
            do {
                if clamped == 0 {
                    try db.run(table.filter(colPresetPath == normalized).delete())
                } else {
                    try db.run(table.insert(
                        or: .replace,
                        colPresetPath <- normalized,
                        colPresetName <- presetName,
                        colRating <- clamped,
                        colUpdatedAt <- Date().timeIntervalSince1970
                    ))
                }
            } catch {
                NSLog("ProjectMPresetRatingsStore: Failed to set rating for %@: %@", normalized, error.localizedDescription)
            }
        }
    }

    func setFavorite(_ favorite: Bool, forPresetPath path: String, presetName: String) {
        let normalized = normalizedPath(path)
        guard !normalized.isEmpty else { return }
        lock.withLock { favoriteByPath[normalized] = favorite }

        queue.async { [self] in
            guard let db else { return }
            do {
                if favorite {
                    try db.run(favoritesTable.insert(
                        or: .replace,
                        colFavoritePresetPath <- normalized,
                        colFavoritePresetName <- presetName,
                        colFavoriteUpdatedAt <- Date().timeIntervalSince1970
                    ))
                } else {
                    try db.run(favoritesTable.filter(colFavoritePresetPath == normalized).delete())
                }
            } catch {
                NSLog("ProjectMPresetRatingsStore: Failed to set favorite state for %@: %@", normalized, error.localizedDescription)
            }
        }
    }

    // MARK: - The database (the queue's)

    private func openAndLoad(_ databaseURL: URL?) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let url = databaseURL ?? Self.defaultDatabaseURL() else {
            NSLog("ProjectMPresetRatingsStore: Cannot locate Application Support directory")
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        var ratings: [String: Int] = [:]
        var favorites: [String: Bool] = [:]
        do {
            let connection = try Connection(url.path)
            try createTableIfNeeded(connection)
            db = connection
            for row in try connection.prepare(table.select(colPresetPath, colRating)) {
                ratings[row[colPresetPath]] = clamp(row[colRating])
            }
            for row in try connection.prepare(favoritesTable.select(colFavoritePresetPath)) {
                favorites[row[colFavoritePresetPath]] = true
            }
            NSLog("ProjectMPresetRatingsStore: Loaded %d ratings and %d favorites from %@",
                  ratings.count, favorites.count, url.path)
        } catch {
            NSLog("ProjectMPresetRatingsStore: Failed to open database: %@", error.localizedDescription)
        }
        lock.withLock {
            // A change made before the load finished wins over what was on disk.
            ratingByPath = ratings.merging(ratingByPath) { _, changed in changed }
            favoriteByPath = favorites.merging(favoriteByPath) { _, changed in changed }
        }
    }

    private static func defaultDatabaseURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NullPlayer/projectm_preset_ratings.db")
    }

    private func createTableIfNeeded(_ connection: Connection) throws {
        try connection.run(table.create(ifNotExists: true) { t in
            t.column(colPresetPath, primaryKey: true)
            t.column(colPresetName)
            t.column(colRating)
            t.column(colUpdatedAt)
        })
        try connection.run(favoritesTable.create(ifNotExists: true) { t in
            t.column(colFavoritePresetPath, primaryKey: true)
            t.column(colFavoritePresetName)
            t.column(colFavoriteUpdatedAt)
        })
        try connection.run(
            "CREATE INDEX IF NOT EXISTS idx_projectm_preset_ratings_updated_at ON projectm_preset_ratings (updated_at)"
        )
        try connection.run(
            "CREATE INDEX IF NOT EXISTS idx_projectm_preset_favorites_updated_at ON projectm_preset_favorites (updated_at)"
        )
    }

    private func clamp(_ rating: Int) -> Int {
        min(5, max(0, rating))
    }

    private func normalizedPath(_ path: String) -> String {
        (path as NSString).standardizingPath
    }
}
