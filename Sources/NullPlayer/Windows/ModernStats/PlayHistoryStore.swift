import Foundation
import SQLite

// MARK: - Content Type Helper

enum PlayHistoryContentType: String, CaseIterable {
    case music
    case movie
    case tv
    case radio
    case video

    var displayName: String {
        switch self {
        case .music: return "Music"
        case .movie: return "Movies"
        case .tv:    return "TV Shows"
        case .radio: return "Radio"
        case .video: return "Video"
        }
    }

    static func displayName(for rawValue: String) -> String {
        PlayHistoryContentType(rawValue: rawValue)?.displayName ?? rawValue.capitalized
    }
}

// MARK: - Result Types

struct TopDimensionRow: Identifiable, Sendable {
    let id: String
    let displayName: String
    let playCount: Int
    let totalMinutes: Double
}

struct TimeSeriesRow: Identifiable, Sendable {
    let id: String
    let bucket: String
    let date: Date
    let source: String
    let playCount: Int
    let totalMinutes: Double

    var sourceDisplayName: String {
        PlayHistorySource.displayName(for: source)
    }
}

struct RecentEventRow: Identifiable, Sendable {
    let id: Int64
    let title: String
    let artist: String
    let album: String
    let genre: String
    let source: String
    let playedAt: Date
    let durationListened: Double
    let skipped: Bool

    var sourceDisplayName: String {
        PlayHistorySource.displayName(for: source)
    }
}

/// A lossless representation of an event for a full-history export. Unlike the
/// table rows, these values are read directly from `play_events` so the CSV
/// remains useful even if the related library track has since been removed.
struct PlayHistoryExportRow: Sendable {
    let id: Int64
    let trackID: String
    let trackURL: String
    let title: String
    let artist: String
    let album: String
    let genre: String
    let playedAt: Date
    let durationListened: Double
    let source: String
    let skipped: Bool
    let contentType: String
    let outputDevice: String
}

struct ArtistTrackRow: Identifiable, Sendable {
    let id: String
    let title: String
    let album: String
    let playCount: Int
    let totalSeconds: Double
    let lastPlayedAt: Date
}

struct PlayTimeSummaryRow: Identifiable, Sendable {
    let id: String
    let title: String
    let durationListened: Double
}

struct DailyActivityRow: Identifiable, Sendable, Equatable {
    let id: String       // "yyyy-MM-dd"
    let date: Date       // start of the calendar day
    let plays: Int
    let minutes: Double
}

struct ContributionHeatmapDateWindow: Equatable, Sendable {
    let start: Date
    let end: Date
    let today: Date

    static func containing(
        _ referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> ContributionHeatmapDateWindow {
        let today = calendar.startOfDay(for: referenceDate)
        let daysSinceSunday = calendar.component(.weekday, from: today) - 1
        let currentWeekSunday = calendar.date(
            byAdding: .day,
            value: -daysSinceSunday,
            to: today
        ) ?? today
        let startSunday = calendar.date(
            byAdding: .weekOfYear,
            value: -52,
            to: currentWeekSunday
        ) ?? currentWeekSunday
        return ContributionHeatmapDateWindow(
            start: startSunday,
            end: referenceDate,
            today: today
        )
    }
}

/// A play as the Tamagotchi's meals read it from `play_events`.
struct PlayEventMeal: Sendable {
    let id: Int64
    let playedAt: Date
    let durationListened: Double
    let contentType: String
}

// MARK: - Store

final class PlayHistoryStore: Sendable {

    private let historyFromClause = """
        FROM play_events pe
        LEFT JOIN library_tracks lt ON pe.track_url = lt.url
        """

    private var resolvedArtistExpression: String {
        """
        CASE
            WHEN lower(trim(coalesce(lt.album_artist, ''))) = 'various artists'
                 AND nullif(trim(coalesce(lt.artist, '')), '') IS NOT NULL
            THEN lt.artist
            ELSE coalesce(nullif(trim(pe.event_artist), ''), nullif(trim(lt.artist), ''), 'Unknown')
        END
        """
    }

