import CoreGraphics
import CoreText
import Foundation
import os

/// A loaded AIMP skin: what the skin supplies, immutable, built off the main thread by
/// `AIMPSkinLoader`. Forms are trees of layout `item`s and `control`s
/// (`reference/layout.md`); `Schema.xml` is the resource repository they name textures, colours
/// and fonts through. Sendable: a window draws it on a background queue (`AIMPSkinFrameScheduler`).
struct AIMPSkin: Sendable {
    /// A form besides the main one: a skin's speakers, amplifier, equalizer unit, remote, playlist
    /// or library, in a window of its own unless a dock site holds it (`AIMPSkinDockSites`). Its info,
    /// lyrics and visualization frames are NullPlayer's own windows instead.
    struct Companion: Sendable {
        let name: String
        /// `DisplayName`, through the language strings.
        let title: String
        let initiallyVisible: Bool
        /// What the window holds, by its lists rather than its name (Akai GX-77's notepad playlist
        /// is `Win_1`).
        let role: Role
        /// False for a form the skin's dock site holds (`markupForms`, the AIMP 4 and 5 dialect), whatever
        /// its role: the skin draws it in that site only. Undocked, a form whose role NullPlayer keeps
        /// a window for is stood in for by that window (`AIMPSkinDataflow.standIn`).
        var ownWindow = true
        /// The form AIMP's equalizer action shows, which then stands for NullPlayer's equalizer
        /// window: an AIMP 3.0 skin's floating `EqualizerFrame` (Crysis 2 Nanosuite), whatever it
        /// holds. Other skins' stand for it by their band sliders (`AIMPSkinEqualizerPlace`).
        var standsForEqualizer = false
        /// Where `Schema.xml` opens it beside its master (`Placement`), when it says.
        var declaredPlacement: DeclaredPlacement?
        /// Which tabbed pages its window's least size counts (`AIMPSkinWindowMeasure`). `.shown`, set for the
        /// Mini Player alone as its companion is built, also holds the window to the page it shows.
        var leastPages: AIMPSkinLayout.LeastPages = .unlessOff
        /// The form it opens beside: the deck's, or the Mini Player's for its children
        /// (`TrayControlFlow`), which show with it (`AIMPSkinFormWindowMaterializer.update`). Nil for the
        /// Mini Player itself, which has no master: it opens in the deck's place.
        var master: String?
        /// Where it opens beside the deck when `Schema.xml` does not say: where the skin's layout puts
        /// it (AIMP 2's equalizer, right of the player), else from its name (`LSpeaker`,
        /// `SpeakerRightWindow`).
        let placement: Placement

        init(name: String, title: String, initiallyVisible: Bool, role: Role, placement: Placement? = nil,
             master: String? = AIMPFormRole.mainForm, declaredPlacement: DeclaredPlacement? = nil) {
            self.name = name
            self.title = title
            self.initiallyVisible = initiallyVisible
            self.role = role
            self.placement = placement ?? AIMPFormRole.side(ofForm: name)
            self.master = master
            self.declaredPlacement = declaredPlacement
        }
        /// A window of its own that `Schema.xml` opens on the deck's left or right (`AIMPSkinRenderer.naturalSize`).
        var opensBesideDeck: Bool {
            guard ownWindow, let side = declaredPlacement?.side else { return false }
            return side == .left || side == .right
        }

        /// Where its window (`size`) opens beside the deck's window (`deck`), in screen coordinates
        /// (y up): as `Schema.xml` declares, its offset times `scale`, else by `placement`: beside
        /// the deck tops level (a speaker taller than the deck bottoms level), below it or above it
        /// at its left edge.
        func origin(size: CGSize, beside deck: CGRect, scale: CGFloat) -> CGPoint {
            if let declared = declaredPlacement {
                let offset = declared.offset * scale, centred = deck.midX - size.width / 2
                switch declared.side {
                case .left: return CGPoint(x: deck.minX - size.width, y: deck.maxY - offset - size.height)
                case .right: return CGPoint(x: deck.maxX, y: deck.maxY - offset - size.height)
                case .above: return CGPoint(x: centred, y: deck.maxY + offset)
                case .below: return CGPoint(x: centred, y: deck.minY - offset - size.height)
                }
            }
            var origin: CGPoint
            switch placement {
            case .left: origin = CGPoint(x: deck.minX - size.width, y: deck.maxY - size.height)
            case .right: origin = CGPoint(x: deck.maxX, y: deck.maxY - size.height)
            case .above: origin = CGPoint(x: deck.minX, y: deck.maxY)
            case .below: origin = CGPoint(x: deck.minX, y: deck.minY - size.height)
            }
            // Beside it only: a speaker below or above stays clear of the deck.
            if AIMPFormRole.isSpeaker(name), size.height > deck.height, placement == .left || placement == .right { origin.y = deck.minY }
            return origin
        }

