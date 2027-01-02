import AppKit
import ZIPFoundation

/// Loads skin skins from .wsz files
class SkinLoader {
    
    // MARK: - Singleton
    
    static let shared = SkinLoader()
    static let temporaryDirectoryPrefix = "ClassicSkin_"
    
    private init() {}
    
    // MARK: - Loading
    
    /// Load a skin from a .wsz file. `withCursors: false` skips the NSCursors, which only the live window uses,
    /// so the load can run off the main thread.
    func load(from url: URL, withCursors: Bool = true) throws -> Skin {
        var skin = try read(from: url, withCursors: withCursors)
        if skin.eqmain == nil { skin.borrowedEqmain = Self.builtInEqmain }
        return skin
    }

    /// The skin as its file has it, nothing lent.
    private func read(from url: URL, withCursors: Bool) throws -> Skin {
        // Create temporary directory for extraction
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(Self.temporaryDirectoryPrefix)\(UUID().uuidString)")
        
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        
        defer {
            // Clean up temp directory
            try? FileManager.default.removeItem(at: tempDir)
        }
        
        // Extract ZIP (wsz is just a renamed zip)
        try FileManager.default.unzipItem(at: url, to: tempDir)
        
        // Load all skin assets
        return try loadSkin(from: tempDir, withCursors: withCursors)
    }

    /// NullPlayer-Silver's eqmain.bmp, read the first time a skin without one is loaded. With `read`, not `load`,
    /// which would come back here, and trap, if Silver's could not be read.
    private static let builtInEqmain: NSImage? = BundleHelper
        .url(forResource: "NullPlayer-Silver", withExtension: "wsz", subdirectory: "Skins")
        .flatMap { try? shared.read(from: $0, withCursors: false).eqmain }
    
    /// Load the default skin -- returns an unskinned fallback with nil images.
    /// Users must load a .wsz skin file to get a skinned appearance.
    func loadDefault() -> Skin {
        return Skin(
            main: nil,
            cbuttons: nil,
            monoster: nil,
            numbers: nil,
            numsEx: nil,
            playpaus: nil,
            posbar: nil,
            shufrep: nil,
            text: nil,
            titlebar: nil,
            volume: nil,
            balance: nil,
            eqmain: nil,
            eqEx: nil,
            pledit: nil,
            gen: nil,
            genFont: nil,
            libraryWindow: nil,
            nullPlayerLogo: nil,
            playlistColors: .default,
            visColors: defaultVisColors(),
            regions: nil,
            cursors: [:]
        )
    }
    
    // MARK: - Private Methods
    
    private func loadSkin(from directory: URL, withCursors: Bool) throws -> Skin {
        // Some skins extract to a subdirectory - detect and use it if present
        let skinDirectory = findSkinDirectory(in: directory)
        let fileIndex = buildCaseInsensitiveFileIndex(in: skinDirectory)

        // Helper to load BMP with true case-insensitive filename matching
        func loadImage(_ name: String) -> NSImage? {
            guard let url = resolveFileURL(named: name, ext: "bmp", in: fileIndex) else { return nil }
            return loadBMP(from: url)
        }
        
        // Load playlist colors
        let playlistColors = loadPlaylistColors(from: skinDirectory)
        
        // Load visualization colors
        let visColors = loadVisColors(from: skinDirectory)
        
        // Load regions
        let regions = loadRegions(from: skinDirectory)
        
        // Load cursors
        let cursors = withCursors ? loadCursors(from: skinDirectory) : [:]
        
        // Load NullPlayer custom PNG assets (bundled inside .wsz packages)
        let libraryWindow = loadPNG(named: "library-window", from: skinDirectory, fileIndex: fileIndex)
        let nullPlayerLogo = loadPNG(named: "null_outline", from: skinDirectory, fileIndex: fileIndex)
        
        let gen = loadImage("gen") ?? loadPNG(named: "gen", from: skinDirectory, fileIndex: fileIndex)
        
        return Skin(
            main: loadImage("main"),
            cbuttons: loadImage("cbuttons"),
            monoster: loadImage("monoster"),
            numbers: loadImage("numbers"),
            numsEx: loadImage("nums_ex"),
            playpaus: loadImage("playpaus"),
            posbar: loadImage("posbar"),
            shufrep: loadImage("shufrep"),
            text: loadImage("text"),
            titlebar: loadImage("titlebar"),
            volume: loadImage("volume"),
            balance: loadImage("balance"),
            eqmain: loadImage("eqmain"),
            eqEx: loadImage("eq_ex"),
            pledit: loadImage("pledit"),
            gen: gen,
            genFont: gen?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(SkinElements.GenFont.init),
            libraryWindow: libraryWindow,
            nullPlayerLogo: nullPlayerLogo,
            playlistColors: playlistColors,
            visColors: visColors,
            regions: regions,
            cursors: cursors
        )
    }
    
