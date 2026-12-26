import AppKit

/// Draws an installed skin's main window with no window and without applying it: the picture Skin Search
/// shows for a skin that has no other. Each family is drawn by its own renderer, idle, in the state a
/// player with nothing loaded shows.
///
/// Not drawn: `.wal`, whose layout is what its scripts leave, and running them writes the skin's saved
/// settings and window state; and Original and Metal, whose renderer reads the one shared current skin.
/// `.wmz` is drawn as authored, before its scripts.
enum SkinHeadlessRenderer {
    static func canDraw(_ mode: PlayerUIMode) -> Bool {
        switch mode {
        case .classic, .wmp, .audion, .sonique, .aimp, .plexamp: return true
        case .winampModern, .cube, .modern, .metal: return false
        }
    }

    /// Nil for a skin that is gone, will not load, or draws nothing but one colour. Only Classic draws on the main
    /// thread: loading its skin builds `NSCursor`s.
    static func picture(mode: PlayerUIMode, name: String, classicFile: URL?) async -> CGImage? {
        await draw(mode: mode, name: name, classicFile: classicFile).flatMap { isBlank($0) ? nil : $0 }
    }

    /// One colour, or nothing at all, over the whole picture, judged at 32 pixels square.
    static func isBlank(_ image: CGImage) -> Bool {
        let side = 32
        var pixels = [UInt32](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return !drawn || pixels.allSatisfy { $0 == pixels[0] }
    }

    private static func draw(mode: PlayerUIMode, name: String, classicFile: URL?) async -> CGImage? {
        switch mode {
        case .classic:
            guard let classicFile else { return nil }
            return await MainActor.run { classic(classicFile) }
        case .audion:
            guard let folder = AudionFaceImporter().face(named: name)?.url,
                  let face = try? await AudionFaceLoader.load(folder: folder) else { return nil }
            return AudionFaceRenderer.render(AudionFaceScene(face: face, host: AudionFaceHostState()))
        case .wmp:
            return await mediaPlayer(name)
        case .sonique:
            return await onDeepStack {
                guard let file = SoniqueSkinImporter().skin(named: name)?.url,
                      let skin = try? SoniqueSkinLoader.load(contentsOf: file) else { return nil }
                return SoniqueSkinRenderer.render(SoniqueSkinScene(skin: skin, state: .init()))
            }
        case .aimp:
            return await onDeepStack { AIMPSkinImporter().skin(named: name).flatMap { aimp($0.url) } }
        case .plexamp:
            return await onDeepStack { PlexampSkinImporter().skin(named: name).flatMap { plexamp($0.url) } }
        case .winampModern, .cube, .modern, .metal:
            return nil
        }
    }

    /// AIMP's layout needs more stack than a concurrency thread has; the worker lives as long as the app.
    private static let worker = AIMPSkinWorker(name: "SkinHeadlessRenderer", qos: .utility)

    private static func onDeepStack(_ draw: @escaping () -> CGImage?) async -> CGImage? {
        await withCheckedContinuation { done in
            worker.async { done.resume(returning: autoreleasepool(invoking: draw)) }
        }
    }

    /// The main window as `MainWindowView` draws it stopped, at twice the skin's size.
    @MainActor private static func classic(_ file: URL) -> CGImage? {
        guard let skin = try? SkinLoader.shared.load(from: file) else { return nil }
        let size = Skin.baseMainSize, scale: CGFloat = 2
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.current = previous }
        context.interpolationQuality = .none
        context.translateBy(x: 0, y: size.height * scale)
        context.scaleBy(x: scale, y: -scale)
        let renderer = SkinRenderer(skin: skin), bounds = NSRect(origin: .zero, size: size)
        renderer.drawMainWindowBackground(in: context, bounds: bounds, isActive: true)
        renderer.drawTimeDisplay(minutes: 0, seconds: 0, in: context)
        renderer.drawPlaybackStatus(.stopped, in: context)
        renderer.drawStereoAndCast(isStereo: true, isCasting: false, in: context)
        renderer.drawPositionSlider(value: 0, isPressed: false, in: context)
        renderer.drawVolumeSlider(value: 0.7, isPressed: false, in: context)
        renderer.drawBalanceSlider(value: 0, isPressed: false, in: context)
        renderer.drawTransportButtons(in: context, pressedButton: nil, playbackState: .stopped)
        renderer.drawToggleButtons(in: context, shuffleOn: false, repeatOn: false, eqVisible: false,
                                   playlistVisible: false, pressedButton: nil)
        renderer.drawWindowControls(in: context, bounds: bounds, pressedButton: nil)
        return context.makeImage()
    }

    /// The view the skin starts in, else the first of its views that draws something: a startup view can be
    /// empty until its scripts run.
    private static func mediaPlayer(_ name: String) async -> CGImage? {
        guard let file = WMPSkinImporter().installedSkins().first(where: { $0.name == name })?.url,
              let skin = try? await WMPSkinLoader().load(from: file) else { return nil }
        let images = WMPImageStore(provider: skin.archive)
        let builder = WMPSceneBuilder(loadedSkin: skin, imageStore: images)
        for view in [WMPDeclaredHostState.authoredStartupViewID(in: skin)].compactMap({ $0 }) + skin.views.map(\.id) {
            guard let scene = try? await builder.build(viewID: view),
                  let image = try? await WMPRenderer(imageStore: images).render(scene: scene).image,
                  !isBlank(image) else { continue }
            return image
        }
        return nil
    }

    /// The main form as its window opens: its load scripts, one timer tick, then what they moved. The
    /// scripts' engine only returns a state, so nothing they ask of the player happens.
    private static func aimp(_ file: URL) -> CGImage? {
        guard let skin = try? AIMPSkinLoader.load(contentsOf: file),
              let natural = AIMPSkinRenderer.naturalSize(skin) else { return nil }
        let size = AIMPSkinRenderer.initialSize(skin, natural: natural) ?? natural
        let host = AIMPSkinHostState()
        var state = AIMPSkinScript.perform([.load], skin: skin, host: host, state: .init()).state
        for step in [{ $0.fireTimers() }, { $0.settle() }] as [(AIMPSkinScript.Engine) -> Void] {
            let engine = AIMPSkinScript.Engine(skin: skin, host: host, state: state)
            step(engine)
            state = engine.state
        }
        return AIMPSkinRenderer.frame(skin, size: size, host: host, state: state)?.image
    }

    /// At the phone shape `PlexampSkinPalette` reads a skin at. The first frame publishes the geometry the second reads.
    private static func plexamp(_ file: URL) -> CGImage? {
        guard let skin = try? PlexampSkin(url: file) else { return nil }
        let stage = PlexampSkinStage(skin: skin)
        PlexampSkinHost.applyTheme(to: stage.machine)
        _ = stage.frame(window: PlexampSkinPalette.sampleSize, pixelRatio: 1)
        return stage.frame(window: PlexampSkinPalette.sampleSize, pixelRatio: 1)
    }
}
