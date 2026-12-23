import CoreGraphics
import Foundation

/// The loading limits for AIMP skins (`.acs5`, `.acs4`, `.acs3`, `.acs4proj`, AIMP 2's `.acs`). Never relax one to make a
/// skin load; argue the threat instead. The format is reverse-engineered: see
/// `skills/aimp-skin-guide/reference/format.md`.
enum AIMPSkinPolicy {
    /// AM0002. Catalog 4K skins reach ~600 MB; the file is memory-mapped, not read.
    static let fileBytes = 1_024 * 1_024 * 1_024
    /// AM0003. Soot has 2,958 entries (five DPI variants of every image).
    static let entries = 32_768
    /// AM0005. One inflated entry, or a whole `.acs4` body. Technics SL-1200's body is 539 MB
    /// (high-resolution artwork in an `.acs4`), measured 2026-10-31.
    static let inflatedBytes = 1_024 * 1_024 * 1_024
    /// AM0005, per load: what reading every document, every picture's header and compiling every
    /// script may inflate together, counted from the sizes the container declares before a byte is
    /// inflated (a document once, however many references name it). Skins are compressed already, so a
    /// real one inflates to about its file size (`fileBytes`); 32,768 entries of 1 GiB each would
    /// otherwise each be inflated for their header.
    static let loadInflatedBytes = 2 * 1_024 * 1_024 * 1_024
    /// AM0006, per frame: animation filmstrips are wide by design (Vega MP-120's tape reel is
    /// 58,580 px of 182 px frames). Memory is AM0007's job.
    static let imageSide = 16_384
    /// AM0007: the most decoded pixels one image may have, 1 GB of RGBA; one over it does not load.
    static let decodedPixels = 256 * 1_024 * 1_024
    /// The decoded pixels a skin holds at once (`AIMPSkinPixelBudget`), 2 GB of RGBA. Pictures decode
    /// when first drawn and the least recently drawn go first, so a skin's pictures may sum past it
    /// (Mayak-203's 1.1 Gpx, alternative reels of which one set shows). It holds a whole playing frame:
    /// IZOT's reel, its shadow and its tape roll draw ~295 Mpx, and under `decodedPixels` each frame
    /// decoded them all again.
    static let residentPixels = 512 * 1_024 * 1_024
    /// The largest frame `AIMPSkinRenderer.frame` draws, in device pixels: each side, and the whole
    /// at most `decodedPixels`. The window holds a form to four times its natural size
    /// (`AIMPSkinSizing`), but the renderer is the engine's own entry and does not rely on it.
    static let frameSide = 32_768

    /// Whether a bitmap, or a loop over the columns, of `size` (a control's rect, which script and
    /// markup geometry let reach ±1,000,000) is within what a frame may draw: finite, each side at
    /// most `frameSide`, the whole at most `decodedPixels`. A control's mask is made at its full size.
    static func isDrawable(_ size: CGSize) -> Bool {
        let side = CGFloat(frameSide)
        return size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
            && size.width <= side && size.height <= side && size.width * size.height <= CGFloat(decodedPixels)
    }
    /// The most device pixels a form's frame may have to be drawn at a retina scale (`renderScale`): past
    /// it the frame draws at 1 (IZOT's 1558×1086 deck drew 16 fps at 2 and 30 at 1).
    static let maximumFramePixels: CGFloat = 4_000_000
    /// The font files one skin's shelf holds together (`AIMPSkinFonts.shelf`): M5's three families
    /// are a few MB, so a skin whose fonts sum past this is a bomb, not a type specimen. The ones past
    /// it are left out.
    static let fontBytes = 256 * 1_024 * 1_024
    /// AM0009. Nesting and node count of one binary or text XML document.
    static let xmlDepth = 256
    static let xmlNodes = 1_000_000
    /// AM0013, per load: the XML nodes every document and compiled script read together. Each is
    /// held to `xmlNodes`, but `Schema.xml` may list 32,768 forms, each read and kept.
    static let loadXMLNodes = 4_000_000
}

/// What a `.zip` of skins is held to before a byte of it is written (`AIMPSkinImporter.unzipSkins`):
/// the catalog ships each skin in one. Every entry of the zip counts towards `entries`; one skin is
/// held to the loader's own file limit, and every skin taken from it to 4 GiB. Past the 1 MiB floor,
/// a skin that expands more than 200 times is a bomb: skins are compressed already (zlib bodies,
/// XORed entries), so a real one hardly squashes (`.wmz` Amendment 1's floor and ratio, as Audion's).
/// An entry over `entryBytes` is AM0002, the rest AM0012.
extension SkinZipLimits {
    static let aimpSkins = SkinZipLimits(entries: AIMPSkinPolicy.entries, totalBytes: 4 * 1_024 * 1_024 * 1_024,
                                         entryBytes: UInt64(AIMPSkinPolicy.fileBytes),
                                         ratio: 200, ratioFloorBytes: 1 * 1_024 * 1_024)
}

