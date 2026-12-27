import AppKit
import CryptoKit
import FlyingFox
import ImageIO
import UniformTypeIdentifiers

/// The phone remote's routes. The page itself holds nothing private and is served to anyone; everything
/// under `/api/` needs the pairing key.
///
///     GET  /              the page
///     GET  /icon.png      its Home Screen icon
///     GET  /api/state     what plays, the volume and the modes (`PhoneRemoteState`)
///     GET  /api/queue     rows of the queue, ?offset=&limit= (`PhoneRemoteQueue`)
///     GET  /api/cover     the playing song's cover, a JPEG
///     GET  /api/search    every connected source's matches for ?q= (`PhoneRemoteSearch`)
///     POST /api/command   one `PhoneRemoteCommand`; replies with the state it led to
///     POST /api/pick      plays or queues a row of a search (`PhoneRemoteSearch.Pick`); replies with the
///                         state, or 409 and the reason as text
enum PhoneRemoteAPI {
    static func respond(to request: HTTPRequest, key: String) async -> HTTPResponse {
        switch (request.method, request.path) {
        case (.GET, "/"): return page
        case (.GET, "/icon.png"): return icon
        default: break
        }
        guard request.path.hasPrefix("/api/") else { return HTTPResponse(statusCode: .notFound) }
        guard request.headers[.authorization] == "Bearer \(key)" else { return HTTPResponse(statusCode: .unauthorized) }

        switch (request.method, request.path) {
        case (.GET, "/api/state"):
            return json(await PhoneRemoteState.current())
        case (.GET, "/api/queue"):
            let number = { (name: String) in request.query.first { $0.name == name }.flatMap { Int($0.value) } }
            return json(await PhoneRemoteQueue.current(offset: number("offset") ?? 0, limit: number("limit") ?? 100))
        case (.GET, "/api/cover"):
            guard let jpeg = await cover() else { return HTTPResponse(statusCode: .notFound) }
            return HTTPResponse(statusCode: .ok, headers: headers("image/jpeg"), body: jpeg)
        case (.GET, "/api/search"):
            let query = request.query.first { $0.name == "q" }?.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let query, !query.isEmpty else { return HTTPResponse(statusCode: .badRequest) }
            // Matching compares the words with every name in a library, so their length has a limit.
            return json(await PhoneRemoteSearch.run(String(query.prefix(200))))
        case (.POST, "/api/command"):
            guard let command: PhoneRemoteCommand = await body(of: request) else { return HTTPResponse(statusCode: .badRequest) }
            await command.perform()
            return json(await PhoneRemoteState.current())
        case (.POST, "/api/pick"):
            guard let pick: PhoneRemoteSearch.Pick = await body(of: request) else { return HTTPResponse(statusCode: .badRequest) }
            if let problem = await pick.perform() {
                return HTTPResponse(statusCode: .conflict, headers: headers("text/plain; charset=utf-8"), body: Data(problem.utf8))
            }
            return json(await PhoneRemoteState.current())
        default:
            return HTTPResponse(statusCode: .notFound)
        }
    }

    private static func body<Body: Decodable>(of request: HTTPRequest) async -> Body? {
        guard let data = try? await request.bodyData else { return nil }
        return try? JSONDecoder().decode(Body.self, from: data)
    }

    private static func headers(_ contentType: String) -> HTTPHeaders {
        [.contentType: contentType, HTTPHeader("Cache-Control"): "no-store",
         HTTPHeader("X-Content-Type-Options"): "nosniff"]
    }

    private static func json(_ value: some Encodable) -> HTTPResponse {
        guard let body = try? JSONEncoder().encode(value) else { return HTTPResponse(statusCode: .internalServerError) }
        return HTTPResponse(statusCode: .ok, headers: headers("application/json"), body: body)
    }

    // MARK: - The page

    static let pageHTML: Data? = BundleHelper.url(forResource: "index", withExtension: "html", subdirectory: "PhoneRemote")
        .flatMap { try? Data(contentsOf: $0) }

    /// The page's one script, by its hash: a browser runs no other.
    private static let scriptHash: String? = pageHTML.flatMap { html in
        guard let start = html.range(of: Data("<script>".utf8)),
              let end = html.range(of: Data("</script>".utf8), in: start.upperBound..<html.endIndex) else { return nil }
        return Data(SHA256.hash(data: html[start.upperBound..<end.lowerBound])).base64EncodedString()
    }

    private static var page: HTTPResponse {
        guard let pageHTML, let scriptHash else { return HTTPResponse(statusCode: .internalServerError) }
        var headers = headers("text/html; charset=utf-8")
        // Song titles come from anywhere, so nothing but the page's own code may run or be reached from it.
        headers[HTTPHeader("Content-Security-Policy")] = "default-src 'none'; script-src 'sha256-\(scriptHash)'; "
            + "style-src 'unsafe-inline'; img-src 'self' blob:; connect-src 'self'; frame-ancestors 'none'"
        return HTTPResponse(statusCode: .ok, headers: headers, body: pageHTML)
    }

    /// Made once: anyone can ask for it, paired or not.
    private static let iconPNG: Data? = BundleHelper.url(forResource: "AppIcon", withExtension: "png")
        .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
        .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        .flatMap { encode($0, as: .png, maxPixels: 180) }

    private static var icon: HTTPResponse {
        guard let iconPNG else { return HTTPResponse(statusCode: .notFound) }
        return HTTPResponse(statusCode: .ok, headers: headers("image/png"), body: iconPNG)
    }

    // MARK: - The cover

    /// The cover the app itself shows for the playing song, at a size a phone can use. Only the image is
    /// read on the main thread; scaling and encoding it there would stall the visualizations.
    private static func cover() async -> Data? {
        let image = await MainActor.run {
            NowPlayingManager.shared.currentArtwork?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return image.flatMap { encode($0, as: .jpeg, maxPixels: 900) }
    }

    static func encode(_ image: CGImage, as type: UTType, maxPixels: Int) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationImageMaxPixelSize: maxPixels,
            kCGImageDestinationLossyCompressionQuality: 0.85,
        ] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