        /// Where AIMP puts the top-left of its canvas (`width` wide) beside the deck's canvas, whose
        /// top-left is at `deck` and which is `deckWidth` wide, in screen coordinates (y up), for a form
        /// declared left or right of it with margins: canvas on canvas, overlapping the deck's by the
        /// margin on the deck's side (`l` right of it, `r` left of it), `t` below its top. AIMP 5.40
        /// opens 155 of the 174 right-hand forms captured with their sizes so, to the pixel: an AIMP 3
        /// skin's equalizer, `[EquaForm] Extends` 14,11,14,0, 14 px over the deck, its drawn edge on
        /// the deck's; zero margins, canvas edge on canvas edge (CLN White's, 360 px right of its
        /// 360-px deck); left of the deck, Phantom DJ 1000's 236-px platter 233 px left of it, by its
        /// `r` 3. Nil for a form above or below, or with no `margins` written, which stand by their
        /// visible edges (`origin(size:beside:scale:)`).
        func canvasTopLeft(besideCanvasAt deck: CGPoint, deckWidth: CGFloat, width: CGFloat, scale: CGFloat) -> CGPoint? {
            guard let declared = declaredPlacement, let margins = declared.margins else { return nil }
            let top = deck.y - CGFloat(margins.top) * scale
            switch declared.side {
            case .right: return CGPoint(x: deck.x + deckWidth - CGFloat(margins.left) * scale, y: top)
            case .left: return CGPoint(x: deck.x - width + CGFloat(margins.right) * scale, y: top)
            case .above, .below: return nil
            }
        }

        enum Role: Sendable { case playlist, library, other }
        enum Placement: Sendable { case left, above, right, below }

        /// A form's `Placement` in `Schema.xml`: `value` the side of its master it opens on (0 left,
        /// 1 above, 2 right, 3 below), `margins` (l, t, r, b) its offsets. A window beside the master
        /// stands `margins.t` below the master's top (Vilma M-212C's right speaker, -626: level with
        /// the deck's bottom); one above or below is centred on it, `margins.b` or `margins.t` clear
        /// of it (K-2's open glass lid and Sharp GF-777's handle stand on the deck).
        /// `PreventExceedScreenEdges="0"` lets it open past the screen's edge: AIMP 5.40 opens Sharp
        /// GF-777's 2132-px antenna flush on its deck wherever the deck stands.
        struct DeclaredPlacement: Equatable, Sendable {
            let side: Placement
            /// Whether it is moved wholly onto the screen as it opens (the attribute's default).
            let keepsOnScreen: Bool
            /// `margins` as written (l, t, r, b); nil when it has none.
            let margins: AIMPSkinImage.Margins?

            /// Down from the master's top, for a window beside it; the gap to it, above or below.
            var offset: CGFloat {
                guard let margins else { return 0 }
                return CGFloat(side == .above ? margins.bottom : margins.top)
            }

            init(side: Placement, keepsOnScreen: Bool = true, margins: AIMPSkinImage.Margins?) {
                self.side = side
                self.keepsOnScreen = keepsOnScreen
                self.margins = margins
            }

            init?(_ node: AIMPNode?) {
                guard let node, let value = node["value"].flatMap(Int.init) else { return nil }
                let sides: [Placement] = [.left, .above, .right, .below]
                guard sides.indices.contains(value) else { return nil }
                let m = AIMPNode.numbers(node["margins"] ?? "")
                self.init(side: sides[value], keepsOnScreen: node["PreventExceedScreenEdges"] != "0",
                          margins: m.count == 4 ? .init(left: m[0], top: m[1], right: m[2], bottom: m[3]) : nil)
            }
        }
    }