    private var resolvedTVShowExpression: String {
        """
        COALESCE(
            NULLIF(trim(pe.event_artist), ''),
            NULLIF(trim(
                CASE
                    WHEN instr(pe.event_title, ' - S') > 0
                    THEN substr(pe.event_title, 1, instr(pe.event_title, ' - S') - 1)
                    ELSE pe.event_title
                END
            ), ''),
            'Unknown'
        )
        """
    }

    func fetchTopArtists(filter: StatsFilterState, limit: Int = 250) throws -> [TopDimensionRow] {
        var (whereStr, params) = whereClause(for: filter)
        addCondition("COALESCE(pe.content_type, 'music') = 'music'", to: &whereStr)
        return try fetchTopRows(expression: resolvedArtistExpression, whereStr: whereStr, params: params, limit: limit)
    }

    func fetchGenreArtists(filter: StatsFilterState) throws -> [TopDimensionRow] {
        guard filter.selectedGenre != nil else { return [] }
        var (whereStr, params) = whereClause(for: filter)
        addCondition("COALESCE(pe.content_type, 'music') = 'music'", to: &whereStr)
        return try fetchTopRows(expression: resolvedArtistExpression, whereStr: whereStr, params: params, limit: 250)
    }

    func fetchTopMovies(filter: StatsFilterState) throws -> [TopDimensionRow] {
        var (whereStr, params) = whereClause(for: filter)
        addCondition("COALESCE(pe.content_type, 'music') = 'movie'", to: &whereStr)
        return try fetchTopRows(
            expression: "COALESCE(NULLIF(trim(pe.event_title), ''), 'Unknown')",
            whereStr: whereStr,
            params: params,
            limit: 25
        )
    }

    func fetchTopTVShows(filter: StatsFilterState) throws -> [TopDimensionRow] {
        var (whereStr, params) = whereClause(for: filter)
        addCondition("COALESCE(pe.content_type, 'music') = 'tv'", to: &whereStr)
        return try fetchTopRows(expression: resolvedTVShowExpression, whereStr: whereStr, params: params, limit: 25)
    }

    func fetchTopDimension(dimension: StatsDimension, filter: StatsFilterState) throws -> [TopDimensionRow] {
        let dimensionExpr: String
        switch dimension {
        case .artist:
            dimensionExpr = resolvedArtistExpression
        case .album:
            dimensionExpr = "COALESCE(NULLIF(trim(pe.event_album), ''), 'Unknown')"
        case .genre:
            dimensionExpr = "COALESCE(NULLIF(trim(pe.event_genre), ''), 'Unknown')"
        case .source:
            dimensionExpr = "pe.source"
        case .outputDevice:
            dimensionExpr = "COALESCE(NULLIF(trim(pe.output_device), ''), 'Unknown')"
        }
        let limit = dimension == .artist ? 250 : 25
        var (whereStr, params) = whereClause(for: filter)
        switch dimension {
        case .source, .album, .genre, .artist:
            addCondition("COALESCE(pe.content_type, 'music') <> 'radio'", to: &whereStr)
        case .outputDevice:
            break
        }
        if dimension == .outputDevice {
            addCondition("NULLIF(trim(pe.output_device), '') IS NOT NULL", to: &whereStr)
        }
        let sql = """
            SELECT \(dimensionExpr), COUNT(*), COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(whereStr)
            GROUP BY 1
            ORDER BY 2 DESC
            LIMIT \(limit)
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        return stmt.map { row in
            let name = row[0] as? String ?? "Unknown"
            let count = Int(row[1] as? Int64 ?? 0)
            let mins = row[2] as? Double ?? 0
            let displayName = dimension == .source ? PlayHistorySource.displayName(for: name) : name
            return TopDimensionRow(id: name, displayName: displayName, playCount: count, totalMinutes: mins)
        }
    }

    private func fetchTopRows(expression: String, whereStr: String, params: [Binding?], limit: Int) throws -> [TopDimensionRow] {
        let sql = """
            SELECT \(expression), COUNT(*), COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(whereStr)
            GROUP BY 1
            ORDER BY 2 DESC
            LIMIT \(limit)
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        return stmt.map { row in
            let name = row[0] as? String ?? "Unknown"
            let count = Int(row[1] as? Int64 ?? 0)
            let mins = row[2] as? Double ?? 0
            return TopDimensionRow(id: name, displayName: name, playCount: count, totalMinutes: mins)
        }
    }

