import Foundation

/// A feature that a product *edition* may choose not to support.
///
/// The full (default) edition supports everything. A downstream edition can
/// narrow the set by building with the `EDITION_CUSTOM` compilation condition
/// and supplying an `EditionPolicy` type (see `AppCapabilities.supports`).
///
/// Add cases here for any capability an edition might want to turn off. Keep
/// the cases named after the *feature*, not after any particular edition — this
/// enum is edition-agnostic on purpose.
enum AppFeature {
    case classicMode
    case modernMode
    case metalMode
    case winampModernMode
    case wmpSkinMode
    case audionFaceMode
    case soniqueSkinMode
    case aimpSkinMode
    case plexampSkinMode
    case cubeMode
    case compactWindowVisualsMenu

    /// Features under construction: in DEBUG builds only, until they are finished. Plexamp 5 skins
    /// until their Phase 2 closes (`docs/plexamp/phase-0-decision-record.md`).
    static let unreleased: Set<AppFeature> = [.plexampSkinMode]
}

/// Edition-agnostic capability seam.
///
/// This is the *only* place the app asks "does this edition support X?". The
/// default build answers "yes" to everything, so introducing the seam is inert
/// for the full edition. A downstream edition activates its own policy purely by
/// defining `EDITION_CUSTOM` and adding an `EditionPolicy` — upstream never needs
/// to know which edition that is.
enum AppCapabilities {
    static func supports(_ feature: AppFeature) -> Bool {
        #if !DEBUG
        if AppFeature.unreleased.contains(feature) { return false }
        #endif
        #if EDITION_CUSTOM
        return EditionPolicy.supports(feature)
        #else
        return true
        #endif
    }
}