    /// Find the actual directory containing skin files.
    /// Some skins extract directly, others into one or more nested folders
    /// (MERYXMS1.wsz: meryxmas/Merry Christmas Amp/main.bmp). Search breadth-first for the
    /// shallowest folder with main.bmp; failing that, the shallowest folder holding any BMP.
    private func findSkinDirectory(in directory: URL) -> URL {
        let fm = FileManager.default
        var level = [directory]
        var firstWithBMP: URL?
        while !level.isEmpty {
            var next: [URL] = []
            for dir in level {
                guard let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
                let bmps = contents.filter { $0.pathExtension.lowercased() == "bmp" }
                if bmps.contains(where: { $0.lastPathComponent.lowercased() == "main.bmp" }) { return dir }
                if !bmps.isEmpty, firstWithBMP == nil { firstWithBMP = dir }
                next += contents.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && $0.lastPathComponent != "__MACOSX" }
            }
            level = next
        }
        return firstWithBMP ?? directory
    }

    /// Build a lookup table for case-insensitive file resolution inside a skin directory.
    private func buildCaseInsensitiveFileIndex(in directory: URL) -> [String: URL] {
        guard let contents = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return [:]
        }
        
        var index: [String: URL] = [:]
        for fileURL in contents where !fileURL.hasDirectoryPath {
            index[fileURL.lastPathComponent.lowercased()] = fileURL
        }
        return index
    }
    
    /// Resolve a file by name/extension using case-insensitive matching.
    private func resolveFileURL(named name: String, ext: String, in fileIndex: [String: URL]) -> URL? {
        let key = "\(name.lowercased()).\(ext.lowercased())"
        return fileIndex[key]
    }
    
    /// Load a PNG image from a skin directory (for NullPlayer custom assets inside .wsz)
    private func loadPNG(named name: String, from directory: URL, fileIndex: [String: URL]? = nil) -> NSImage? {
        let url: URL
        if let fileIndex, let resolvedURL = resolveFileURL(named: name, ext: "png", in: fileIndex) {
            url = resolvedURL
        } else {
            url = directory.appendingPathComponent("\(name).png")
        }
        
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return NSImage(contentsOf: url)
    }
    
    private func loadBMP(from url: URL) -> NSImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        
        do {
            let data = try Data(contentsOf: url)
            return BMPParser.parse(data: data)
        } catch {
            print("Failed to load BMP from \(url): \(error)")
            return nil
        }
    }
    
    private func loadPlaylistColors(from directory: URL) -> PlaylistColors {
        let possiblePaths = [
            directory.appendingPathComponent("pledit.txt"),
            directory.appendingPathComponent("PLEDIT.TXT"),
            directory.appendingPathComponent("Pledit.txt")
        ]
        
        for path in possiblePaths {
            if let colors = parsePlaylistColors(from: path) {
                return colors
            }
        }
        
        return .default
    }
    
    private func parsePlaylistColors(from url: URL) -> PlaylistColors? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        
        var normalText = PlaylistColors.default.normalText
        var currentText = PlaylistColors.default.currentText
        var normalBG = PlaylistColors.default.normalBackground
        var selectedBG = PlaylistColors.default.selectedBackground
        var font = PlaylistColors.default.font
        
        let lines = content.components(separatedBy: .newlines)
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            if trimmed.lowercased().hasPrefix("normal=") {
                if let color = parseColor(from: trimmed) {
                    normalText = color
                }
            } else if trimmed.lowercased().hasPrefix("current=") {
                if let color = parseColor(from: trimmed) {
                    currentText = color
                }
            } else if trimmed.lowercased().hasPrefix("normalbg=") {
                if let color = parseColor(from: trimmed) {
                    normalBG = color
                }
            } else if trimmed.lowercased().hasPrefix("selectedbg=") {
                if let color = parseColor(from: trimmed) {
                    selectedBG = color
                }
            } else if trimmed.lowercased().hasPrefix("font=") {
                let fontName = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if let loadedFont = NSFont(name: fontName, size: 8) {
                    font = loadedFont
                }
            }
        }
        
        return PlaylistColors(
            normalText: normalText,
            currentText: currentText,
            normalBackground: normalBG,
            selectedBackground: selectedBG,
            font: font
        )
    }
    
    private func parseColor(from line: String) -> NSColor? {
        guard let equalsIndex = line.firstIndex(of: "=") else { return nil }
        let colorString = String(line[line.index(after: equalsIndex)...])
            .trimmingCharacters(in: .whitespaces)
        return NSColor(hex: colorString)
    }
    
    private func loadVisColors(from directory: URL) -> [NSColor] {
        let possiblePaths = [
            directory.appendingPathComponent("viscolor.txt"),
            directory.appendingPathComponent("VISCOLOR.TXT"),
            directory.appendingPathComponent("Viscolor.txt")
        ]
        
        for path in possiblePaths {
            if let colors = parseVisColors(from: path) {
                return colors
            }
        }
        
        return defaultVisColors()
    }
    
    private func parseVisColors(from url: URL) -> [NSColor]? {
        // Latin-1 reads any bytes: an accented comment must not cost the skin its colours.
        guard let content = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
            return nil
        }
        // Three numbers at the start of a line; a comment can follow, after spaces, a tab or nothing at all.
        let colors = content.components(separatedBy: .newlines).compactMap { line -> NSColor? in
            guard let match = line.prefixMatch(of: #/\s*(\d+)[\s,]+(\d+)[\s,]+(\d+)/#),
                  let red = Int(match.1), let green = Int(match.2), let blue = Int(match.3) else { return nil }
            return Self.visColor(red, green, blue)
        }
        // Some files go on past the peaks' line.
        return Array((colors + defaultVisColors().dropFirst(colors.count)).prefix(SkinElements.Visualization.colorCount))
    }

    /// Winamp's, for a skin without the file and for the lines a short one leaves out.
    private func defaultVisColors() -> [NSColor] {
        [(0, 0, 0), (24, 24, 41), (239, 49, 16), (206, 41, 16), (214, 90, 0), (214, 102, 0), (214, 115, 0), (198, 123, 8),
         (222, 165, 24), (214, 181, 33), (189, 222, 41), (148, 222, 33), (41, 206, 16), (50, 190, 16), (57, 181, 16),
         (49, 156, 8), (41, 148, 0), (24, 132, 8), (255, 255, 255), (214, 214, 222), (181, 189, 189), (160, 170, 175),
         (148, 156, 165), (150, 150, 150)].map { Self.visColor($0.0, $0.1, $0.2) }
    }

    private static func visColor(_ red: Int, _ green: Int, _ blue: Int) -> NSColor {
        NSColor(red: CGFloat(min(red, 255)) / 255, green: CGFloat(min(green, 255)) / 255, blue: CGFloat(min(blue, 255)) / 255, alpha: 1)
    }
    
    private func loadRegions(from directory: URL) -> WindowRegions? {
        let possiblePaths = [
            directory.appendingPathComponent("region.txt"),
            directory.appendingPathComponent("REGION.TXT"),
            directory.appendingPathComponent("Region.txt")
        ]
        
        for path in possiblePaths {
            if let regions = parseRegions(from: path) {
                return regions
            }
        }
        
        return nil
    }
    
    private func parseRegions(from url: URL) -> WindowRegions? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        
        // Parse region.txt format
        // Can contain multiple sections: [Normal], [WindowShade], [Equalizer], etc.
        
        var currentSection = ""
        var mainNormal: [NSPoint]?
        var eqNormal: [NSPoint]?
        var playlistNormal: [NSPoint]?

        let lines = content.components(separatedBy: .newlines)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                currentSection = String(trimmed.dropFirst().dropLast()).lowercased()
            } else if trimmed.lowercased().hasPrefix("pointlist=") {
                let points = parsePointList(from: trimmed)

                switch currentSection {
                case "normal", "":
                    mainNormal = points
                case "equalizer":
                    eqNormal = points
                case "playlist":
                    playlistNormal = points
                default:
                    break
                }
            }
        }

        return WindowRegions(
            mainNormal: mainNormal,
            eqNormal: eqNormal,
            playlistNormal: playlistNormal
        )
    }
    
    private func parsePointList(from line: String) -> [NSPoint]? {
        guard let equalsIndex = line.firstIndex(of: "=") else { return nil }
        let pointsString = String(line[line.index(after: equalsIndex)...])
            .trimmingCharacters(in: .whitespaces)
        
        let values = pointsString.components(separatedBy: ",")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        
        guard values.count >= 2 && values.count % 2 == 0 else { return nil }
        
        var points: [NSPoint] = []
        for i in stride(from: 0, to: values.count, by: 2) {
            points.append(NSPoint(x: values[i], y: values[i + 1]))
        }
        
        return points
    }
    
    private func loadCursors(from directory: URL) -> [String: NSCursor] {
        // Load custom cursors from cursors/ subdirectory
        var cursors: [String: NSCursor] = [:]
        
        let cursorDir = directory.appendingPathComponent("cursors")
        guard FileManager.default.fileExists(atPath: cursorDir.path) else { return cursors }
        
        let cursorFiles = [
            "normal", "close", "titlebar", "mainmenu",
            "posbar", "volume", "eqslider", "eqnormal"
        ]
        
        for name in cursorFiles {
            let extensions = ["cur", "CUR", "ani", "ANI"]
            for ext in extensions {
                let url = cursorDir.appendingPathComponent("\(name).\(ext)")
                if let cursor = loadCursor(from: url) {
                    cursors[name] = cursor
                    break
                }
            }
        }
        
        return cursors
    }
    
    private func loadCursor(from url: URL) -> NSCursor? {
        return nil
    }
}
