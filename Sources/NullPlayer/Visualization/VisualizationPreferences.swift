import CoreGraphics
import Foundation

enum VisualizationPreferenceResetScope: Equatable {
    case mainWindow
    case spectrumWindow
    case visualizationWindow
    case browserArtwork
    case all
}

enum VisualizationPreferences {
    static func reset(
        _ scope: VisualizationPreferenceResetScope,
        defaults: UserDefaults = .standard,
        applySkinDefaults: Bool = true,
        postNotifications: Bool = true
    ) {
        for key in keys(for: scope) {
            defaults.removeObject(forKey: key)
        }

        if applySkinDefaults {
            applyCurrentSkinDefaults(for: scope, defaults: defaults)
        }

        if postNotifications {
            postResetNotifications(for: scope)
        }
    }

    static func keys(for scope: VisualizationPreferenceResetScope) -> [String] {
        switch scope {
        case .mainWindow:
            return mainWindowKeys
        case .spectrumWindow:
            return spectrumWindowKeys
        case .visualizationWindow:
            return visualizationWindowKeys
        case .browserArtwork:
            return browserArtworkKeys
        case .all:
            return Array(Set(mainWindowKeys + spectrumWindowKeys + visualizationWindowKeys
                + browserArtworkKeys + cavaWindowKeys + compactWindowCavaKeys
                + libraryWindowCavaKeys + BrowserBackdropMode.preferenceKeys + AvsPresets.preferenceKeys))
        }
    }

    /// Standalone Cava window keys. Only reset as part of `.all` ("Reset All Visualization
    /// Preferences"); the embedded main-window Cava keys live in `mainWindowKeys`. Cava
    /// colors fall back to the active skin's gradient (pushed per-UI by the Cava view), so
    /// clearing these restores mode-correct defaults.
    private static let cavaWindowKeys = CavaSettings.preferenceKeys(for: .cavaWindow)
    private static let compactWindowCavaKeys = CavaSettings.preferenceKeys(for: .compactWindow)
    private static let libraryWindowCavaKeys = CavaSettings.preferenceKeys(for: .libraryWindow)

    private static let legacyVisClassicKeys = [
        "visClassicLastProfileName",
        "visClassicFitToWidth"
    ]

    /// The main-window mode keys are not here: each family's reset writes only its own (M39).
    private static let mainWindowKeys = [
        "mainWindowNormalizationMode",
        "mainWindowDecayMode",
        "mainWindowFlameStyle",
        "mainWindowFlameIntensity",
        "mainWindowLightningStyle",
        "mainWindowMatrixColorScheme",
        "mainWindowMatrixIntensity",
        "mainWindowEKGStyle",
        VisClassicBridge.PreferenceScope.mainWindow.lastProfileNameKey,
        VisClassicBridge.PreferenceScope.mainWindow.fitToWidthKey,
        VisClassicBridge.PreferenceScope.mainWindow.transparentBgKey,
        VisClassicBridge.PreferenceScope.mainWindow.opacityKey
    ] + legacyVisClassicKeys + CavaSettings.preferenceKeys(for: .mainWindow)

    private static let spectrumWindowKeys = [
        "spectrumQualityMode",
        "spectrumNormalizationMode",
        "spectrumDecayMode",
        "decayMode",
        "flameStyle",
        "flameIntensity",
        "lightningStyle",
        "matrixColorScheme",
        "matrixIntensity",
        "ekgStyle",
        VisClassicBridge.PreferenceScope.spectrumWindow.lastProfileNameKey,
        VisClassicBridge.PreferenceScope.spectrumWindow.fitToWidthKey,
        VisClassicBridge.PreferenceScope.spectrumWindow.transparentBgKey,
        VisClassicBridge.PreferenceScope.spectrumWindow.opacityKey
    ] + legacyVisClassicKeys

