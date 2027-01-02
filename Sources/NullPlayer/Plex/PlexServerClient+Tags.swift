import Foundation
import NullPlayerCore

/// A music library's styles, genres and moods, what has one, and its songs in an order: what a Plexamp skin's lists ask for
/// (`PlexampSkinLibrary`).
extension PlexServerClient {
    enum TagKind: String { case style, genre, mood }

    struct Tag: Equatable {
        let title: String
        let kind: TagKind
        /// The library's key for it, which `kind=key` asks a library for what has it.
        let key: String

        /// A tag a server names by its `filter`, such as `style=123`; nil for a filter that names none.
        init?(title: String, filter: String) {
            let part = filter.split(separator: "=", maxSplits: 1).map(String.init)
            guard part.count == 2, let kind = TagKind(rawValue: part[0]) else { return nil }
            (self.title, self.kind, self.key) = (title, kind, part[1])
        }

        init(title: String, kind: TagKind, key: String) { (self.title, self.kind, self.key) = (title, kind, key) }
    }

    /// Every tag of a kind the library's albums have.
    func fetchTags(_ kind: TagKind, libraryID: String) async throws -> [Tag] {
        guard let request = buildRequest(path: "/library/sections/\(libraryID)/\(kind.rawValue)", queryItems: [URLQueryItem(name: "type", value: "9")]) else {
            throw PlexServerError.invalidURL
        }
        let response: PlexResponse<PlexGenreResponse> = try await performRequest(request)
        return response.mediaContainer.directory?.map { Tag(title: $0.title, kind: kind, key: $0.key) } ?? []
    }

    /// The tags of a kind that one song, album or artist has.
    func fetchTags(_ kind: TagKind, of ratingKey: String) async throws -> [Tag] {
        guard let request = buildRequest(path: "/library/metadata/\(ratingKey)") else { throw PlexServerError.invalidURL }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        let item = response.mediaContainer.metadata?.first
        let tags = switch kind { case .style: item?.style; case .genre: item?.genre; case .mood: item?.mood }
        return tags?.compactMap { tag in tag.filter.flatMap { Tag(title: tag.tag, filter: $0) } } ?? []
    }

    /// The ids of the albums that have a tag, or of those with songs that do.
    func fetchAlbumIDs(with tag: Tag, bySong: Bool, libraryID: String) async throws -> Set<String> {
        Set(try await Self.fetchAllPages { offset, limit in
            guard let request = self.buildRequest(path: "/library/sections/\(libraryID)/all", queryItems: [
                URLQueryItem(name: "type", value: bySong ? "10" : "9"), URLQueryItem(name: tag.kind.rawValue, value: tag.key),
                URLQueryItem(name: "X-Plex-Container-Start", value: String(offset)), URLQueryItem(name: "X-Plex-Container-Size", value: String(limit)),
            ]) else { throw PlexServerError.invalidURL }
            let response: PlexResponse<PlexMetadataResponse> = try await self.performRequest(request)
            let items = response.mediaContainer.metadata ?? []
            return (items.compactMap { bySong ? $0.parentKey?.plexItemID : $0.ratingKey }, items.count)
        })
    }

    /// The artists that sound like one, the nearest first; none when the server has no sonic analysis.
    func fetchArtists(similarTo artistID: String, limit: Int) async throws -> [PlexArtist] {
        guard let request = buildRequest(path: "/library/metadata/\(artistID)/nearest", queryItems: [URLQueryItem(name: "limit", value: String(limit))]) else {
            throw PlexServerError.invalidURL
        }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        return response.mediaContainer.metadata?.map { $0.toArtist() } ?? []
    }

    /// The songs that sound like one, the nearest first, each with how far it is; none when the server has no sonic analysis.
    func fetchTracks(similarTo trackID: String, limit: Int) async throws -> [(track: PlexTrack, distance: Double?)] {
        guard let request = buildRequest(path: "/library/metadata/\(trackID)/nearest", queryItems: [URLQueryItem(name: "limit", value: String(limit))]) else {
            throw PlexServerError.invalidURL
        }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        return response.mediaContainer.metadata?.map { ($0.toTrack(), $0.distance) } ?? []
    }

    /// The artists of the library that people who listen to one listen to as well (its `Similar` tags), the nearest first.
    func fetchArtists(likedWith artistID: String, limit: Int) async throws -> [PlexArtist] {
        guard let request = buildRequest(path: "/library/metadata/\(artistID)/similar", queryItems: [
            URLQueryItem(name: "X-Plex-Container-Start", value: "0"), URLQueryItem(name: "X-Plex-Container-Size", value: String(limit)),
        ]) else { throw PlexServerError.invalidURL }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        return Array(response.mediaContainer.metadata?.map { $0.toArtist() }.prefix(limit) ?? [])
    }

    /// An artist's songs most listened to on Last.fm, the most first and those it doesn't know last; `oneOfEach` title, or every copy.
    func fetchPopularTracks(artistID: String, libraryID: String, limit: Int, oneOfEach: Bool) async throws -> [PlexTrack] {
        guard let request = buildRequest(path: "/library/sections/\(libraryID)/all", queryItems: (oneOfEach ? [URLQueryItem(name: "group", value: "title")] : []) + [
            URLQueryItem(name: "type", value: "10"), URLQueryItem(name: "artist.id", value: artistID),
            URLQueryItem(name: "sort", value: "ratingCount:desc"),
            URLQueryItem(name: "X-Plex-Container-Start", value: "0"), URLQueryItem(name: "X-Plex-Container-Size", value: String(limit)),
        ]) else { throw PlexServerError.invalidURL }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        return response.mediaContainer.metadata?.map { $0.toTrack() } ?? []
    }

    /// `limit` songs of a library from `offset` on, in the order of `sort` as the server names it (`addedAt:desc`), and how many it has.
    func fetchTracks(libraryID: String, sort: String?, offset: Int, limit: Int) async throws -> (tracks: [PlexTrack], total: Int) {
        var items = [URLQueryItem(name: "type", value: "10"), URLQueryItem(name: "X-Plex-Container-Start", value: String(offset)),
                     URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))]
        if let sort { items.append(URLQueryItem(name: "sort", value: sort)) }
        guard let request = buildRequest(path: "/library/sections/\(libraryID)/all", queryItems: items) else { throw PlexServerError.invalidURL }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        let tracks = response.mediaContainer.metadata?.map { $0.toTrack() } ?? []
        return (tracks, response.mediaContainer.totalSize ?? offset + tracks.count)
    }
}

extension String {
    /// The id at the end of a Plex item's path (`/library/metadata/123`).
    var plexItemID: String? { split(separator: "/").last.map(String.init) }
}