/// How a window is measured where the skin does not say (`AIMPSkinRenderer.naturalSize`): AIMP's
/// own behaviour as the corpus shows it, not limits.
extension AIMPSkinPolicy {
    /// A texture at least this each way is a picture the window is sized by, not a tile (Technicss'
    /// whole-player `Deck`, RealPlayer 11's 210-px cover page); a 1-px gradient strip is a tile.
    static let pictureSide: CGFloat = 64
    /// The thinnest a bar's short side is: a 1-px gradient strip is a tile, not a bar (`isBar`).
    static let tileSide: CGFloat = 1
    /// A sizable main form with no picture opens at the least its docked parts allow when that is a
    /// window at least this each way (Unsquareable's).
    static let leastWindowSide: CGFloat = 64
    /// A playlist or library window leaves its list this tall (TASCAM CD-RW750's playlist under its
    /// cover-art panel); a list a pixel short of it, a rounded share, is left as it is.
    static let listRoom: CGFloat = 160
    /// The width a text of several lines is broken at when it does not wrap: past any skin's, so only
    /// its own line breaks break it.
    static let unwrapped: CGFloat = 100_000
    /// The inset a text of several lines is drawn in from each side of its box (`AIMPSkinPainter`).
    static let multilineInset: CGFloat = 4
    /// It grows toward that in a few steps, as panels may take the first growth, and no taller
    /// than three times its start or 800 px (a list in a fixed-height panel never grows).
    static let listGrowthSteps = 4
    static let listGrowthFactor: CGFloat = 3
    static let listGrowthCeiling: CGFloat = 800

    /// The scale a form's frame is drawn at: `wanted` (UI size times the screen's backing scale) capped at
    /// `cap`, and at 1 when the frame at that scale would pass `maximumFramePixels`. `canvas` is the
    /// whole canvas the frame is drawn over, not the part shown: that is what is rendered. Not at a scale
    /// in between, which resamples every picture: 13 fps at 1.54 on IZOT.
    static func renderScale(_ wanted: CGFloat, canvas: CGSize, cap: CGFloat) -> CGFloat {
        let scale = min(cap, max(1, wanted))
        return scale * scale * canvas.width * canvas.height > maximumFramePixels ? 1 : scale
    }

    /// Whether `image` is a picture a window is sized by (`pictureSide`).
    static func isPicture(_ image: AIMPSkinImage) -> Bool {
        image.hasPixels && image.frameSize.width >= pictureSide && image.frameSize.height >= pictureSide
    }

    /// Whether `image` is a bar a window with no picture is sized by: a picture's side one way, more
    /// than a 1-px tile the other (AimpModern's 596x25 Mini Player).
    static func isBar(_ image: AIMPSkinImage) -> Bool {
        let size = image.frameSize
        return image.hasPixels && max(size.width, size.height) >= pictureSide && min(size.width, size.height) > tileSide
    }
}

/// The stable `AM####` codes. Meaning is fixed once written; wording may improve.
enum AIMPSkinDiagnosticCode: String, Sendable {
    case notAnArchive = "AM0001"
    case fileTooLarge = "AM0002"
    case tooManyEntries = "AM0003"
    case entryOutOfBounds = "AM0004"
    case inflatedTooLarge = "AM0005"
    case imageTooLarge = "AM0006"
    case pixelBudgetExceeded = "AM0007"
    /// A warning: the entry is skipped.
    case entryUnreadable = "AM0008"
    case xmlMalformed = "AM0009"
    case noMainForm = "AM0010"
    /// An `ACS` container this engine does not read (an `ACSP` version other than 2 or 3).
    case unsupportedFormat = "AM0011"
    /// A `.zip` import past `SkinZipLimits.aimpSkins`, or a skin in it failing its CRC or size.
    case zipRejected = "AM0012"
    /// The documents and scripts a load reads hold more than `loadXMLNodes` together.
    case tooManyNodes = "AM0013"
    /// AIMP 5's own conversion of an older skin (its main form an `<item class="Item">`, the schema
    /// `AIMPNode.isAIMPConversion` sniffs, which no published skin uses): the original skin is the one
    /// to import.
    case aimpConversion = "AM0014"
}

/// One finding. A fatal one is thrown; warnings ride on the loaded skin.
struct AIMPSkinFinding: LocalizedError, Hashable, CustomStringConvertible, Sendable {
    let code: AIMPSkinDiagnosticCode
    let message: String

    init(_ code: AIMPSkinDiagnosticCode, _ message: String) {
        self.code = code
        self.message = message
    }

    var description: String { "[\(code.rawValue)] \(message)" }
    var errorDescription: String? { description }
}