    private static var visualizationWindowKeys: [String] {
        var keys = [
            "visualizationEngineType",
            "projectMDefaultPresetPath",
            "projectMDefaultPresetName",
            TripexEngine.DefaultsKey.lastEffectIndex,
            TripexEngine.DefaultsKey.lockedEffectIndex,
            TripexEngine.DefaultsKey.intensityScale,
            "geiss.sensitivity",
            "geiss.gamma",
            "geiss.beatDetection",
            "geiss.syncColorToSound",
            "geiss.slideShift",
            "geiss.modeLocked",
            "geiss.paletteLocked",
            "geiss.autoSwitchSeconds",
            "geiss.visMode",
            GoomEngine.heldEffectKey,
            GoomEngine.inkSchemeKey,
            CoronaEngine.paletteKey,
            CoronaEngine.blazeKey,
            SmearEngine.moveKey,
            FractalEngine.sceneKey,
            FractalEngine.renderScaleKey,
            FluidEngine.paletteKey,
            FluidEngine.customColorsKey,
            FluidEngine.finishKey,
            FluidEngine.intensityKey,
            "viz.legacyMigrationV1",
            "projectMPCMGain",
            "projectMLowPowerMode",
            "projectMBeatSensitivity"
        ] + VisualizationCycleSettings.preferenceKeys + DancerSession.preferenceKeys

        for type in VisualizationType.allCases {
            keys.append("viz.\(type.rawValue).pcmGain")
            keys.append("viz.\(type.rawValue).lowPowerMode")
            keys.append("viz.\(type.rawValue).beatSensitivity")
        }

        return keys
    }

    private static let browserArtworkKeys = [
        "browserVisDefaultEffect",
        "browserVisEffect",
        "browserVisIntensity"
    ]

    private static func applyCurrentSkinDefaults(
        for scope: VisualizationPreferenceResetScope,
        defaults: UserDefaults
    ) {
        guard scope == .mainWindow || scope == .spectrumWindow || scope == .all else { return }

        // The active visualization defaults depend on which UI is running. In the classic
        // UI, classic skins do not go through ModernSkinEngine — their analyzer default is
        // "Purple Neon" (owned by WindowManager). Reading ModernSkinEngine.currentSkin here
        // would wrongly apply the modern *default* skin's profile (e.g. NeonWave's
        // "Lavender Pink Tips") on a classic reset. Modern and metal UIs both resolve
        // correctly from ModernSkinEngine.currentSkin (it tracks the active modern/metal
        // finish), so only classic needs to divert.
        //
        // `.wal` and `.wmz` answer false to `isRunningModernUI` too, and used to take Classic's
        // "Purple Neon" here. They keep Classic's mode and fit-to-width keys, but the Spectrum
        // window's profile goes back to *this skin's* match: forget the skin it was matched for and
        // re-run the matcher, which overwrites the profile key before the reset posts its reload.
        switch WindowManager.shared.runningControllerFamily {
        case .classic:
            WindowManager.shared.writeClassicVisualizationDefaultKeys(for: scope, defaults: defaults)
            if scope == .mainWindow || scope == .all {
                defaults.set(MainWindowVisMode.spectrum.rawValue, forKey: MainWindowVisMode.classicDefaultsKey)
            }
            return
        case .winampModern, .wmp, .audion, .sonique, .aimp, .cube, .plexamp:
            WindowManager.shared.writeClassicVisualizationDefaultKeys(for: scope, defaults: defaults)
            if scope == .spectrumWindow || scope == .all {
                VisClassicProfileMatcher.forgetAppliedSkin(for: [.spectrumWindow], defaults: defaults)
                WindowManager.shared.applyHostedVisClassicSkinDefault(notify: false, defaults: defaults)
            }
            return
        case .nullPlayerModern:
            break
        }

        let skin = ModernSkinEngine.shared.currentSkin
        let config = skin?.config.visualization
        let windowSpectrumTransparentBackground = skin?.config.window.spectrumTransparentBackground

        if scope == .mainWindow || scope == .all {
            applyMainWindowDefaults(from: config, defaults: defaults)
        }
        if scope == .spectrumWindow || scope == .all {
            applySpectrumWindowDefaults(
                from: config,
                windowSpectrumTransparentBackground: windowSpectrumTransparentBackground,
                defaults: defaults
            )
        }
    }