    func fetchTopRadioStations(filter: StatsFilterState) throws -> [TopDimensionRow] {
        var (whereStr, params) = whereClause(forRadio: filter)
        addCondition("COALESCE(pe.content_type, 'music') = 'radio'", to: &whereStr)

        let groupExpr = "COALESCE(NULLIF(pe.track_url, ''), pe.event_title)"
        let displayExpr = "COALESCE(NULLIF(trim(pe.event_title), ''), 'Unknown Station')"
        let sql = """
            SELECT \(groupExpr) AS gk,
                   MAX(\(displayExpr)) AS name,
                   COUNT(*),
                   COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(whereStr)
            GROUP BY gk
            ORDER BY 3 DESC
            LIMIT 50
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        return stmt.map { row in
            let key = row[0] as? String ?? "Unknown Station"
            let name = row[1] as? String ?? "Unknown Station"
            let count = Int(row[2] as? Int64 ?? 0)
            let mins = row[3] as? Double ?? 0
            return TopDimensionRow(id: key, displayName: name, playCount: count, totalMinutes: mins)
        }
    }

    func fetchRadioListenSeconds(filter: StatsFilterState) throws -> Double {
        var (whereStr, params) = whereClause(forRadio: filter)
        addCondition("COALESCE(pe.content_type, 'music') = 'radio'", to: &whereStr)

        let sql = """
            SELECT COALESCE(SUM(pe.duration_listened), 0.0)
            \(historyFromClause)
            \(whereStr)
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return 0 }
        let stmt = try db.prepare(sql, params)
        return stmt.makeIterator().next()?[0] as? Double ?? 0
    }

