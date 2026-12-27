import Foundation

// MARK: - Cast Device Types

/// Type of cast device
enum CastDeviceType: String, Codable, Equatable {
    case chromecast = "chromecast"
    case sonos = "sonos"
    case dlnaTV = "dlnaTV"
    /// Another Plex player: Plexamp or Caldera
    case plexPlayer = "plexPlayer"
    
    var displayName: String {
        switch self {
        case .chromecast:
            return "Chromecast"
        case .sonos:
            return "Sonos"
        case .dlnaTV:
            return "TVs"
        case .plexPlayer:
            return "Plex Players"
        }
    }
}

/// State of a cast session
enum CastState: String, Equatable {
    case idle
    case connecting
    case connected
    case loaded
    case casting
    case error
}

// MARK: - Cast Device

/// Represents a discovered cast device
struct CastDevice: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let type: CastDeviceType
    let address: String
    let port: Int
    let manufacturer: String?
    let modelName: String?
    
    /// Whether this device supports video casting (Sonos and Plex players are audio-only)
    let supportsVideo: Bool
    
    /// URL for UPnP AVTransport control (for Sonos/DLNA)
    var avTransportControlURL: URL?
    
    /// URL for UPnP device description (for Sonos/DLNA)
    var descriptionURL: URL?
    
    init(
        id: String,
        name: String,
        type: CastDeviceType,
        address: String,
        port: Int,
        manufacturer: String? = nil,
        modelName: String? = nil,
        supportsVideo: Bool? = nil,
        avTransportControlURL: URL? = nil,
        descriptionURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.address = address
        self.port = port
        self.manufacturer = manufacturer
        self.modelName = modelName
        // Default supportsVideo based on device type (Sonos and Plex players are audio-only)
        self.supportsVideo = supportsVideo ?? (type != .sonos && type != .plexPlayer)
        self.avTransportControlURL = avTransportControlURL
        self.descriptionURL = descriptionURL
    }
    
    static func == (lhs: CastDevice, rhs: CastDevice) -> Bool {
        lhs.id == rhs.id
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Cast Session

/// Represents an active cast session
class CastSession {
    let device: CastDevice
    var state: CastState = .idle
    var currentURL: URL?
    var metadata: CastMetadata?
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    var volume: Float = 1.0
    var playbackStartDate: Date?
    var isPlaying: Bool = false

    init(device: CastDevice) {
        self.device = device
    }

    /// Re-anchor the optimistic local clock after sending a seek to the receiver.
    /// Polling will replace this estimate with the receiver's authoritative position.
    func updateTrackingAfterSeek(to time: TimeInterval, at date: Date = Date()) {
        position = time
        if isPlaying {
            playbackStartDate = date
        }
    }
}

// MARK: - Cast Metadata

/// Metadata for the currently casting media
struct CastMetadata {
    let title: String
    let artist: String?
    let album: String?
    let artworkURL: URL?
    let duration: TimeInterval?
    let contentType: String
    let mediaType: MediaType  // .audio or .video
    
    // Video-specific metadata (optional)
    let resolution: String?   // e.g., "1920x1080"
    let year: Int?
    let summary: String?
    /// A served sidecar subtitle file, sent to a Chromecast as the LOAD's one text track
    let textTrackURL: URL?
    /// An endless live stream (the visualization cast): a Chromecast LOAD says `LIVE`, and the DIDL
    /// carries no duration and the live DLNA flags.
    let isLive: Bool
    /// The song and the ones after it on their Plex server, which is all a Plex player is sent
    let plexQueue: PlexCastQueue?
    
    init(
        title: String,
        artist: String? = nil,
        album: String? = nil,
        artworkURL: URL? = nil,
        duration: TimeInterval? = nil,
        contentType: String = "audio/mpeg",
        mediaType: MediaType = .audio,
        resolution: String? = nil,
        year: Int? = nil,
        summary: String? = nil,
        textTrackURL: URL? = nil,
        isLive: Bool = false,
        plexQueue: PlexCastQueue? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.duration = duration
        self.contentType = contentType
        self.mediaType = mediaType
        self.resolution = resolution
        self.year = year
        self.summary = summary
        self.textTrackURL = textTrackURL
        self.isLive = isLive
        self.plexQueue = plexQueue
    }
    
    /// Generate DIDL-Lite metadata for UPnP devices
    func toDIDLLite(streamURL: URL) -> String {
        let escapedTitle = title.xmlEscaped
        let durationStr = duration.map { formatDuration($0) } ?? "00:00:00"
        
        // Choose UPnP class and elements based on media type
        let upnpClass: String
        var extraElements = ""
        
        switch mediaType {
        case .audio:
            upnpClass = "object.item.audioItem.musicTrack"
            let escapedArtist = (artist ?? "Unknown Artist").xmlEscaped
            let escapedAlbum = (album ?? "Unknown Album").xmlEscaped
            extraElements = """
            <dc:creator>\(escapedArtist)</dc:creator>
            <upnp:artist>\(escapedArtist)</upnp:artist>
            <upnp:album>\(escapedAlbum)</upnp:album>
            """
        case .video:
            upnpClass = "object.item.videoItem.movie"
            if let year = year {
                extraElements += "<dc:date>\(year)-01-01</dc:date>\n"
            }
            if let summary = summary {
                extraElements += "<dc:description>\(summary.xmlEscaped)</dc:description>\n"
            }
            if let resolution = resolution {
                extraElements += "<upnp:resolution>\(resolution)</upnp:resolution>\n"
            }
        }
        
        let resAttributes = isLive
            ? #"protocolInfo="http-get:*:\#(contentType):\#(LocalMediaServer.dlnaLiveContentFeatures)""#
            : #"protocolInfo="http-get:*:\#(contentType):*" duration="\#(durationStr)""#

        var didl = """
        <DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">
        <item id="1" parentID="0" restricted="1">
        <dc:title>\(escapedTitle)</dc:title>
        \(extraElements)<upnp:class>\(upnpClass)</upnp:class>
        <res \(resAttributes)>\(streamURL.absoluteString.xmlEscaped)</res>
        """
        
        if let artworkURL = artworkURL {
            didl += """
            <upnp:albumArtURI>\(artworkURL.absoluteString.xmlEscaped)</upnp:albumArtURI>
            """
        }
        
        didl += """
        </item>
        </DIDL-Lite>
        """
        
        return didl
    }
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        let secs = Int(seconds) % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }
}