    private static func applyMainWindowDefaults(
        from config: VisualizationConfig?,
        defaults: UserDefaults
    ) {
        var appliedMode = false

        if let raw = config?.mainWindowMode,
           let mode = MainWindowVisMode(rawValue: raw),
           mode.spectrumQualityMode.map(SpectrumAnalyzerView.isShaderAvailable(for:)) ?? true {
            defaults.set(mode.rawValue, forKey: MainWindowVisMode.originalDefaultsKey)
            appliedMode = true
        }

        if !appliedMode {
            defaults.set(MainWindowVisMode.spectrum.rawValue, forKey: MainWindowVisMode.originalDefaultsKey)
        }

        if let visClassic = config?.visClassic {
            set(visClassic.mainWindowProfile, forKey: VisClassicBridge.PreferenceScope.mainWindow.lastProfileNameKey, defaults: defaults)
            set(visClassic.mainWindowFitToWidth, forKey: VisClassicBridge.PreferenceScope.mainWindow.fitToWidthKey, defaults: defaults)
            set(visClassic.mainWindowTransparentBackground, forKey: VisClassicBridge.PreferenceScope.mainWindow.transparentBgKey, defaults: defaults)
            setClampedOpacity(visClassic.mainWindowOpacity, forKey: VisClassicBridge.PreferenceScope.mainWindow.opacityKey, defaults: defaults)
        }

        if let fire = config?.fire {
            setRaw(fire.mainWindowStyle, as: FlameStyle.self, forKey: "mainWindowFlameStyle", defaults: defaults)
            setRaw(fire.mainWindowIntensity, as: FlameIntensity.self, forKey: "mainWindowFlameIntensity", defaults: defaults)
        }
        if let lightning = config?.lightning {
            setRaw(lightning.mainWindowStyle, as: LightningStyle.self, forKey: "mainWindowLightningStyle", defaults: defaults)
        }
        if let matrix = config?.matrix {
            setRaw(matrix.mainWindowColorScheme, as: MatrixColorScheme.self, forKey: "mainWindowMatrixColorScheme", defaults: defaults)
            setRaw(matrix.mainWindowIntensity, as: MatrixIntensity.self, forKey: "mainWindowMatrixIntensity", defaults: defaults)
        }
    }

    private static func applySpectrumWindowDefaults(
        from config: VisualizationConfig?,
        windowSpectrumTransparentBackground: Bool?,
        defaults: UserDefaults
    ) {
        if let raw = config?.spectrumWindowMode,
           let mode = SpectrumQualityMode(rawValue: raw),
           SpectrumAnalyzerView.isShaderAvailable(for: mode) {
            defaults.set(mode.rawValue, forKey: "spectrumQualityMode")
        } else {
            defaults.set(SpectrumQualityMode.classic.rawValue, forKey: "spectrumQualityMode")
        }

        if let transparent = windowSpectrumTransparentBackground {
            defaults.set(transparent, forKey: VisClassicBridge.PreferenceScope.spectrumWindow.transparentBgKey)
        }

        if let visClassic = config?.visClassic {
            set(visClassic.spectrumWindowProfile, forKey: VisClassicBridge.PreferenceScope.spectrumWindow.lastProfileNameKey, defaults: defaults)
            set(visClassic.spectrumWindowFitToWidth, forKey: VisClassicBridge.PreferenceScope.spectrumWindow.fitToWidthKey, defaults: defaults)
            set(visClassic.spectrumWindowTransparentBackground, forKey: VisClassicBridge.PreferenceScope.spectrumWindow.transparentBgKey, defaults: defaults)
            setClampedOpacity(visClassic.spectrumWindowOpacity, forKey: VisClassicBridge.PreferenceScope.spectrumWindow.opacityKey, defaults: defaults)
        }

        if let fire = config?.fire {
            setRaw(fire.spectrumWindowStyle, as: FlameStyle.self, forKey: "flameStyle", defaults: defaults)
            setRaw(fire.spectrumWindowIntensity, as: FlameIntensity.self, forKey: "flameIntensity", defaults: defaults)
        }
        if let lightning = config?.lightning {
            setRaw(lightning.spectrumWindowStyle, as: LightningStyle.self, forKey: "lightningStyle", defaults: defaults)
        }
        if let matrix = config?.matrix {
            setRaw(matrix.spectrumWindowColorScheme, as: MatrixColorScheme.self, forKey: "matrixColorScheme", defaults: defaults)
            setRaw(matrix.spectrumWindowIntensity, as: MatrixIntensity.self, forKey: "matrixIntensity", defaults: defaults)
        }
    }