    func fetchTimeSeries(filter: StatsFilterState, granularity: StatsGranularity) throws -> [TimeSeriesRow] {
        // Use bucket-start timestamps to avoid week-boundary mismatches between SQLite strftime and DateFormatter
        let bucketExpr: String
        switch granularity {
        case .day:
            // Start of day in local time, returned as unix epoch
            bucketExpr = "strftime('%s', strftime('%Y-%m-%d', played_at, 'unixepoch', 'localtime'), 'utc')"
        case .week:
            // Start of ISO week (Monday) in local time
            bucketExpr = "strftime('%s', date(played_at, 'unixepoch', 'localtime', 'weekday 0', '-6 days'), 'utc')"
        case .month:
            // Start of month in local time
            bucketExpr = "strftime('%s', strftime('%Y-%m-01', played_at, 'unixepoch', 'localtime'), 'utc')"
        }
        let (whereStr, params) = whereClause(for: filter)
        let sql = """
            SELECT \(bucketExpr),
                   pe.source,
                   COUNT(*),
                   COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(whereStr)
            GROUP BY 1, 2
            ORDER BY 1 ASC, 2 ASC
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        let labelFormatter = DateFormatter()
        labelFormatter.locale = Locale(identifier: "en_US_POSIX")
        switch granularity {
        case .day:   labelFormatter.dateFormat = "yyyy-MM-dd"
        case .week:  labelFormatter.dateFormat = "yyyy-MM-dd"
        case .month: labelFormatter.dateFormat = "yyyy-MM"
        }
        return stmt.compactMap { row in
            guard let tsStr = row[0] as? String,
                  let ts = Double(tsStr) else { return nil }
            let date = Date(timeIntervalSince1970: ts)
            let bucket = labelFormatter.string(from: date)
            let source = row[1] as? String ?? PlayHistorySource.local.rawValue
            let count = Int(row[2] as? Int64 ?? 0)
            let mins = row[3] as? Double ?? 0
            return TimeSeriesRow(
                id: "\(bucket)-\(source)",
                bucket: bucket,
                date: date,
                source: source,
                playCount: count,
                totalMinutes: mins
            )
        }
    }

    /// Daily play activity over the trailing year, for the GitHub-style contribution heatmap.
    /// Always covers the heatmap's Sunday-aligned 53-week grid (regardless of the visible
    /// time-range filter) while still honoring the active source / content-type / excludeSkipped
    /// filters. Grouped by calendar day.
    func fetchDailyActivity(filter: StatsFilterState) throws -> [DailyActivityRow] {
        var yearFilter = filter
        let dateWindow = ContributionHeatmapDateWindow.containing()
        yearFilter.timeRange = .custom(dateWindow.start, dateWindow.end)
        let (whereStr, params) = whereClause(for: yearFilter)
        // Start of day in local time, returned as unix epoch — same expression fetchTimeSeries uses.
        let bucketExpr = "strftime('%s', strftime('%Y-%m-%d', played_at, 'unixepoch', 'localtime'), 'utc')"
        let sql = """
            SELECT \(bucketExpr),
                   COUNT(*),
                   COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(whereStr)
            GROUP BY 1
            ORDER BY 1 ASC
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        let labelFormatter = DateFormatter()
        labelFormatter.locale = Locale(identifier: "en_US_POSIX")
        labelFormatter.dateFormat = "yyyy-MM-dd"
        return stmt.compactMap { row in
            guard let tsStr = row[0] as? String,
                  let ts = Double(tsStr) else { return nil }
            let date = Date(timeIntervalSince1970: ts)
            let bucket = labelFormatter.string(from: date)
            let count = Int(row[1] as? Int64 ?? 0)
            let mins = row[2] as? Double ?? 0
            return DailyActivityRow(id: bucket, date: date, plays: count, minutes: mins)
        }
    }