    /// Where `resource(_:in:links:)` ends.
    struct ResourceResolution {
        /// The name reached.
        let id: String
        /// Its `Resource`, nil where the name is no resource (an image entry named directly, a font
        /// of AIMP's own theme).
        let entry: AIMPSkinResource.Entry?
        /// Each `Resource` passed on the way, the last first-named (a font's own settings override
        /// the one it names: Tascam Fireone's `Skin.Fonts.Header.SelectedFocused`,
        /// `Skin.Fonts.Common.Title` in white).
        let chain: [AIMPSkinResource.Entry]
    }

    let archive: AIMPSkinArchive
    let companions: [Companion]
    /// `Schema.xml`'s resources by `ID`.
    let resources: [String: AIMPSkinResource]
    /// The `.lng` strings for `@Lng:N;` captions: the user's language over English (`AIMPSkinLanguage`).
    let strings: [String: String]
    /// Decoded images by lowercased entry name; DPI variants (`-120`, `-144`…) are left out.
    let images: [String: AIMPSkinImage]
    /// What `images` decode within, one budget for the skin (`AIMPSkinPixelBudget`).
    let pixelBudget: AIMPSkinPixelBudget
    let findings: [AIMPSkinFinding]
    /// Every script, compiled once as the skin loads (off the main thread): scripts run every
    /// frame while playing.
    let scripts: AIMPSkinScript.Library
    /// What the forms and `Schema.xml` declare, by name, built as the skin loads.
    let index: AIMPSkinIndex
    /// The fonts the skin ships, for its own text alone: its layout and its painter's canvas pass
    /// them to the font resolver (`AIMPSkinFont.ctFont(on:)`).
    let fontShelf: AIMPSkinFonts.Shelf?
    /// Covers blurred for a `CoverArtDisplay`'s `BlurLevel`, kept while the skin is.
    let blurredCovers = AIMPSkinBlurredCovers()
    /// Each window's natural size, by form name (the main form's is ""), measured as the skin loads.
    fileprivate(set) var naturalSizes: [String: CGSize] = [:]

    /// The natural size of form `name` (nil: the main form).
    func naturalSize(form name: String?) -> CGSize? { naturalSizes[name ?? ""] }
    /// For each form the user sizes, whether anything it shows at the start takes its height
    /// (`AIMPSkinRenderer.collapsedHeight`), measured as the skin loads.
    fileprivate(set) var startStretching: [String: Bool] = [:]

    var name: String { archive.name }

    /// The companions that hold `role`'s list (or none of them, for `.other`), docked or not.
    func companions(_ role: Companion.Role) -> [Companion] { companions.filter { $0.role == role } }

    /// The skin's Mini Player (`AIMPFormRole.miniPlayerForm`), in a window of its own, if it has one.
    var miniPlayer: Companion? { companions.first { $0.name == AIMPFormRole.miniPlayerForm && $0.ownWindow } }

    /// The tabbed-page policy every layout of `formName` is measured and placed by: its companion's, else the default.
    func leastPages(form formName: String?) -> AIMPSkinLayout.LeastPages {
        companions.first { $0.name == formName }?.leastPages ?? .unlessOff
    }

    /// Whether `name` is a child of the Mini Player (its `master` is `TrayControl`), shown with it.
    func isMiniPlayerChild(_ name: String) -> Bool {
        companions.contains { $0.name == name && $0.master == AIMPFormRole.miniPlayerForm }
    }

    /// The resource `reference` names, through its aliases: `links` a script repointed, read before
    /// the skin's own, and a `Resource` holding no value that names another resource, by `link`
    /// (Vega MP-120's `Skin.BodyFace_` → `Skin.BodyFace_4`, its cassette sticker) or by `ID` (Soot's
    /// `clrTintFAB` → `clrTintFAB.D`). One resolver for images, colours and fonts.
    static func resource(_ reference: String?, in resources: [String: AIMPSkinResource], links: [String: String] = [:])
        -> ResourceResolution? {
        guard var name = reference, !name.isEmpty else { return nil }
        var chain: [AIMPSkinResource.Entry] = []
        // Every redirect is followed to the end of its chain, however long; one that comes back to a
        // name already passed is a loop, and names nothing. Most chains are a step or two: the names
        // passed are only kept from the eighth on.
        var passed: Set<String> = [], steps = 0
        while true {
            steps += 1
            if steps > 8, !passed.insert(name).inserted { return nil }
            if let link = links[name] {
                name = link
                continue
            }
            // Gathered first-named first, and turned once on the way out: a long chain is not
            // shifted along at every step.
            guard let entry = resources[name]?.entry else { return ResourceResolution(id: name, entry: nil, chain: chain.reversed()) }
            chain.append(entry)
            // One naming itself is itself (M5's `Skin.Fonts.Buttons.Dark`).
            guard !entry.holdsValue, let alias = entry.alias, alias != name else {
                return ResourceResolution(id: name, entry: entry, chain: chain.reversed())
            }
            name = alias
        }
    }

