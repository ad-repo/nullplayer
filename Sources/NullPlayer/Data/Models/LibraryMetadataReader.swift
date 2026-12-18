import AVFoundation
import Foundation

/// Reads a library track's tags and file facts with AVFoundation: the title, artist, album, year, publisher,
/// genre and the rest the library shows. Static: it reads only the file (`MediaLibraryYearTests`).
enum LibraryMetadataReader {
    /// Parse metadata for a track using AVFoundation. Static: it reads only the file (`MediaLibraryYearTests`).
    static func parseMetadata(for track: inout LibraryTrack) {
        let asset = AVAsset(url: track.url)
    
        // Get duration
        track.duration = CMTimeGetSeconds(asset.duration)
    
        // Get file size if not already set by discovery.
        if track.fileSize <= 0,
           let attributes = try? FileManager.default.attributesOfItem(atPath: track.url.path) {
            track.fileSize = attributes[.size] as? Int64 ?? 0
        }
    
        // The year, album artist and track and disc numbers below are each taken from the first frame
        // that has one, so a re-read (a file changed in another app, read again into its library row)
        // starts them empty: kept from the row, a changed year in a v2.3 MP3 never reached the library.
        if !asset.availableMetadataFormats.isEmpty {
            track.year = nil; track.albumArtist = nil; track.trackNumber = nil; track.discNumber = nil
        }

        // Parse common metadata
        for format in asset.availableMetadataFormats {
            let metadata = asset.metadata(forFormat: format)
        
            for item in metadata {
                guard let key = item.commonKey?.rawValue else { continue }
            
                switch key {
                case AVMetadataKey.commonKeyTitle.rawValue:
                    if let title = item.stringValue, !title.isEmpty {
                        track.title = title
                    }
                case AVMetadataKey.commonKeyArtist.rawValue:
                    track.artist = item.stringValue
                case AVMetadataKey.commonKeyAlbumName.rawValue:
                    track.album = item.stringValue
                case AVMetadataKey.commonKeyCreationDate.rawValue:
                    // ID3v2.3's TDAT is the day and month ("0403"), not a year, yet AVFoundation reports it
                    // as the creation date; read as a year it gave 403, which a tag save then wrote to the
                    // file. The year comes from TYER below.
                    if item.identifier?.rawValue != "id3/TDAT",
                       let yearString = item.stringValue, let year = Int(yearString.prefix(4)) {
                        track.year = year
                    }
                case AVMetadataKey.commonKeyPublisher.rawValue:
                    track.publisher = item.stringValue
                default:
                    break
                }
            }
        }
    
        // Parse ID3 specific metadata
        let id3Metadata = asset.metadata(forFormat: .id3Metadata)
        for item in id3Metadata {
            if let key = item.key as? String {
                switch key {
                case "TCON":  // Genre
                    track.genre = item.stringValue
                case "TIT1":  // Content group / grouping
                    track.grouping = item.stringValue
                case "TCOM":  // Composer
                    track.composer = item.stringValue
                case "COMM":  // Comment
                    track.comment = item.stringValue
                case "TBPM":  // BPM
                    if let bpmString = item.stringValue {
                        track.bpm = Int(bpmString)
                    }
                case "TKEY":  // Musical key
                    track.musicalKey = item.stringValue
                case "TCOP":  // Copyright
                    track.copyright = item.stringValue
                case "TSRC":  // ISRC
                    track.isrc = item.stringValue
                case "TRCK":  // Track number
                    if let trackStr = item.stringValue {
                        // Handle "1/10" format
                        let parts = trackStr.split(separator: "/")
                        if let first = parts.first, let num = Int(first) {
                            track.trackNumber = num
                        }
                    }
                case "TPOS":  // Disc number
                    if let discStr = item.stringValue {
                        let parts = discStr.split(separator: "/")
                        if let first = parts.first, let num = Int(first) {
                            track.discNumber = num
                        }
                    }
                case "TPE2":  // Album artist
                    track.albumArtist = item.stringValue
                // The year, where the common creation date did not give one: ID3v2.4's recording time
                // and ID3v2.3's year, neither of which AVFoundation maps to a common key.
                case "TDRC", "TYER":
                    if track.year == nil, let yearString = item.stringValue, let year = Int(yearString.prefix(4)) {
                        track.year = year
                    }
                default:
                    break
                }
            }
        }
    
        // Album artist is NOT a common key and lives under container-specific keys:
        // Vorbis "ALBUMARTIST"/"album_artist" (FLAC/OGG), iTunes "aART" (M4A/ALAC), ID3
        // "TPE2" (MP3 — already handled above). Without this, FLAC albumArtist stays nil and
        // the library groups albums by per-track artist, fragmenting one album into many.
        if (track.albumArtist ?? "").isEmpty {
            outer: for format in asset.availableMetadataFormats {
                for item in asset.metadata(forFormat: format) {
                    let raw = ((item.key as? String) ?? "") + " " + (item.identifier?.rawValue ?? "")
                    let k = raw.lowercased()
                    if k.contains("albumartist") || k.contains("album_artist")
                        || k.contains("aart") || k.contains("tpe2") {
                        if let v = item.stringValue, !v.isEmpty {
                            track.albumArtist = v
                            break outer
                        }
                    }
                }
            }
        }

        // Track/disc numbers aren't common keys either: FLAC/OGG store Vorbis
        // "TRACKNUMBER"/"DISCNUMBER" (value often "1/10"), M4A uses "trkn"/"disk", ID3 uses
        // TRCK/TPOS (already handled above). Without this, FLAC tracks come back with no
        // track number and lose their album ordering. M4A's year, "©day", has no common key
        // either, so an M4A came back with no year from any tagger (#361).
        if track.trackNumber == nil || track.discNumber == nil || track.year == nil {
            func leadingInt(_ item: AVMetadataItem) -> Int? {
                if let s = item.stringValue,
                   let first = s.split(whereSeparator: { !$0.isNumber }).first,
                   let n = Int(first) {
                    return n
                }
                // M4A's "trkn" and "disk" are binary: two reserved bytes, then the number (UInt16).
                if let data = item.dataValue, data.count >= 4 {
                    let bytes = [UInt8](data)
                    return Int(bytes[2]) << 8 | Int(bytes[3])
                }
                return item.numberValue?.intValue
            }
            for format in asset.availableMetadataFormats {
                for item in asset.metadata(forFormat: format) {
                    let k = (((item.key as? String) ?? "") + " " + (item.identifier?.rawValue ?? "")).lowercased()
                    if track.trackNumber == nil, k.contains("tracknumber") || k.contains("trkn") {
                        track.trackNumber = leadingInt(item)
                    } else if track.discNumber == nil, k.contains("discnumber") || k.contains("disk") {
                        track.discNumber = leadingInt(item)
                    } else if track.year == nil, item.identifier == .iTunesMetadataReleaseDate,
                              let year = item.stringValue.flatMap({ Int($0.prefix(4)) }) {
                        track.year = year
                    }
                }
            }
        }

        // Get audio format info
        if let audioTrack = asset.tracks(withMediaType: .audio).first {
            if let formatDescriptions = audioTrack.formatDescriptions as? [CMFormatDescription],
               let formatDesc = formatDescriptions.first {
                let audioDesc = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)
                if let desc = audioDesc?.pointee {
                    track.sampleRate = Int(desc.mSampleRate)
                    track.channels = Int(desc.mChannelsPerFrame)
                }
            }

            // Estimate bitrate
            if track.duration > 0 {
                track.bitrate = Int(Double(track.fileSize * 8) / track.duration / 1000)
            }
        }

        track.rebuildArtistRoles()
    }
}
