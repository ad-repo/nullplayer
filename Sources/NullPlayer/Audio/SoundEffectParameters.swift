import Foundation

/// One setting of a sound effect that turns through a range: what an effect's window draws as a row
/// and the `effects` MCP tool sets by `id`. Values are in display units (%, ms, Hz); `scale` turns one
/// into the stored value. The one table of ranges: the kernel's line is 40 ms and its feedback stops
/// at 0.9 (`ModulatedDelayKernel`), so no range here reaches past either.
struct SoundEffectParameter {
    let id: String
    let title: String
    let unit: String
    let range: ClosedRange<Double>
    /// Display units per stored unit: 100 for a percentage, 1000 for milliseconds.
    let scale: Double
    /// A stepper's click.
    let step: Double
    let fractionDigits: Int
    /// A slider that spreads its range evenly in ratio rather than in steps: 0.05–0.5 Hz gets as
    /// much of the slider as 0.5–5 Hz.
    var logarithmic = false
    let keyPath: WritableKeyPath<SoundEffectSettings, Double>

    func value(in settings: SoundEffectSettings) -> Double { settings[keyPath: keyPath] * scale }

    /// Sets `value`, clamped to the range.
    func set(_ value: Double, in settings: inout SoundEffectSettings) {
        settings[keyPath: keyPath] = min(range.upperBound, max(range.lowerBound, value)) / scale
    }

    func format(_ value: Double) -> String {
        String(format: "%.\(fractionDigits)f", value) + (unit == "%" ? "%" : " \(unit)")
    }

    // A slider's position for a value and back: the value itself, or its logarithm.
    var sliderRange: ClosedRange<Double> {
        logarithmic ? log(range.lowerBound)...log(range.upperBound) : range
    }
    func sliderPosition(_ value: Double) -> Double { logarithmic ? log(max(value, range.lowerBound)) : value }
    func value(atSliderPosition position: Double) -> Double { logarithmic ? exp(position) : position }
}

extension SoundEffect {
    /// Its settings that turn, Mix first. The reverb's room is a choice, not a range, so it is not here.
    var parameters: [SoundEffectParameter] {
        let mix = SoundEffectParameter(id: "mix", title: "Mix", unit: "%", range: 1...100, scale: 100, step: 1,
                                       fractionDigits: 0, keyPath: \.[mixOf: self])
        func feedback(_ path: WritableKeyPath<SoundEffectSettings, Double>) -> SoundEffectParameter {
            SoundEffectParameter(id: "feedback", title: "Feedback", unit: "%", range: 0...90, scale: 100, step: 1,
                                 fractionDigits: 0, keyPath: path)
        }
        func sweep(_ path: WritableKeyPath<SoundEffectSettings, SoundEffectSettings.Sweep>,
                   depth: ClosedRange<Double>) -> [SoundEffectParameter] {
            [SoundEffectParameter(id: "speed", title: "Speed", unit: "Hz", range: 0.05...5, scale: 1, step: 0.01,
                                  fractionDigits: 2, logarithmic: true, keyPath: path.appending(path: \.rate)),
             SoundEffectParameter(id: "depth", title: "Depth", unit: "ms", range: depth, scale: 1000, step: 0.1,
                                  fractionDigits: 1, keyPath: path.appending(path: \.depth))]
        }
        switch self {
        case .echo:
            return [mix,
                    SoundEffectParameter(id: "delay", title: "Delay", unit: "ms", range: 10...1000, scale: 1000, step: 5,
                                         fractionDigits: 0, logarithmic: true, keyPath: \.echoDelay),
                    feedback(\.echoFeedback)]
        case .reverb:
            return [mix]
        case .flanger:
            return [mix] + sweep(\.flanger, depth: 0.5...10) + [feedback(\.flanger.feedback)]
        case .chorus:
            return [mix] + sweep(\.chorus, depth: 1...20)
        }
    }
}