    /// The image a skin, texture or resource reference names (`resource(_:in:links:)`): the entry
    /// is the resource's `value`, else the name itself, as `<name>.img` or `<name>Resource.img`
    /// (`.acs4`'s naming). `links` are aliases a script repointed.
    func image(_ reference: String?, links: [String: String] = [:]) -> AIMPSkinImage? {
        guard let resolved = Self.resource(reference, in: resources, links: links) else { return nil }
        let entry = resolved.entry
        let name = entry?.value.flatMap { $0.isEmpty ? nil : $0 } ?? resolved.id
        guard let image = images[(name + ".img").lowercased()] ?? images[(name + "Resource.img").lowercased()] else { return nil }
        // A texture resource coloured by a colour resource (`AllowColoration`, `ColorID`), through
        // the theme's aliases: M5's panels and windows, light or dark. One that names another to colour
        // it colours it too, the first named first: Soot's `texSeparatorMainVert` is its plain
        // `texSeparatorVert` in `clrSeparatorMain` (light grey in its light scheme, in AIMP 5.40).
        // The one that allows it need not be the one that names the colour: the rule in Soot's settings
        // allows it on `texSeparatorHorz` and names `clrBackgroundTop` on the texture linked to that.
        // Reversed, `chain` is first-named first: the requested resource's colour wins.
        let named = resolved.chain.reversed()
        if named.contains(where: \.allowsColoration), let id = named.lazy.compactMap(\.colorID).first,
           let argb = Self.color(id, in: resources, links: links) {
            return image.tinted(argb)
        }
        return image
    }

    /// A `TACLResourceColor` by `ID`, as ARGB, through its aliases (`resource(_:in:links:)`).
    /// `clrNone` and unknown IDs are nil.
    static func color(_ reference: String?, in resources: [String: AIMPSkinResource], links: [String: String] = [:]) -> UInt32? {
        guard let argb = Self.resource(reference, in: resources, links: links)?.entry?.number else { return nil }
        return UInt32(truncatingIfNeeded: argb)
    }

    /// A `Color` property's ARGB (`AIMPSkinColor`), through the resource aliases a script repointed.
    func color(_ color: AIMPSkinColor?, links: [String: String] = [:]) -> UInt32? {
        switch color {
        case .argb(let argb): return argb
        case .resource(let name): return Self.color(name, in: resources, links: links)
        case nil: return nil
        }
    }
}

/// Artwork blurred by a `CoverArtDisplay`'s `BlurLevel` (Soot's backdrop): the same cover blurs the
/// same way every frame, so the last few are kept, one set per skin (`AIMPSkinCache`).
final class AIMPSkinBlurredCovers: Sendable {
    private let made = AIMPSkinCache<Key, Blurred>(limit: 4)

    /// A cover by identity: the entry holds the cover, so no other picture takes its identity while
    /// the entry is kept.
    private struct Key: Hashable, Sendable {
        let cover: ObjectIdentifier
        let level: Double
    }

    private struct Blurred: Sendable {
        let cover: CGImage
        let image: CGImage?
    }

    /// `cover` at `level`, as `blur` makes it, made once.
    func image(_ cover: CGImage, level: Double, blur: () -> CGImage?) -> CGImage? {
        made.value(Key(cover: ObjectIdentifier(cover), level: level)) { Blurred(cover: cover, image: blur()) }.image
    }
}

enum AIMPSkinLoader {
    /// The suffixes of a picture's DPI variants (`Meter-120`); any other number is the picture's own
    /// name (`Meter-2`).
    static let dpiSuffixes: Set<String> = ["120", "144", "168", "192"]

