import Foundation
import NullPlayerCore

/// A music library's styles, genres and moods, what has one, and its songs in an order: what a Plexamp skin's lists ask for
/// (`PlexampSkinLibrary`).
extension PlexServerClient {
    enum TagKind: String { case style, genre, mood }

    struct Tag: Equatable {
        let title: String
        /// What asks a library for what has it: `style=123`.
        let filter: String
    }

    /// Every tag of a kind the library's albums have.
    func fetchTags(_ kind: TagKind, libraryID: String) async throws -> [Tag] {
        guard let request = buildRequest(path: "/library/sections/\(libraryID)/\(kind.rawValue)", queryItems: [URLQueryItem(name: "type", value: "9")]) else {
            throw PlexServerError.invalidURL
        }
        let response: PlexResponse<PlexGenreResponse> = try await performRequest(request)
        return response.mediaContainer.directory?.map { Tag(title: $0.title, filter: "\(kind.rawValue)=\($0.key)") } ?? []
    }

    /// The tags of a kind that one song, album or artist has.
    func fetchTags(_ kind: TagKind, of ratingKey: String) async throws -> [Tag] {
        guard let request = buildRequest(path: "/library/metadata/\(ratingKey)") else { throw PlexServerError.invalidURL }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        let item = response.mediaContainer.metadata?.first
        let tags = switch kind { case .style: item?.style; case .genre: item?.genre; case .mood: item?.mood }
        return tags?.compactMap { tag in tag.filter.map { Tag(title: tag.tag, filter: $0) } } ?? []
    }

    /// The ids of the albums that have a tag, or of those with songs that do.
    func fetchAlbumIDs(with tag: Tag, bySong: Bool, libraryID: String) async throws -> Set<String> {
        let part = tag.filter.split(separator: "=", maxSplits: 1).map(String.init)
        guard part.count == 2 else { return [] }
        return Set(try await Self.fetchAllPages { offset, limit in
            guard let request = self.buildRequest(path: "/library/sections/\(libraryID)/all", queryItems: [
                URLQueryItem(name: "type", value: bySong ? "10" : "9"), URLQueryItem(name: part[0], value: part[1]),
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

    /// The first `limit` songs of a library in the order of `sort`, as the server names it (`addedAt:desc`).
    func fetchTracks(libraryID: String, sort: String?, limit: Int) async throws -> [PlexTrack] {
        var items = [URLQueryItem(name: "type", value: "10"), URLQueryItem(name: "X-Plex-Container-Start", value: "0"),
                     URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))]
        if let sort { items.append(URLQueryItem(name: "sort", value: sort)) }
        guard let request = buildRequest(path: "/library/sections/\(libraryID)/all", queryItems: items) else { throw PlexServerError.invalidURL }
        let response: PlexResponse<PlexMetadataResponse> = try await performRequest(request)
        return response.mediaContainer.metadata?.map { $0.toTrack() } ?? []
    }
}

extension String {
    /// The id at the end of a Plex item's path (`/library/metadata/123`).
    var plexItemID: String? { split(separator: "/").last.map(String.init) }
}
