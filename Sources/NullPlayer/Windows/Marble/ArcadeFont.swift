import AppKit

/// The games' lettering: Silkscreen, the pixel font the app comes with. Loaded here, not through a skin family's fonts:
/// Marble mode knows no family.
enum ArcadeFont {
    private static let descriptor: CTFontDescriptor? = BundleHelper.url(forResource: "Silkscreen-Regular", withExtension: "ttf", subdirectory: "Fonts")
        .flatMap { CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor] }?.first

    /// Its pixels are whole at multiples of 8.
    static func font(_ size: CGFloat) -> NSFont {
        descriptor.map { CTFontCreateWithFontDescriptor($0, size, nil) as NSFont } ?? .monospacedSystemFont(ofSize: size, weight: .heavy)
    }
}