    /// The production entry point: leaves the caller's executor before the file is touched, for a
    /// thread with the stack a skin's layout needs (`AIMPSkinWorker`).
    static func load(file: URL) async throws -> AIMPSkin {
        try await AIMPSkinWorker.runOnDeepStack { try load(contentsOf: file) }
    }

    static func load(contentsOf file: URL) throws -> AIMPSkin {
        guard let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else {
            throw AIMPSkinFinding(.notAnArchive, "'\(file.lastPathComponent)' cannot be read.")
        }
        guard size <= AIMPSkinPolicy.fileBytes else {
            throw AIMPSkinFinding(.fileTooLarge, "\(size) bytes, more than \(AIMPSkinPolicy.fileBytes).")
        }
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else {
            throw AIMPSkinFinding(.notAnArchive, "'\(file.lastPathComponent)' cannot be read.")
        }
        return try load(data: data)
    }

    /// Which reader a skin's forms take, decided once from its archive: AIMP 4 and 5's markup forms
    /// (`AIMPMainForm.xml`, whatever the container), AIMP 3.0's `main.ini` and layout
    /// (`AIMPSkinAIMP3`), or AIMP 2's `main.ini` in an `ACSP` container (`AIMPSkinAIMP2`).
    private enum Generation {
        case markup(AIMPNode)
        case aimp3(INIFile)
        case aimp2(INIFile)

        var isMarkup: Bool { if case .markup = self { true } else { false } }
        var isAIMP2: Bool { if case .aimp2 = self { true } else { false } }
    }

    /// `languages`: the preferred languages, most wanted first, that `@Lng:N;` captions are read in.
    static func load(data: Data, languages: [String] = Locale.preferredLanguages) throws -> AIMPSkin {
        let archive = try AIMPSkinArchive.read(data)
        let dialect = AIMPSkinDialect(archive)
        // Every document is read through one reader, which keeps what does not read as a finding.
        let documents = AIMPSkinDocuments(archive)
        let generation = try readerGeneration(of: archive, documents: documents)
        let strings = AIMPSkinLanguage.strings(in: documents, preferred: languages)
        try documents.checkBudget()
        let fontShelf = loadFonts(archive, documents: documents)
        let budget = AIMPSkinPixelBudget()
        var images = try loadImages(archive, generation: generation, documents: documents, budget: budget)
        var scriptFindings: [AIMPSkinFinding] = []
        let scripts = try AIMPSkinScript.Library(archive, inflated: &documents.inflated, nodes: &documents.nodes,
                                                 findings: &scriptFindings)
        scriptFindings.forEach(documents.record)
        let companions: [AIMPSkin.Companion], resources: [String: AIMPSkinResource], index: AIMPSkinIndex
        (companions, resources, index) = try readForms(generation, documents: documents, images: &images,
                                                       strings: strings, dialect: dialect)
        // A form read past the load's budget is not left out: the skin does not load.
        try documents.checkBudget()
        let skin = AIMPSkin(archive: archive, companions: companions, resources: resources,
                            strings: strings, images: images, pixelBudget: budget, findings: documents.findings, scripts: scripts, index: index,
                            fontShelf: fontShelf)
        return measured(skin)
    }

    /// Which reader the skin's forms take, from its archive: AIMP 2's `ACSP` package, AIMP 3.0's
    /// `main.ini` (an archive with a `main.ini` and no `AIMPMainForm.xml`), else AIMP 4 and 5's markup
    /// form, which must read and not be AIMP's own conversion.
    private static func readerGeneration(of archive: AIMPSkinArchive, documents: AIMPSkinDocuments) throws -> Generation {
        // An AIMP 3.0 skin has no form documents: its form is read from its layout and `main.ini` once
        // the pictures it is sized by are read (`AIMPSkinAIMP3`).
        if let ini = archive.mainINI {
            return archive.format == .acsp ? .aimp2(ini) : .aimp3(ini)
        }
        let main = try documents.throwing(AIMPFormRole.mainForm + ".xml", missing: "The skin has no AIMPMainForm.", documents.node)
        if main.isAIMPConversion {
            throw AIMPSkinFinding(.aimpConversion, "This is AIMP's own converted copy of an older skin. Import the original skin file instead.")
        }
        return .markup(main)
    }

