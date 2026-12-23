import CryptoKit
import Foundation
import os

/// Skin Search's **Webamp Classic** tab: the Classic skins of the Webamp Skin Museum
/// (skins.webamp.org), searched through its public API. A skin is named by the MD5 of its file;
/// its picture and its download are built from that MD5 here, never taken from the API's reply,
/// so they always come from the museum's file host. Nothing here runs before the tab is opened
/// (PRIVACY.md).
enum WebampMuseum {
    struct Skin: Equatable {
        /// The file name without `.wsz` or `.zip`.
        let name: String
        /// 32 lowercase hex characters, checked when the reply is decoded.
        let md5: String

        var screenshotURL: URL { fileHost.appending(path: "screenshots/\(md5).png") }
        var downloadURL: URL { fileHost.appending(path: "skins/\(md5).wsz") }
    }

    enum Failure: LocalizedError {
        case tooLarge, wrongFile

        var errorDescription: String? {
            switch self {
            case .tooLarge: return "The skin file is too large."
            case .wrongFile: return "The downloaded file is not the skin the museum lists."
            }
        }
    }

    static let pageSize = 60
    private static let api = URL(string: "https://api.webamp.org/graphql")!
    private static let fileHost = URL(string: "https://r2.webampskins.org")!
    /// The largest Classic skin is a few MB; this only stops a runaway download.
    private static let maxDownloadBytes = 20 * 1024 * 1024
    /// A page of 60 rows is a few KB; this only stops a runaway reply before it is decoded.
    private static let maxSearchBytes = 1024 * 1024

    private static var userAgent: String { "NullPlayer/\(BundleHelper.appVersion)" }

    /// One page of the museum's Classic skins matching `query`, NSFW skins left out. An empty query
    /// returns the museum's most popular skins.
    static func search(_ query: String, offset: Int) async throws -> [Skin] {
        var request = URLRequest(url: api, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let graphQL = "query($q: String!, $o: Int!) { search_classic_skins(query: $q, first: \(pageSize), "
            + "offset: $o, nsfw: false) { filename md5 } }"
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "query": graphQL, "variables": ["q": query, "o": offset],
        ] as [String: Any])
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        let data: Data
        do { data = try await readBody(bytes, limit: maxSearchBytes) } catch { bytes.task.cancel(); throw error }
        return try decodeSearch(data)
    }

    /// Rows without a well-formed MD5 are dropped: it names a file on disk and the URLs.
    static func decodeSearch(_ data: Data) throws -> [Skin] {
        struct Reply: Decodable {
            struct Rows: Decodable { let search_classic_skins: [Row] }
            struct Row: Decodable { let filename: String?; let md5: String? }
            let data: Rows
        }
        return try JSONDecoder().decode(Reply.self, from: data).data.search_classic_skins.compactMap { row in
            guard let md5 = row.md5, isMD5(md5) else { return nil }
            let file = row.filename ?? ""
            let ext = (file as NSString).pathExtension.lowercased()
            let name = ["wsz", "zip"].contains(ext) ? (file as NSString).deletingPathExtension : file
            return Skin(name: name.isEmpty ? md5 : name, md5: md5)
        }
    }

    static func isMD5(_ text: String) -> Bool {
        text.count == 32 && text.allSatisfy { $0.isASCII && ($0.isNumber || ("a"..."f").contains($0)) }
    }

    /// Downloads the skin into `folder`, after checking that the bytes are the file the museum lists.
    /// The status and the size are checked before the body is read; the body is read up to the limit.
    static func download(_ skin: Skin, into folder: URL) async throws -> URL {
        var request = URLRequest(url: skin.downloadURL, timeoutInterval: 30)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        guard response.expectedContentLength <= maxDownloadBytes else { throw Failure.tooLarge }
        let data: Data
        do { data = try await readBody(bytes, limit: maxDownloadBytes) } catch { bytes.task.cancel(); throw error }
        guard md5(of: data) == skin.md5 else { throw Failure.wrongFile }
        let file = folder.appendingPathComponent("\(skin.md5).wsz")
        try data.write(to: file)
        return file
    }

    /// The body's bytes, read one at a time so a response past `limit` stops the transfer at the limit.
    static func readBody<S: AsyncSequence>(_ bytes: S, limit: Int) async throws -> Data where S.Element == UInt8 {
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            guard data.count <= limit else { throw Failure.tooLarge }
        }
        return data
    }

    /// The names a skin is installed under, in order: its name, then the name with the MD5's first
    /// characters, then with the whole MD5. A name is never replaced by a different skin.
    static func installFileNames(for skin: Skin) -> [String] {
        let base = String(skin.name.map { "/:".contains($0) ? "-" : $0 }).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let name = base.isEmpty ? skin.md5 : base
        return ["\(name).wsz", "\(name) (\(skin.md5.prefix(6))).wsz", "\(name) (\(skin.md5)).wsz"]
    }

    /// Copies the downloaded `file` into `folder` under the first name of `installFileNames` that is
    /// free, or already holds this skin. A copy never replaces a file, so a name taken after the check
    /// (a Classic import during the download) is skipped, not overwritten.
    static func install(_ file: URL, as skin: Skin, into folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in installFileNames(for: skin) {
            let destination = folder.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: destination.path) {
                if md5(of: destination) == skin.md5 { return destination }
                continue
            }
            do {
                try FileManager.default.copyItem(at: file, to: destination)
                return destination
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    static func md5(of data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func md5(of file: URL) -> String? {
        (try? Data(contentsOf: file)).map { md5(of: $0) }
    }

    private struct Stamp: Equatable { let modified: Date?; let size: Int? }
    private static let hashCache = OSAllocatedUnfairLock<[String: (stamp: Stamp, md5: String)]>(initialState: [:])

    /// The MD5 of each file, re-read only when its modification date or size changed since the last
    /// call. Called off the main thread.
    static func md5s(of files: [URL]) -> [URL: String] {
        var result: [URL: String] = [:]
        for file in files {
            // FileManager, not `URL.resourceValues`: a URL keeps the values it read first.
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            let stamp = Stamp(modified: attributes?[.modificationDate] as? Date, size: attributes?[.size] as? Int)
            let cached = hashCache.withLock { $0[file.path] }
            if let cached, cached.stamp == stamp {
                result[file] = cached.md5
            } else if let md5 = md5(of: file) {
                hashCache.withLock { $0[file.path] = (stamp, md5) }
                result[file] = md5
            }
        }
        return result
    }
}
