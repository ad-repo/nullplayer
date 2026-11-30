import Foundation

/// What the cube remembers between launches: the six skins, the size and the face in front.
enum CubeState {
    private static let skinsKey = "cubeFaceSkins"
    private static let sizeKey = "cubeSize"
    private static let frontKey = "cubeFront"
    private static let idleRotationKey = "cubeIdleRotation"
    private static let browseModesKey = "cubeBrowseModes"

    /// Six ClassicPro skins from the corpus, in face order, used until the user picks.
    static let defaultSkinNames = ["2222-cPro__Bento", "cPro__cMP12_1", "cPro__Royale_XP",
                                   "cPro__FlaT", "cPro__Steam_1_1_1_1", "cPro__Classix"]

    /// The skin on each face, in face order: the user's picks, or the defaults until there are any.
    /// A face whose skin is not installed gets another installed ClassicPro skin (`filling`).
    static var faceSkinNames: [String] {
        get {
            let saved = UserDefaults.standard.stringArray(forKey: skinsKey) ?? []
            return filling(saved.count == CubeFace.allCases.count ? saved : defaultSkinNames,
                           from: CubeWindowController.classicProSkins().map(\.name))
        }
        set { UserDefaults.standard.set(newValue, forKey: skinsKey) }
    }

    /// `names` with every name `installed` lacks replaced: first by the installed ones no face has,
    /// then by the installed ones again in turn, so a single skin fills every face. Kept unchanged
    /// when nothing is installed.
    static func filling(_ names: [String], from installed: [String]) -> [String] {
        guard !installed.isEmpty else { return names }
        let unused = installed.filter { !names.contains($0) }
        var next = 0
        return names.map { name in
            guard !installed.contains(name) else { return name }
            defer { next += 1 }
            return next < unused.count ? unused[next] : installed[(next - unused.count) % installed.count]
        }
    }

    static var size: CubeSize? {
        get {
            guard let values = UserDefaults.standard.array(forKey: sizeKey) as? [Double], values.count == 3
            else { return nil }
            return CubeSize(width: values[0], height: values[1], depth: values[2])
        }
        set {
            UserDefaults.standard.set(newValue.map { [Double($0.width), Double($0.height), Double($0.depth)] },
                                      forKey: sizeKey)
        }
    }

    /// The cube turns on its own once nobody has touched the machine for a while, at this speed.
    static var idleRotation: CubeIdleRotation {
        get { CubeIdleRotation(rawValue: UserDefaults.standard.integer(forKey: idleRotationKey)) ?? .off }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: idleRotationKey) }
    }

    /// The library's browse mode (`LibraryBrowseMode` raw value, Artists…Data) each face last showed,
    /// in face order; -1 for a face that has not shown it. The browser is the cube's one view, so a
    /// face's own mode is put back when it comes to the front.
    static var browseModes: [Int] {
        get {
            let saved = UserDefaults.standard.array(forKey: browseModesKey) as? [Int] ?? []
            return saved.count == CubeFace.allCases.count ? saved : Array(repeating: -1, count: CubeFace.allCases.count)
        }
        set { UserDefaults.standard.set(newValue, forKey: browseModesKey) }
    }

    static var front: CubeFace {
        get { CubeFace(rawValue: UserDefaults.standard.integer(forKey: frontKey)) ?? .front }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: frontKey) }
    }
}

/// Idle Rotation's speeds.
enum CubeIdleRotation: Int, CaseIterable {
    case off, verySlow, slow, medium

    var title: String {
        switch self {
        case .off: return "Off"
        case .verySlow: return "Very Slow"
        case .slow: return "Slow"
        case .medium: return "Medium"
        }
    }

    /// Radians a second: a quarter turn in about a minute, fifteen seconds and five.
    var rate: Double {
        switch self {
        case .off: return 0
        case .verySlow: return 0.025
        case .slow: return 0.1
        case .medium: return 0.3
        }
    }
}