    /// The fonts it ships (M5's Segoe Fluent Icons, Poppins and Segoe UI), for the faces it names,
    /// in name order: which file names a family is the same every load. The shelf holds every
    /// file it is given, so they are held to `AIMPSkinPolicy.fontBytes` together; the ones past it are left out.
    private static func loadFonts(_ archive: AIMPSkinArchive, documents: AIMPSkinDocuments) -> AIMPSkinFonts.Shelf? {
        var fontBytes = 0
        return AIMPSkinFonts.shelf(archive.entries.sorted { $0.key < $1.key }
            .filter { $0.key.hasSuffix(".ttf") || $0.key.hasSuffix(".otf") }
            .compactMap { entry -> Data? in
                guard fontBytes + entry.value.declaredSize <= AIMPSkinPolicy.fontBytes else { return nil }
                do {
                    let data = try archive.payload(entry.value)
                    fontBytes += data.count
                    return fontBytes <= AIMPSkinPolicy.fontBytes ? data : nil
                } catch {
                    // A font that does not inflate is left out, and said so (`AM0008`).
                    documents.record(error as? AIMPSkinFinding ?? AIMPSkinFinding(.entryUnreadable, "\(entry.key): \(error)"))
                    return nil
                }
            })
    }

    /// The pictures, read from their headers here and decoded when first drawn, within one budget of
    /// resident pixels (`AIMPSkinPixelBudget`). DPI variants end in -120, -144, -168, -192. Older skins
    /// name the same pictures `.myimg` (Sony TC-MR2), AIMP 3.0's BMP skins `.bmp`, cut as `main.ini`
    /// says; each is filed as `.img`, which wins, then `.myimg`.
    private static func loadImages(_ archive: AIMPSkinArchive, generation: Generation, documents: AIMPSkinDocuments,
                                   budget: AIMPSkinPixelBudget) throws -> [String: AIMPSkinImage] {
        // AIMP 2's bitmaps are laid out as its form is read (`AIMPSkinAIMP2.layOut`).
        let layouts: [String: AIMPSkinImage.Layout]
        if case .aimp3(let ini) = generation { layouts = AIMPSkinAIMP3.bitmapLayouts(ini) } else { layouts = [:] }
        var images: [String: AIMPSkinImage] = [:]
        for (name, entry) in archive.entries.sorted(by: { $0.key < $1.key }) {
            guard let ext = [".img", ".myimg", ".bmp"].first(where: name.hasSuffix), ext != ".bmp" || !generation.isMarkup else { continue }
            let stem = String(name.dropLast(ext.count))
            if ext != ".img", archive.entries[stem + ".img"] != nil { continue }
            if ext == ".bmp", archive.entries[stem + ".myimg"] != nil { continue }
            if let dash = stem.lastIndex(of: "-"), Self.dpiSuffixes.contains(String(stem[stem.index(after: dash)...])) { continue }
            documents.inflated += entry.declaredSize
            guard documents.inflated <= AIMPSkinPolicy.loadInflatedBytes else {
                throw AIMPSkinFinding(.inflatedTooLarge, "The pictures inflate past \(AIMPSkinPolicy.loadInflatedBytes) bytes.")
            }
            do {
                let payload = try archive.payload(entry)
                let source = { try archive.payload(entry) }
                let image = ext == ".bmp"
                    ? try AIMPSkinImage(bitmap: payload, name: entry.name, layout: layouts[stem] ?? .init(), budget: budget, source: source)
                    : try AIMPSkinImage(payload, name: entry.name, budget: budget, source: source)
                // AIMP 2's are cut into frames as its form is read: their frames are checked then.
                if !generation.isAIMP2, let finding = Self.oversized(image, name: entry.name) {
                    documents.record(finding)
                    continue
                }
                guard image.width * image.height <= AIMPSkinPolicy.decodedPixels else {
                    throw AIMPSkinFinding(.pixelBudgetExceeded,
                                          "\(entry.name) alone has \(image.width * image.height) pixels, more than \(AIMPSkinPolicy.decodedPixels).")
                }
                images[stem + ".img"] = image
            } catch let finding as AIMPSkinFinding where finding.code == .entryUnreadable {
                documents.record(finding)
            }
        }
        return images
    }

