import AppKit

/// UI Size: the steps a window's scale can take, and which of them each controller family offers.
enum UIScaleLevel: String, Codable, CaseIterable {
    case p25 = "25"
    case p30 = "30"
    case p40 = "40"
    case p50 = "50"
    case p60 = "60"
    case p70 = "70"
    case p80 = "80"
    case p90 = "90"
    case p100 = "100"
    case p105 = "105"
    case p110 = "110"
    case p115 = "115"
    case p125 = "125"
    case p135 = "135"
    case p150 = "150"
    case p175 = "175"
    case p200 = "200"
    case p250 = "250"
    case p300 = "300"

    var percent: Int {
        Int(rawValue) ?? 100
    }

    var menuTitle: String {
        "\(percent)%"
    }

    /// The legacy `isDoubleSize` flag saved beside the level: set for any level but 100%, except the
    /// AIMP-only steps. A build from before them reads a level it does not know as 150% when the flag
    /// is set, so an AIMP deck saved at 25% would reopen there far larger than the screen; unset, it opens at 100%.
    var legacyDoubleSizeFlag: Bool { self != .p100 && !Self.smallSteps.contains(self) }

    /// Linear scale multiplier applied on top of Skin.scaleFactor.
    var scaleFactor: CGFloat {
        CGFloat(percent) / 100.0
    }

    /// The steps only a family that `offersSmallUISizes` has.
    private static let smallSteps: Set<UIScaleLevel> = [.p25, .p30, .p40, .p60, .p70, .p80]

    /// The levels every family but AIMP offers.
    private static let standardLevels = allCases.filter { !smallSteps.contains($0) }

    /// The levels the UI Size menu offers in `family`.
    static func levels(for family: PlayerUIControllerFamily) -> [UIScaleLevel] {
        family.offersSmallUISizes ? allCases : standardLevels
    }

    /// The scales `family`'s UI Size menu spans, from its smallest level to its largest: the bounds
    /// of a free scale (`WindowManager.setFreeUIScale`).
    static func scaleRange(for family: PlayerUIControllerFamily) -> ClosedRange<CGFloat> {
        let factors = levels(for: family).map(\.scaleFactor)
        return (factors.min() ?? 1)...(factors.max() ?? 1)
    }

    /// The level `family` offers within `tolerance` (a fraction of that level) of `factor`, if any:
    /// where a free-scale drag snaps.
    static func snapped(_ factor: CGFloat, in family: PlayerUIControllerFamily,
                        tolerance: CGFloat = 0.02) -> UIScaleLevel? {
        levels(for: family).first { abs($0.scaleFactor - factor) <= $0.scaleFactor * tolerance }
    }

    /// This level if `family` offers it, else the nearest one that it does: AIMP's 25% carried into
    /// a family without the small steps becomes 50%.
    func offered(by family: PlayerUIControllerFamily) -> UIScaleLevel {
        // Integer percent distances: factor distances tie inexactly (70 to 50 and 70 to 90 differ in the last bits).
        Self.nearest(among: Self.levels(for: family)) { abs($0.percent - self.percent) }
    }

    /// The level closest to an arbitrary multiplier, for a caller that thinks in factors rather
    /// than in menu entries — a `.wal` skin's `setScale`, whose configurator offers 100–300%. Ties
    /// go to the larger level; there is no "off the end" case, because the ends clamp.
    static func nearest(toScaleFactor factor: CGFloat) -> UIScaleLevel {
        nearest(among: standardLevels) { abs($0.scaleFactor - factor) }
    }

    /// The level with the smallest `distance`; a tie goes to the larger level.
    private static func nearest<Distance: Comparable>(among levels: [UIScaleLevel],
                                                      distance: (UIScaleLevel) -> Distance) -> UIScaleLevel {
        levels.min(by: {
            let (a, b) = (distance($0), distance($1))
            return a == b ? $0.scaleFactor > $1.scaleFactor : a < b
        }) ?? .p100
    }

    init?(storedRawValue: String) {
        switch storedRawValue {
        case "normal":
            self = .p100
        case "medium":
            self = .p125
        case "large":
            self = .p150
        default:
            self.init(rawValue: storedRawValue)
        }
    }
}

extension UIScaleLevel {
    /// This level, or the largest one at or above 100% below it that fits `size` (unscaled) into
    /// `area` — 100% when none does.
    func capped(fitting size: CGSize, into area: CGSize) -> UIScaleLevel {
        let fits = { (level: UIScaleLevel) in
            size.width * level.scaleFactor <= area.width && size.height * level.scaleFactor <= area.height
        }
        guard !fits(self) else { return self }
        return Self.allCases.last { $0.scaleFactor >= 1 && $0.scaleFactor <= scaleFactor && fits($0) } ?? .p100
    }
}