    private static func postResetNotifications(for scope: VisualizationPreferenceResetScope) {
        if scope == .mainWindow || scope == .all {
            NotificationCenter.default.post(name: NSNotification.Name("MainWindowVisChanged"), object: nil)
            postVisClassicOptionRefresh(for: .mainWindow)
        }
        if scope == .spectrumWindow || scope == .all {
            NotificationCenter.default.post(name: NSNotification.Name("SpectrumSettingsChanged"), object: nil)
            postVisClassicOptionRefresh(for: .spectrumWindow)
        }
        if scope == .visualizationWindow || scope == .all {
            WindowManager.shared.resetVisualizationWindowPreferences()
        }
        if scope == .all {
            // The standalone and compact-window Cava keys are only cleared as part of `.all`;
            // force open views to re-read tuning and re-derive their skin-default gradients.
            WindowManager.shared.refreshCavaWindowAfterReset()
        }
    }

    private static func postVisClassicOptionRefresh(for scope: VisClassicBridge.PreferenceScope) {
        if let profile = VisClassicBridge.lastProfileName(for: scope) {
            NotificationCenter.default.post(
                name: .visClassicProfileCommand,
                object: nil,
                userInfo: ["command": "load", "profileName": profile, "target": targetName(for: scope)]
            )
        }
        NotificationCenter.default.post(
            name: .visClassicProfileCommand,
            object: nil,
            userInfo: ["command": "fitToWidth", "enabled": VisClassicBridge.fitToWidthDefault(for: scope), "target": targetName(for: scope)]
        )
        NotificationCenter.default.post(
            name: .visClassicProfileCommand,
            object: nil,
            userInfo: ["command": "transparentBg", "enabled": VisClassicBridge.transparentBgDefault(for: scope), "target": targetName(for: scope)]
        )
    }

    private static func targetName(for scope: VisClassicBridge.PreferenceScope) -> String {
        switch scope {
        case .mainWindow: return "mainWindow"
        case .spectrumWindow: return "spectrumWindow"
        // The `.wal` `<vis>` box has no notification target: it is repainted by the skin window's
        // own visualization clock, not by the `visClassicProfileCommand` broadcast.
        case .winampModernVisBox: return "winampModernVisBox"
        // The skin effects slots (WMP's, Sonique's) own their repaint through
        // `SkinEffectsSurfaceView`, so they likewise do not subscribe to the standalone analyzer's
        // command broadcast.
        case .wmpEffects: return "wmpEffects"
        case .soniqueEffects: return "soniqueEffects"
        case .aimpEffects: return "aimpEffects"
        }
    }

    private static func set(_ value: String?, forKey key: String, defaults: UserDefaults) {
        guard let value else { return }
        defaults.set(value, forKey: key)
    }

    private static func set(_ value: Bool?, forKey key: String, defaults: UserDefaults) {
        guard let value else { return }
        defaults.set(value, forKey: key)
    }

    private static func setClampedOpacity(_ value: CGFloat?, forKey key: String, defaults: UserDefaults) {
        guard let value else { return }
        defaults.set(max(0.0, min(1.0, Double(value))), forKey: key)
    }

    private static func setRaw<T: RawRepresentable>(
        _ rawValue: String?,
        as type: T.Type,
        forKey key: String,
        defaults: UserDefaults
    ) where T.RawValue == String {
        guard let rawValue, let value = T(rawValue: rawValue) else { return }
        defaults.set(value.rawValue, forKey: key)
    }
}