    /// The forms, read by the generation's reader into the index. The pictures are `images`, given in
    /// and replaced only by AIMP 2's reader, which cuts its own from its form.
    private static func readForms(_ generation: Generation, documents: AIMPSkinDocuments, images: inout [String: AIMPSkinImage],
                                  strings: [String: String], dialect: AIMPSkinDialect)
        throws -> ([AIMPSkin.Companion], [String: AIMPSkinResource], AIMPSkinIndex) {
        switch generation {
        case .markup(let mainForm):
            let read = Self.markupForms(mainForm, documents: documents, strings: strings, dialect: dialect)
            return (read.companions, read.resources, read.index)
        case .aimp2(let ini):
            let (index, companions, cut) = try AIMPSkinAIMP2(documents: documents, ini: ini, images: images, strings: strings)
                .read(dialect: dialect)
            images = cut
            // Left out after `read`, which already laid the form out from the picture: its controls keep
            // the picture's name, and a lookup of it finds nothing, as for a picture never loaded.
            for (name, image) in cut.sorted(by: { $0.key < $1.key }) {
                guard let finding = Self.oversized(image, name: name) else { continue }
                documents.record(finding)
                images[name] = nil
            }
            return (companions, [:], index)
        case .aimp3(let ini):
            let (index, companions) = try AIMPSkinAIMP3.read(documents, ini: ini, images: images, strings: strings, dialect: dialect)
            return (companions, [:], index)
        }
    }