// MARK: - Cast Errors

/// Errors that can occur during casting
enum CastError: Error, LocalizedError {
    case deviceNotFound
    case connectionFailed(String)
    case connectionTimeout
    case playbackFailed(String)
    /// Neither the requested row nor any it could be passed over for plays on the device.
    case nothingPlayable(String)
    /// The device (its name) did not take the song and keeps what it had: `playing`, nil when that is nothing.
    case songNotTaken(String, playing: Track?)
    case unsupportedDevice
    case invalidURL
    case noTrackPlaying
    case localServerError(String)
    case networkError(Error)
    case sessionNotActive
    case deviceOffline
    case authenticationRequired
    case operationInProgress
    case contentTypeConflict(String)
    /// A SOAP control action returned an HTTP error. Carries the status code explicitly so
    /// callers can classify recoverable 5xx failures (the detail is overwritten with the SOAP
    /// faultstring when present, so the code is not reliably in the message).
    case soapError(statusCode: Int, detail: String)
    case notOnPlex

    var errorDescription: String? {
        switch self {
        case .deviceNotFound:
            return "Cast device not found"
        case .connectionFailed(let reason):
            return "Failed to connect: \(reason)"
        case .connectionTimeout:
            return "Connection timed out"
        case .playbackFailed(let reason):
            return "Playback failed: \(reason)"
        case .nothingPlayable(let reason):
            return reason
        case .songNotTaken(let device, _):
            return "\(device) did not take the song"
        case .unsupportedDevice:
            return "Device type not supported"
        case .invalidURL:
            return "Invalid media URL"
        case .notOnPlex:
            return "Plex players can only play music from a Plex server."
        case .noTrackPlaying:
            return "No track loaded. Load a track first, then cast."
        case .localServerError(let message):
            return "Local server error: \(message)"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .sessionNotActive:
            return "No active cast session"
        case .deviceOffline:
            return "Cast device is offline"
        case .authenticationRequired:
            return "Authentication required for streaming"
        case .operationInProgress:
            return "A cast operation is already in progress"
        case .contentTypeConflict(let reason):
            return "Content type conflict: \(reason)"
        case .soapError(_, let detail):
            return detail
        }
    }
}

// MARK: - Content Type Helpers

/// Detect content type from URL and return appropriate MIME type and media type
func detectContentType(for url: URL) -> (contentType: String, mediaType: MediaType) {
    let ext = url.pathExtension.lowercased()
    
    if AudioFileValidator.supportedVideoExtensions.contains(ext) {
        let mimeType: String
        switch ext {
        case "mp4", "m4v": mimeType = "video/mp4"
        case "mkv": mimeType = "video/x-matroska"
        case "webm": mimeType = "video/webm"
        case "avi": mimeType = "video/x-msvideo"
        case "mov": mimeType = "video/quicktime"
        case "ts", "m2ts", "mts": mimeType = "video/mp2t"
        case "mpg", "mpeg": mimeType = "video/mpeg"
        case "wmv": mimeType = "video/x-ms-wmv"
        case "flv": mimeType = "video/x-flv"
        default: mimeType = "video/mp4"
        }
        return (mimeType, .video)
    }
    
    // Audio extensions (default)
    let mimeType: String
    switch ext {
    case "mp3": mimeType = "audio/mpeg"
    case "m4a", "aac": mimeType = "audio/mp4"
    case "flac": mimeType = "audio/flac"
    case "wav": mimeType = "audio/wav"
    case "ogg": mimeType = "audio/ogg"
    case "opus": mimeType = "audio/opus"
    default: mimeType = "audio/mpeg"
    }
    return (mimeType, .audio)
}

// MARK: - String Extensions

private extension String {
    /// XML-escape special characters
    var xmlEscaped: String {
        self.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "'", with: "&apos;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
