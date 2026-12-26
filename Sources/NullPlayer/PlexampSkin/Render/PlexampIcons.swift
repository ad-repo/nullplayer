import CoreGraphics
import Foundation

/// The app icons a skin names (`icon`), from the skins site's published `icons.json`: fetched once on
/// first need and cached in Application Support, never bundled (decision record). Until it is in, an
/// icon draws nothing.
final class PlexampIcons {
    static let shared = PlexampIcons()
    static let source = URL(string: "https://caldera.homes/music/skins/docs/icons.json")!

    static var cacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer/PlexampIcons/icons.json")
    }

    private let lock = NSLock()
    private var paths: [String: CGPath]?
    private var fetching = false
    /// A failed fetch waits this long before the next try, so a missing network costs one request.
    private var lastAttempt: Date?
    /// The cached file is looked for once; after that only a fetch brings the set.
    private var lookedForCache = false
    /// The icons' grid, 1024 units square.
    private var grid: CGFloat = 1024

    /// The icon's outline and the grid it is drawn in, or nil (not in the set, or the set not fetched yet).
    func icon(_ name: String) -> (path: CGPath, box: CGRect)? {
        lock.lock(); defer { lock.unlock() }
        if paths == nil, !lookedForCache {
            lookedForCache = true
            paths = Self.read(Self.cacheURL, grid: &grid)
        }
        if paths == nil { fetchLocked() }
        return paths?[name].map { ($0, CGRect(x: 0, y: 0, width: grid, height: grid)) }
    }

    private static func read(_ url: URL, grid: inout CGFloat) -> [String: CGPath]? {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let icons = json["icons"] as? [[String: Any]] else { return nil }
        grid = CGFloat((json["height"] as? NSNumber)?.doubleValue ?? 1024)
        var out: [String: CGPath] = [:]
        for entry in icons {
            guard let names = (entry["properties"] as? [String: Any])?["name"] as? String,
                  let list = (entry["icon"] as? [String: Any])?["paths"] as? [String] else { continue }
            let path = CGMutablePath()
            for d in list { path.addPath(PlexampSVGPath.path(d)) }
            for name in names.components(separatedBy: ", ") { out[name] = path }
        }
        return out
    }

    /// Fetches the set in the background; the next frame that asks finds it.
    private func fetchLocked() {
        guard !fetching, lastAttempt.map({ Date().timeIntervalSince($0) > 600 }) ?? true else { return }
        fetching = true
        lastAttempt = Date()
        URLSession.shared.dataTask(with: Self.source) { [weak self] data, response, _ in
            guard let self else { return }
            var loaded: [String: CGPath]?
            var grid: CGFloat = 1024
            if let data, (response as? HTTPURLResponse)?.statusCode == 200 {
                try? FileManager.default.createDirectory(at: Self.cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: Self.cacheURL, options: .atomic)
                loaded = Self.read(Self.cacheURL, grid: &grid)
            } else {
                NSLog("PLX0301: the icon set couldn't be fetched; icons draw nothing until it is")
            }
            self.lock.lock()
            self.paths = loaded
            self.grid = grid
            self.fetching = false
            self.lock.unlock()
        }.resume()
    }
}