    /// Each window's natural size and whether a sizable form stretches down, measured with trial frames
    /// here, off the main thread, rather than when the window shows the skin.
    private static func measured(_ base: AIMPSkin) -> AIMPSkin {
        var skin = base
        // The main form, then each companion: a key is `nil` for the main form.
        let forms: [String?] = [nil] + skin.companions.map(\.name)
        // A schema listing one form twice must not trap here: the first measure is kept.
        skin.naturalSizes = Dictionary(forms.compactMap { form in
            AIMPSkinRenderer.naturalSize(skin, form: form).map { (form ?? "", $0) }
        }, uniquingKeysWith: { first, _ in first })
        skin.startStretching = Dictionary(forms.compactMap { form in
            guard skin.index.sizing[form ?? ""]?.edge != nil, let item = skin.index.form(form) else { return nil }
            return (form ?? "", AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()), form: form).stretchesDown(item))
        }, uniquingKeysWith: { first, _ in first })
        return skin
    }

    /// AM0006, when `image`'s frames pass `imageSide` either way: the picture is left out and the skin
    /// loads, as AIMP opens JD_Vifaru with a 1×85,536 px one.
    private static func oversized(_ image: AIMPSkinImage, name: String) -> AIMPSkinFinding? {
        let frame = image.frameSize
        guard max(frame.width, frame.height) > CGFloat(AIMPSkinPolicy.imageSide) else { return nil }
        return AIMPSkinFinding(.imageTooLarge, "\(name) has \(Int(frame.width))×\(Int(frame.height)) frames: left out.")
    }

    /// A skin's XML forms and `Schema.xml`: the windows beside the main form, the resources, and the
    /// index of them all.
    private static func markupForms(_ mainForm: AIMPNode, documents: AIMPSkinDocuments, strings: [String: String],
                                    dialect: AIMPSkinDialect)
        -> (companions: [AIMPSkin.Companion], resources: [String: AIMPSkinResource], index: AIMPSkinIndex) {
        let schema = documents.node("Schema.xml")
        var resources: [String: AIMPSkinResource] = [:]
        for item in schema?.child("properties")?.child("resources")?.children("item") ?? [] {
            let properties = item.named
            if let id = properties["ID"]?["value"] { resources[id] = AIMPSkinResource(properties) }
        }
        var companions: [AIMPSkin.Companion] = []
        // Each companion's form, the first of a name.
        var forms: [String: AIMPNode] = [:]
        // `Schema.xml` lists the forms; the ones NullPlayer has its own window for stay out, and so
        // does TC-MR2's `Menu`, a popup its MENU key stands in for with NullPlayer's. The skin's own
        // playlist window opens, over NullPlayer's playlist. A library form never opens as a window:
        // NullPlayer's library window serves, and its items are `unopened`, so keys bound to it are
        // inert. A dock site may still hold one in the deck (below).
        // A skin's own cover window (Tascam CD-RW2000's, AIMP-Cassette's) has no NullPlayer twin: it opens.
        // A form the schema lists twice opens once, as its first declaration says.
        // The Mini Player has no master and starts hidden: it shows only in the deck's place
        // (`AIMPSkinMainWindowController.updateCompanionVisibility`). Its own children (Red House's
        // `TrayControlFlow`) open beside it, whatever their role.
        for entry in schema?.child("forms")?.children("form") ?? [] {
            guard let name = entry["name"], forms[name] == nil else { continue }
            let formRole = AIMPFormRole(name)
            let isMiniPlayer = formRole == .miniPlayer
            let master = entry["master"]
            let opens = isMiniPlayer || (master == AIMPFormRole.mainForm && !formRole.isNullPlayers) || master == AIMPFormRole.miniPlayerForm
            guard opens, let form = documents.node(name + ".xml") else { continue }
            let props = entry.properties.mapValues { $0["value"] ?? "" }
            let role = Self.role(of: form)
            if role == .library { continue }  // see above
            let title = props["DisplayName"].map { AIMPSkinLanguage.expanded($0, strings: strings) } ?? AIMPFormRole.title(ofForm: name, role: role)
            var companion = AIMPSkin.Companion(name: name, title: title,
                                               initiallyVisible: props["InitialVisible"] != "False" && !isMiniPlayer, role: role)
            companion.declaredPlacement = .init(entry.properties["Placement"])
            companion.master = isMiniPlayer ? nil : master
            if isMiniPlayer { companion.leastPages = .shown }
            companions.append(companion)
            forms[name] = form
        }
        // A dock site may hold one of the forms NullPlayer has its own window for (Acubens'
        // visualization and file info): it joins the companions, shown only while docked, standing
        // for NullPlayer's playlist or library as its lists say. A form named as the schema names it
        // but spelt otherwise (`playlistframe`) is that companion: documents are found without
        // regard to case, and so is it.
        let sites = AIMPSkinDockSites.sites(in: mainForm) { name in
            if let form = forms[name] { return (name, form) }
            if let known = forms.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame }) { return (known.key, known.value) }
            guard let form = documents.node(name + ".xml") else { return nil }
            let role = Self.role(of: form)
            // It starts shown or hidden as `Schema.xml` says, docked or not: Telos's lyrics column
            // (`LyricsForm`, `InitialVisible` False) stays closed until its key opens it, as AIMP
            // 5.40 opens the 523-px player; shown, it widened the window by 293 px and showed its
            // playing backdrop once a track played.
            let entry = schema?.child("forms")?.children("form").first {
                $0["name"]?.caseInsensitiveCompare(name) == .orderedSame
            }
            // Named as `Schema.xml` names it, whatever the site spells: the dock lookups are exact.
            let spelt = entry?["name"] ?? name
            var companion = AIMPSkin.Companion(name: spelt, title: AIMPFormRole.title(ofForm: spelt, role: role),
                                               initiallyVisible: entry?.properties["InitialVisible"]?["value"] != "False", role: role)
            companion.ownWindow = false
            companions.append(companion)
            forms[spelt] = form
            return (spelt, form)
        }
        let companionNames = Set(companions.map(\.name))
        let unopened = (schema?.child("forms")?.children("form") ?? []).compactMap { entry -> (name: String, form: AIMPNode?)? in
            guard let name = entry["name"], name != AIMPFormRole.mainForm, !companionNames.contains(name) else { return nil }
            return (name, documents.node(name + ".xml"))
        }
        let index = AIMPSkinIndex(main: mainForm, companions: companions, forms: forms, schema: schema, sites: sites,
                                  resources: resources, strings: strings, unopened: unopened, dialect: dialect)
        return (companions, resources, index)
    }

    /// What a form stands for by the lists it holds: NullPlayer's library, its playlist, or neither.
    static func role(of form: AIMPNode) -> AIMPSkin.Companion.Role {
        let links = Set(form.descendants().compactMap { $0["link"] })
        return links.contains("MLTable") || links.contains("MLGroupingTree") ? .library : links.contains("Playlist") ? .playlist : .other
    }
}
