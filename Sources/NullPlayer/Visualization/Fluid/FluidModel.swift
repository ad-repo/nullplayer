import Foundation
import simd

/// A pour's colours: index 0 is the base coat the canvas starts in, and pours cycle through all of
/// them. The presets of NullPlayer-Fluid; the last, Custom, holds colours the user chooses one by
/// one, and these are its defaults.
struct FluidPalette {
    let name: String
    let colors: [SIMD3<Float>]

    static let all: [FluidPalette] = [
        FluidPalette(name: "Ocean", colors: [[0.95, 0.95, 0.92], [0.05, 0.12, 0.35], [0.0, 0.5, 0.55], [0.25, 0.8, 0.8], [0.85, 0.65, 0.25]]),
        FluidPalette(name: "Sunset", colors: [[0.97, 0.92, 0.82], [0.6, 0.05, 0.12], [0.95, 0.45, 0.1], [1, 0.78, 0.25], [0.75, 0.15, 0.45]]),
        FluidPalette(name: "Galaxy", colors: [[0.03, 0.03, 0.06], [0.3, 0.1, 0.55], [0.1, 0.3, 0.85], [0.95, 0.95, 1], [0.95, 0.4, 0.7]]),
        FluidPalette(name: "Pastel", colors: [[0.97, 0.96, 0.94], [0.65, 0.9, 0.8], [1, 0.78, 0.65], [0.78, 0.7, 0.95], [0.6, 0.8, 0.97]]),
        FluidPalette(name: "Earth", colors: [[0.88, 0.8, 0.65], [0.6, 0.25, 0.1], [0.96, 0.95, 0.92], [0.45, 0.48, 0.2], [0.25, 0.15, 0.08]]),
        FluidPalette(name: "Neon", colors: [[0.03, 0.03, 0.05], [1, 0.1, 0.55], [0, 0.9, 1], [1, 0.92, 0.1], [0.97, 0.97, 0.97]]),
        FluidPalette(name: "Custom", colors: [[0.96, 0.95, 0.92], [0.06, 0.18, 0.3], [0.2, 0.6, 1], [0.64, 0.86, 1], [0.16, 0.17, 0.8]]),
    ]
    static let customIndex = all.count - 1

    /// The colours of palette `index`; Custom's are `custom`, the user's.
    static func colors(at index: Int, custom: [SIMD3<Float>]) -> [SIMD3<Float>] {
        index == customIndex ? custom : all[index].colors
    }

    /// The colour slots' names in the Colors menu.
    static func slotName(_ slot: Int) -> String { slot == 0 ? "Base Coat" : "Paint \(slot)" }
}

/// The surface the paint is shaded as.
enum FluidFinish: Int, CaseIterable {
    case plastic, mercury, aluminum

    /// Each finish's policy, read in one place.
    struct Look {
        let title: String
        let pass: FluidShaders.Pass
        /// Bump strength of the paint's relief.
        let relief: Float
        /// How far apart, in paint texels, the normal's height samples are: the metals' wider step
        /// rounds their edges, as surface tension does.
        let normalStep: Float
        /// How much the colour bands raise the surface. Mercury is one liquid, so none.
        let bandRelief: Float
        /// The metals are silver whatever the palette.
        let usesColours: Bool
    }

    var look: Look {
        switch self {
        case .plastic:
            return Look(title: "Plastic", pass: .plastic, relief: 18, normalStep: 1, bandRelief: 1, usesColours: true)
        case .mercury:
            return Look(title: "Mercury", pass: .mercury, relief: 12, normalStep: 3, bandRelief: 0, usesColours: false)
        case .aluminum:
            return Look(title: "Aluminum", pass: .aluminum, relief: 6, normalStep: 3, bandRelief: 0, usesColours: false)
        }
    }

    /// The finish the user picked, Plastic if none.
    static var saved: FluidFinish {
        FluidFinish(rawValue: UserDefaults.standard.integer(forKey: FluidEngine.finishKey)) ?? .plastic
    }
}

/// How hard the music pours and tilts: scales every pour's flow and the tilt.
enum FluidIntensity: Int, CaseIterable {
    case subtle, normal, strong, wild

    /// Each intensity's policy, read in one place.
    struct Look {
        let title: String
        /// Scales every pour's flow and the tilt.
        let scale: Float
    }

    var look: Look {
        switch self {
        case .subtle: return Look(title: "Subtle", scale: 0.5)
        case .normal: return Look(title: "Normal", scale: 1)
        case .strong: return Look(title: "Strong", scale: 1.5)
        case .wild: return Look(title: "Wild", scale: 2)
        }
    }

    /// The intensity the user picked, Normal if none.
    static var saved: FluidIntensity {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: FluidEngine.intensityKey) != nil else { return .normal }
        return FluidIntensity(rawValue: defaults.integer(forKey: FluidEngine.intensityKey)) ?? .normal
    }
}

/// One frame of one pour: a small disc where the stream lands, laying down palette colour `layer`
/// and cells, and a source of paint the flow carries outward.
struct FluidPourSplat {
    /// Texture coordinates, GL's bottom-left origin.
    var position: SIMD2<Float>
    /// The disc's radius, as a fraction of the frame's height.
    var radius: Float
    /// The palette colour landing now (wraps by the palette's size).
    var layer: Int
    /// Paint added: the flow's divergence at the disc, in sim texels per second.
    var source: Float
    /// 0…1: the share of the cell pattern's sites that open as cells.
    var cells: Float
    /// Picks this pour's cell pattern.
    var seed: Float
}