    func fetchGenreBreakdown(filter: StatsFilterState) throws -> [TopDimensionRow] {
        var (whereStr, params) = whereClause(for: filter)
        addCondition("COALESCE(pe.content_type, 'music') <> 'radio'", to: &whereStr)
        let sql = """
            SELECT COALESCE(NULLIF(trim(pe.event_genre), ''), 'Unknown'), COUNT(*), COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(whereStr)
            GROUP BY 1
            ORDER BY 2 DESC
            LIMIT 15
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        var rows = stmt.map { row in
            let name = row[0] as? String ?? "Unknown"
            let count = Int(row[1] as? Int64 ?? 0)
            let mins = row[2] as? Double ?? 0
            return TopDimensionRow(id: name, displayName: name, playCount: count, totalMinutes: mins)
        }
        if !rows.contains(where: { $0.id == "Unknown" }),
           let unknownRow = try fetchUnknownGenreRow(whereStr: whereStr, params: params) {
            rows.append(unknownRow)
        }
        return rows
    }

    private func fetchUnknownGenreRow(whereStr: String, params: [Binding?]) throws -> TopDimensionRow? {
        var unknownWhereStr = whereStr
        addCondition("(pe.event_genre IS NULL OR trim(pe.event_genre) = '')", to: &unknownWhereStr)
        let sql = """
            SELECT COUNT(*), COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(unknownWhereStr)
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return nil }
        let stmt = try db.prepare(sql, params)
        guard let row = stmt.makeIterator().next() else { return nil }
        let count = Int(row[0] as? Int64 ?? 0)
        guard count > 0 else { return nil }
        let mins = row[1] as? Double ?? 0
        return TopDimensionRow(id: "Unknown", displayName: "Unknown", playCount: count, totalMinutes: mins)
    }

    func fetchContentTypeBreakdown(filter: StatsFilterState) throws -> [TopDimensionRow] {
        let (whereStr, params) = whereClause(for: filter)
        let sql = """
            SELECT COALESCE(pe.content_type, 'music'), COUNT(*), COALESCE(SUM(pe.duration_listened), 0.0) / 60.0
            \(historyFromClause)
            \(whereStr)
            GROUP BY 1
            ORDER BY 2 DESC
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        return stmt.map { row in
            let raw = row[0] as? String ?? "music"
            let count = Int(row[1] as? Int64 ?? 0)
            let mins = row[2] as? Double ?? 0
            return TopDimensionRow(id: raw, displayName: PlayHistoryContentType.displayName(for: raw), playCount: count, totalMinutes: mins)
        }
    }

    func fetchRecentEvents(filter: StatsFilterState) throws -> [RecentEventRow] {
        let (whereStr, params) = whereClause(for: filter)
        let sql = """
            SELECT pe.id,
                   pe.event_title,
                   \(resolvedArtistExpression) AS resolved_artist,
                   pe.event_album,
                   pe.event_genre,
                   pe.source,
                   pe.played_at,
                   pe.duration_listened,
                   pe.skipped
            \(historyFromClause)
            \(whereStr)
            ORDER BY pe.played_at DESC
            LIMIT 200
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        return stmt.compactMap { row in
            guard let id = row[0] as? Int64 else { return nil }
            let title  = row[1] as? String ?? ""
            let artist = row[2] as? String ?? ""
            let album  = row[3] as? String ?? ""
            let genre  = row[4] as? String ?? ""
            let source = row[5] as? String ?? ""
            let ts     = row[6] as? Double ?? 0
            let dur    = row[7] as? Double ?? 0
            let skip   = (row[8] as? Int64 ?? 0) != 0
            return RecentEventRow(id: id, title: title, artist: artist, album: album,
                                  genre: genre, source: source,
                                  playedAt: Date(timeIntervalSince1970: ts),
                                  durationListened: dur, skipped: skip)
        }
    }

    /// Fetch every persisted event for CSV export. This deliberately does not
    /// use the display filter, 30-day default, or the History table's 200-row
    /// limit: an export is a record of the complete local play history.
    func fetchAllEventsForExport() throws -> [PlayHistoryExportRow] {
        let sql = """
            SELECT id, track_id, track_url, event_title, event_artist, event_album,
                   event_genre, played_at, duration_listened, source, skipped,
                   content_type, output_device
            FROM play_events
            ORDER BY played_at DESC, id DESC
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql)
        return stmt.compactMap { row in
            guard let id = row[0] as? Int64 else { return nil }
            let timestamp = row[7] as? Double ?? 0
            return PlayHistoryExportRow(
                id: id,
                trackID: row[1] as? String ?? "",
                trackURL: row[2] as? String ?? "",
                title: row[3] as? String ?? "",
                artist: row[4] as? String ?? "",
                album: row[5] as? String ?? "",
                genre: row[6] as? String ?? "",
                playedAt: Date(timeIntervalSince1970: timestamp),
                durationListened: row[8] as? Double ?? 0,
                source: row[9] as? String ?? "",
                skipped: (row[10] as? Int64 ?? 0) != 0,
                contentType: row[11] as? String ?? "",
                outputDevice: row[12] as? String ?? ""
            )
        }
    }

    func fetchArtistTracks(filter: StatsFilterState) throws -> [ArtistTrackRow] {
        guard filter.selectedArtist != nil else { return [] }

        var (whereStr, params) = whereClause(for: filter)
        addCondition("COALESCE(pe.content_type, 'music') = 'music'", to: &whereStr)

        let titleExpr = "COALESCE(NULLIF(trim(pe.event_title), ''), NULLIF(trim(lt.title), ''), 'Unknown')"
        let albumExpr = "COALESCE(NULLIF(trim(pe.event_album), ''), NULLIF(trim(lt.album), ''), 'Unknown Album')"
        let trackKeyExpr = """
            COALESCE(
                NULLIF(trim(pe.track_url), ''),
                NULLIF(trim(pe.track_id), ''),
                \(titleExpr) || '|' || \(albumExpr)
            )
            """
        let sql = """
            SELECT \(trackKeyExpr) AS track_key,
                   MAX(\(titleExpr)) AS title,
                   MAX(\(albumExpr)) AS album,
                   COUNT(*) AS play_count,
                   COALESCE(SUM(pe.duration_listened), 0.0) AS total_seconds,
                   MAX(pe.played_at) AS last_played_at
            \(historyFromClause)
            \(whereStr)
            GROUP BY track_key
            ORDER BY play_count DESC, last_played_at DESC
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let stmt = try db.prepare(sql, params)
        return stmt.compactMap { row in
            guard let id = row[0] as? String else { return nil }
            let title = row[1] as? String ?? "Unknown"
            let album = row[2] as? String ?? "Unknown Album"
            let count = Int(row[3] as? Int64 ?? 0)
            let seconds = row[4] as? Double ?? 0
            let lastPlayed = row[5] as? Double ?? 0
            return ArtistTrackRow(
                id: id,
                title: title,
                album: album,
                playCount: count,
                totalSeconds: seconds,
                lastPlayedAt: Date(timeIntervalSince1970: lastPlayed)
            )
        }
    }

    func fetchPlayTimeSummaries(filter: StatsFilterState) throws -> [PlayTimeSummaryRow] {
        let calendar = Calendar(identifier: .iso8601)
        let now = Date()
        let dayStart = calendar.startOfDay(for: now)
        let weekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) ?? dayStart
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? dayStart
        let yearStart = calendar.date(from: calendar.dateComponents([.year], from: now)) ?? dayStart

        var rangeAgnosticFilter = filter
        rangeAgnosticFilter.timeRange = .allTime
        let (whereStr, params) = whereClause(for: rangeAgnosticFilter)

        let sql = """
            SELECT
                COALESCE(SUM(CASE WHEN pe.played_at >= ? THEN pe.duration_listened ELSE 0 END), 0.0),
                COALESCE(SUM(CASE WHEN pe.played_at >= ? THEN pe.duration_listened ELSE 0 END), 0.0),
                COALESCE(SUM(CASE WHEN pe.played_at >= ? THEN pe.duration_listened ELSE 0 END), 0.0),
                COALESCE(SUM(CASE WHEN pe.played_at >= ? THEN pe.duration_listened ELSE 0 END), 0.0),
                COALESCE(SUM(pe.duration_listened), 0.0)
            \(historyFromClause)
            \(whereStr)
            """
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }

        let statementParams: [Binding?] = [
            dayStart.timeIntervalSince1970,
            weekStart.timeIntervalSince1970,
            monthStart.timeIntervalSince1970,
            yearStart.timeIntervalSince1970
        ] + params

        let stmt = try db.prepare(sql, statementParams)
        let row = stmt.makeIterator().next()
        let durations = (0...4).map { index -> Double in
            row?[index] as? Double ?? 0
        }

        return [
            PlayTimeSummaryRow(id: "day", title: "Day", durationListened: durations[0]),
            PlayTimeSummaryRow(id: "week", title: "Week", durationListened: durations[1]),
            PlayTimeSummaryRow(id: "month", title: "Month", durationListened: durations[2]),
            PlayTimeSummaryRow(id: "year", title: "Year", durationListened: durations[3]),
            PlayTimeSummaryRow(id: "all-time", title: "All Time", durationListened: durations[4])
        ]
    }

    // MARK: - Pet reads (`PetKeeper`)
    // By `failableNext`: a statement's plain iteration traps when a step fails (locked, damaged or changed underneath).

    /// The newest event's id, 0 for an empty history; nil when there is no database to ask.
    func lastEventID() throws -> Int64? {
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return nil }
        return try db.prepare("SELECT max(id) FROM play_events").failableNext()?[0] as? Int64 ?? 0
    }

    /// The events after `id` that were not skipped, oldest first.
    func events(after id: Int64) throws -> [PlayEventMeal] {
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return [] }
        let rows = try db.prepare("SELECT id, played_at, duration_listened, content_type FROM play_events WHERE id > ? AND skipped = 0 ORDER BY id", [id])
        var meals: [PlayEventMeal] = []
        while let row = try rows.failableNext() {
            guard let id = row[0] as? Int64, let at = row[1] as? Double else { continue }
            meals.append(PlayEventMeal(id: id, playedAt: Date(timeIntervalSince1970: at), durationListened: row[2] as? Double ?? 0,
                                       contentType: row[3] as? String ?? "music"))
        }
        return meals
    }

    /// The artist of most events in `first < id <= last`, the latest on a tie; nil if none is named.
    func topArtist(after first: Int64, through last: Int64) throws -> String? {
        guard let db = MediaLibraryStore.shared.analyticsConnection else { return nil }
        return try db.prepare("""
            SELECT event_artist FROM play_events WHERE id > ? AND id <= ? AND trim(coalesce(event_artist, '')) != ''
            GROUP BY event_artist ORDER BY count(*) DESC, max(id) DESC LIMIT 1
            """, [first, last]).failableNext()?[0] as? String
    }

    // MARK: - WHERE clause builder

    private func addCondition(_ condition: String, to whereStr: inout String) {
        whereStr = whereStr.isEmpty ? "WHERE \(condition)" : "\(whereStr) AND \(condition)"
    }

    private func whereClause(for filter: StatsFilterState) -> (String, [Binding?]) {
        var conditions: [String] = []
        var params: [Binding?] = []

        let now = Date().timeIntervalSince1970
        switch filter.timeRange {
        case .last7Days:
            conditions.append("pe.played_at >= ?")
            params.append(now - 7 * 86400)
        case .last30Days:
            conditions.append("pe.played_at >= ?")
            params.append(now - 30 * 86400)
        case .last90Days:
            conditions.append("pe.played_at >= ?")
            params.append(now - 90 * 86400)
        case .last365Days:
            conditions.append("pe.played_at >= ?")
            params.append(now - 365 * 86400)
        case .allTime:
            break
        case .custom(let start, let end):
            conditions.append("pe.played_at >= ?")
            params.append(start.timeIntervalSince1970)
            conditions.append("pe.played_at <= ?")
            params.append(end.timeIntervalSince1970)
        }

        if let artist = filter.selectedArtist {
            conditions.append("\(resolvedArtistExpression) = ?")
            params.append(artist)
        }
        if let album = filter.selectedAlbum {
            conditions.append("COALESCE(NULLIF(trim(pe.event_album), ''), 'Unknown') = ?")
            params.append(album)
        }
        if let genre = filter.selectedGenre {
            conditions.append("COALESCE(NULLIF(trim(pe.event_genre), ''), 'Unknown') = ?")
            params.append(genre)
        }
        if let source = filter.selectedSource {
            conditions.append("pe.source = ?")
            params.append(source)
        }
        if let contentType = filter.selectedContentType {
            conditions.append("COALESCE(pe.content_type, 'music') = ?")
            params.append(contentType)
        }
        if let device = filter.selectedOutputDevice {
            conditions.append("COALESCE(NULLIF(trim(pe.output_device), ''), 'Unknown') = ?")
            params.append(device)
        }
        if filter.excludeSkipped {
            conditions.append("pe.skipped = 0")
        }

        if conditions.isEmpty {
            return ("", params)
        }
        return ("WHERE " + conditions.joined(separator: " AND "), params)
    }

    private func whereClause(forRadio filter: StatsFilterState) -> (String, [Binding?]) {
        // Radio stats only respect time range, output device, and skip filter —
        // artist/album/genre/source/contentType dimensions don't apply to radio.
        var stripped = StatsFilterState()
        stripped.timeRange = filter.timeRange
        stripped.selectedOutputDevice = filter.selectedOutputDevice
        stripped.excludeSkipped = filter.excludeSkipped
        return whereClause(for: stripped)
    }
}
