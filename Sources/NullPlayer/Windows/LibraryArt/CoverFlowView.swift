import AppKit

/// A self-contained Core Animation cover-flow carousel: a 3D, horizontally-scrolling wall of
/// media artwork. Layer-backed so the covers are GPU-composited, leaving CPU headroom for the
/// Cava backdrop that renders behind this view. The Library Browser's Flow mode (see LibraryArtLens).
final class CoverFlowView: NSView, LibraryArtView {

    enum LabelPlacement {
        case bottomBand
        case belowCenteredCover
    }

    // MARK: Callbacks

    /// Fired when the centered cover changes (scroll, arrows, or clicking a side cover).
    var onCenterChanged: ((Int) -> Void)?
    /// Fired when the already-centered cover is clicked — activates that media item.
    var onActivate: ((Int) -> Void)?
    /// Fired on a right-click on a cover.
    var onMenu: ((Int, NSEvent) -> Void)?
    /// Fired once when navigation reaches the final preload window. Hosts use this to append the
    /// next page of a paginated library before the user reaches the final loaded cover.
    var onApproachingEnd: (() -> Void)?

    // MARK: Configuration

    var style: LibraryArtStyle = .fallback {
        didSet { rebuildLayers(); updateCenterLabel() }
    }

    /// Classic's taller, freely-resizable library window needs the label to follow the artwork;
    /// otherwise the shared bottom-band position can leave it detached at the window edge.
    var labelPlacement: LabelPlacement = .bottomBand {
        didSet { needsLayout = true }
    }

    private(set) var items: [LibraryArtItem] = []

    // MARK: Layout tuning

    /// Perspective foreshortening (smaller magnitude = flatter).
    private let perspective: CGFloat = -1.0 / 900.0
    /// Max Y rotation of a fully-turned side cover, in radians.
    private let maxAngle: CGFloat = 65 * .pi / 180
    /// Upper bound on covers laid out / loaded per side (keeps a very wide window's work bounded).
    private let maxRadius = 12
    /// Share of the view's width a square cover may take, and the share a level with wide covers
    /// gives its widest one (the others scale down by it).
    private static let squareWidthShare: CGFloat = 0.5
    private static let wideWidthShare: CGFloat = 0.65
    /// How many times wider than square the level's widest cover is: 16:9 YouTube videos, else 1.
    private var widestAspect: CGFloat = 1
    /// Covers per side to lay out — enough to fill the window's width so a stretched window shows
    /// more of the fan (classic Cover Flow) rather than empty side margins. Cover size stays keyed
    /// to height, so wider means *more* covers, not bigger ones.
    private var virtualRadius: Int {
        let cover = coverSize
        guard cover > 0 else { return 6 }
        // Side covers stack ~cover*0.16 apart; count how many span the half-width, plus a margin.
        let approx = Int((bounds.width / 2) / (cover * 0.16)) + 1
        return min(max(approx, 5), maxRadius)
    }

    // MARK: State

    /// Fractional index of the centered cover; animates toward `targetOffset`.
    private var selectedOffset: CGFloat = 0
    private var targetOffset: CGFloat = 0
    private(set) var centerIndex = 0

    private var animationTimer: Timer?

    private let containerLayer = CALayer()
    private let titleLayer = CATextLayer()
    private let subtitleLayer = CATextLayer()
    /// Bottom band reserved for the centered item's name/subtitle.
    private let labelAreaHeight: CGFloat = 46
    private var coverLayers: [Int: CoverLayer] = [:]
    private var loadedImages: [Int: NSImage] = [:]
    private var loadingIndices: Set<Int> = []
    /// Indices whose artwork load has been kicked off (or finished, image or nil). Prevents a
    /// cover that resolves to no artwork from re-launching its loader on every layout pass.
    private var attemptedIndices: Set<Int> = []
    /// Suppresses duplicate pagination requests while the host is rebuilding the same item set.
    private var lastApproachingEndItemCount: Int?

    // MARK: Init

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        // The stacked side covers are laid out past the view's width; clip them to the content
        // rect the host lends, or they draw over its borders (W261).
        layer?.masksToBounds = true

        var perspectiveTransform = CATransform3DIdentity
        perspectiveTransform.m34 = perspective
        containerLayer.sublayerTransform = perspectiveTransform
        containerLayer.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(containerLayer)

        // Name + subtitle for the centered cover, shown in the reserved bottom band.
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        titleLayer.alignmentMode = .center
        titleLayer.truncationMode = .end
        titleLayer.contentsScale = scale
        titleLayer.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        titleLayer.fontSize = 15
        subtitleLayer.alignmentMode = .center
        subtitleLayer.truncationMode = .end
        subtitleLayer.contentsScale = scale
        subtitleLayer.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        subtitleLayer.fontSize = 12
        layer?.addSublayer(titleLayer)
        layer?.addSublayer(subtitleLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        animationTimer?.invalidate()
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Data

    /// Replace the carousel contents. Preserves the centered album by id when possible so a
    /// list refresh (source/search change) doesn't jump the user to a different cover.
    func setItems(_ newItems: [LibraryArtItem], preservingCenter: Bool = true) {
        let previousCenteredId = (centerIndex >= 0 && centerIndex < items.count) ? items[centerIndex].id : nil
        let previousFirstId = items.first?.id
        let previousLastId = items.last?.id
        let previousCount = items.count
        // Art already drawn is kept for an item that stays with the same source, so a rebuild that
        // only changes busy state (a download starting or ending) does not load the covers again.
        var shownArt: [String: (key: String?, image: NSImage)] = [:]
        for (index, image) in loadedImages where items.indices.contains(index) {
            shownArt[items[index].id] = (items[index].art?.key, image)
        }
        items = newItems
        widestAspect = newItems.widestAspect

        // A replaced/cleared dataset starts a new pagination sequence. An appended page changes the
        // item count, which is already enough to permit the next request when its end is approached.
        if newItems.isEmpty || newItems.count <= previousCount &&
            (newItems.first?.id != previousFirstId || newItems.last?.id != previousLastId) {
            lastApproachingEndItemCount = nil
        }

        loadedImages = [:]
        for (index, item) in newItems.enumerated() {
            if let shown = shownArt[item.id], shown.key == item.art?.key { loadedImages[index] = shown.image }
        }
        loadingIndices.removeAll()
        attemptedIndices.removeAll()

        var newCenter = 0
        if preservingCenter, let previousCenteredId,
           let matched = newItems.firstIndex(where: { $0.id == previousCenteredId }) {
            newCenter = matched
        }
        newCenter = clampIndex(newCenter)
        centerIndex = newCenter
        selectedOffset = CGFloat(newCenter)
        targetOffset = CGFloat(newCenter)

        rebuildLayers()
        updateCenterLabel()
    }

    /// Update the name/subtitle shown beneath the carousel to the currently centered cover.
    private func updateCenterLabel() {
        guard centerIndex >= 0, centerIndex < items.count else {
            titleLayer.string = nil
            subtitleLayer.string = nil
            return
        }
        let item = items[centerIndex]
        titleLayer.string = item.isBack ? nil : item.title
        subtitleLayer.string = item.shownSubtitle.isEmpty ? nil : item.shownSubtitle
        titleLayer.foregroundColor = style.titleColor.cgColor
        subtitleLayer.foregroundColor = style.subtitleColor.cgColor
    }

    private func layoutCenterLabel() {
        let width = max(0, bounds.width - 32)
        let titleY: CGFloat
        let subtitleY: CGFloat
        switch labelPlacement {
        case .bottomBand:
            titleY = 22
            subtitleY = 5
        case .belowCenteredCover:
            let coverBottom = coverCenterY - coverSize / 2
            titleY = max(22, coverBottom - 24)
            subtitleY = max(5, titleY - 17)
        }
        titleLayer.frame = CGRect(x: 16, y: titleY, width: width, height: 20)
        subtitleLayer.frame = CGRect(x: 16, y: subtitleY, width: width, height: 16)
    }

    // MARK: Centering

    func setCenterIndex(_ index: Int, animated: Bool) {
        let clamped = clampIndex(index)
        guard clamped != centerIndex else {
            requestMoreItemsIfNeeded()
            return
        }
        centerIndex = clamped
        onCenterChanged?(clamped)
        updateCenterLabel()
        requestMoreItemsIfNeeded()
        targetOffset = CGFloat(clamped)
        if animated {
            startAnimation()
        } else {
            selectedOffset = targetOffset
            layoutCovers()
        }
    }

    private func clampIndex(_ index: Int) -> Int {
        guard !items.isEmpty else { return 0 }
        return min(max(index, 0), items.count - 1)
    }

    private func requestMoreItemsIfNeeded() {
        guard !items.isEmpty else { return }
        let threshold = min(10, max(1, items.count / 4))
        guard centerIndex >= items.count - threshold,
              lastApproachingEndItemCount != items.count else { return }
        lastApproachingEndItemCount = items.count
        onApproachingEnd?()
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        containerLayer.frame = bounds
        layoutCenterLabel()
        layoutCovers()
        CATransaction.commit()
    }

    /// A cover's width: wide art gets a cover of its own shape, all other art the square.
    private func coverWidth(for index: Int) -> CGFloat { coverSize * max(1, items[index].artAspect) }

    /// A cover's height.
    private var coverSize: CGFloat {
        // Square album covers sized off the view (minus the reserved label band) so cover flow
        // scales with the window / UI size. Wider means more covers, not bigger ones.
        let usableHeight = max(0, bounds.height - labelAreaHeight)
        // A level with wide covers may give them a little more of the width, or they would come out much smaller.
        let widthShare = widestAspect > 1 ? Self.wideWidthShare / widestAspect : Self.squareWidthShare
        return max(80, min(usableHeight * 0.62, bounds.width * widthShare))
    }

    private var coverCenterY: CGFloat {
        labelAreaHeight + (bounds.height - labelAreaHeight) / 2 + coverSize * 0.10
    }

    /// Geometry for a cover at fractional distance `p` from the center (p = index - selectedOffset).
    private func geometry(for p: CGFloat) -> (x: CGFloat, z: CGFloat, angle: CGFloat) {
        let cover = coverSize
        let side: CGFloat = p == 0 ? 0 : (p > 0 ? 1 : -1)
        let absP = abs(p)
        let near = min(absP, 1)               // 0…1 as a cover approaches the flanking slot
        let far = max(absP - 1, 0)            // stacked distance beyond the flanking slot

        let focusGap = cover * 0.30           // spread of the two covers flanking center
        let stackGap = cover * 0.16           // tight spacing of stacked side covers

        // Every cover's offset is multiplied by the level's widest aspect, so the covers of a mixed level
        // spread out too: square covers beside a wide one keep the same gaps, not squeezed ones.
        let x = side * (cover * 0.5 * near + focusGap * near + far * stackGap) * widestAspect
        let z = -near * cover * 0.65 - far * cover * 0.04
        let angle = -side * maxAngle * near
        return (x, z, angle)
    }

    private func layoutCovers() {
        guard !items.isEmpty, bounds.width > 0 else { return }
        let cover = coverSize
        let centerX = bounds.midX
        // Center covers in the region above the reserved label band, nudged up for the reflection.
        let centerY = coverCenterY
        // Compute the (bounds-derived) radius once; it's stable for the whole pass.
        let radius = virtualRadius

        let lo = max(0, Int(selectedOffset.rounded()) - radius)
        let hi = min(items.count - 1, Int(selectedOffset.rounded()) + radius)

        // Remove layers that scrolled out of the virtual window.
        for (index, layer) in coverLayers where index < lo || index > hi {
            layer.removeFromSuperlayer()
            coverLayers.removeValue(forKey: index)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for index in lo...hi {
            let coverLayer = coverLayers[index] ?? makeCoverLayer(for: index)
            let p = CGFloat(index) - selectedOffset
            let g = geometry(for: p)

            coverLayer.bounds = CGRect(x: 0, y: 0, width: coverWidth(for: index), height: cover)
            coverLayer.position = CGPoint(x: centerX + g.x, y: centerY)
            // Painter ordering: nearer covers (smaller |p|) draw on top.
            coverLayer.zPosition = g.z

            var transform = CATransform3DMakeTranslation(0, 0, g.z)
            transform = CATransform3DRotate(transform, g.angle, 0, 1, 0)
            coverLayer.transform = transform
            coverLayer.updateReflection(strength: style.reflectionStrength)
        }

        CATransaction.commit()

        // Load artwork center-out so the cover the user lands on fills in first.
        for index in (lo...hi).sorted(by: { abs(CGFloat($0) - selectedOffset) < abs(CGFloat($1) - selectedOffset) }) {
            ensureArtwork(for: index, radius: radius)
        }
    }

    // MARK: Cover layers

    private func makeCoverLayer(for index: Int) -> CoverLayer {
        let coverLayer = CoverLayer()
        coverLayer.masksToBounds = false
        if items[index].isBack {
            // The Back cover shows a text label (a single cheap CATextLayer) instead of artwork.
            coverLayer.backgroundColor = style.placeholderFill.cgColor
            coverLayer.setLabel(items[index].title, color: style.titleColor)
        } else if let image = loadedImages[index] {
            coverLayer.setImage(image, gravity: items[index].artGravity)
        } else {
            // One shared bitmap until artwork resolves — never an NSImage.lockFocus bitmap per cover,
            // which is expensive and was a source of main-thread hangs.
            coverLayer.show(MissingArtPlaceholder.image, gravity: MissingArtPlaceholder.gravity)
        }
        if let busy = items[index].busy {
            coverLayer.showBusy(ArtBusyLayer(item: items[index], busy: busy, style: style))
        }
        containerLayer.addSublayer(coverLayer)
        coverLayers[index] = coverLayer
        return coverLayer
    }

    func stepSpinners(_ step: Int) { coverLayers.values.forEach { $0.busy?.show(step: step) } }

    private func rebuildLayers() {
        for (_, layer) in coverLayers { layer.removeFromSuperlayer() }
        coverLayers.removeAll()
        needsLayout = true
        layoutCovers()
    }

    // MARK: Artwork

    private func ensureArtwork(for index: Int, radius: Int) {
        guard loadedImages[index] == nil, !attemptedIndices.contains(index) else { return }
        // Only load covers near the center to avoid a burst of network fetches.
        guard abs(CGFloat(index) - selectedOffset) <= CGFloat(radius) else { return }
        let item = items[index]

        if let cached = item.cachedArtwork() {
            apply(image: cached, to: index, fade: false)
            attemptedIndices.insert(index)
            return
        }

        // Mark attempted up front so a nil result never re-triggers a load on the next layout pass.
        attemptedIndices.insert(index)
        loadingIndices.insert(index)
        Task { [weak self] in
            let image = await item.art?.load()
            await MainActor.run {
                guard let self else { return }
                self.loadingIndices.remove(index)
                guard let image, index < self.items.count, self.items[index].id == item.id else { return }
                self.apply(image: image, to: index, fade: true)
            }
        }
    }

    private func apply(image: NSImage, to index: Int, fade: Bool) {
        loadedImages[index] = image
        guard let coverLayer = coverLayers[index] else { return }
        if fade {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = 0.25
            coverLayer.add(transition, forKey: "contents")
            coverLayer.setImage(image, gravity: items[index].artGravity)
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            coverLayer.setImage(image, gravity: items[index].artGravity)
            CATransaction.commit()
        }
    }

    // MARK: Animation

    private func startAnimation() {
        guard animationTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.stepAnimation()
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    private func stepAnimation() {
        let delta = targetOffset - selectedOffset
        if abs(delta) < 0.001 {
            selectedOffset = targetOffset
            animationTimer?.invalidate()
            animationTimer = nil
        } else {
            selectedOffset += delta * 0.32
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutCovers()
        CATransaction.commit()
    }

    // MARK: Interaction

    override func scrollWheel(with event: NSEvent) {
        guard !items.isEmpty else { return }
        // Continuous 1:1 scrubbing, snapped to the nearest cover on release. Capping how far the
        // target can lead the rendered position keeps a momentum fling from shooting to the end and
        // outrunning artwork loads — the carousel stays able to keep up.
        let horizontalDelta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.deltaX
        let verticalDelta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY
        let dominantDelta = abs(horizontalDelta) > abs(verticalDelta) ? horizontalDelta : verticalDelta
        let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.012 : 1.0
        let maxLead: CGFloat = 3
        var newTarget = targetOffset - dominantDelta * sensitivity
        newTarget = min(max(newTarget, selectedOffset - maxLead), selectedOffset + maxLead)
        targetOffset = min(max(newTarget, 0), CGFloat(items.count - 1))

        if !event.hasPreciseScrollingDeltas || event.phase == .ended ||
            event.momentumPhase == .ended || event.phase == .cancelled {
            targetOffset = targetOffset.rounded()
        }
        let newCenter = clampIndex(Int(targetOffset.rounded()))
        if newCenter != centerIndex {
            centerIndex = newCenter
            onCenterChanged?(newCenter)
            updateCenterLabel()
        }
        requestMoreItemsIfNeeded()
        startAnimation()
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: // left arrow
            setCenterIndex(centerIndex - 1, animated: true)
        case 124: // right arrow
            setCenterIndex(centerIndex + 1, animated: true)
        case 36, 76: // return / enter
            if !items.isEmpty { onActivate?(centerIndex) }
        default:
            super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !items.isEmpty else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = coverIndex(at: point) else { return }
        if hit == centerIndex {
            onActivate?(hit)
        } else {
            setCenterIndex(hit, animated: true)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let hit = coverIndex(at: convert(event.locationInWindow, from: nil)) else { return }
        onMenu?(hit, event)
    }

    /// Hit-test in view space: covers are checked front-to-back (nearest center first) so the
    /// visually-topmost cover under the click wins.
    private func coverIndex(at point: NSPoint) -> Int? {
        let cover = coverSize
        let centerX = bounds.midX
        // Match layoutCovers exactly so the hit region tracks where the covers are actually drawn
        // (which sits above the reserved label band), rather than the raw view center.
        let centerY = coverCenterY
        let indices = coverLayers.keys.sorted { abs(CGFloat($0) - selectedOffset) < abs(CGFloat($1) - selectedOffset) }
        for index in indices {
            let p = CGFloat(index) - selectedOffset
            let g = geometry(for: p)
            // Approximate the on-screen footprint; foreshorten side covers by their turn.
            let width = coverWidth(for: index) * (0.35 + 0.65 * (1 - min(abs(p), 1)))
            let rect = NSRect(x: centerX + g.x - width / 2, y: centerY - cover / 2,
                              width: width, height: cover)
            if rect.contains(point) { return index }
        }
        return nil
    }
}

// MARK: - CoverLayer

/// A single album cover with an attached, gradient-masked reflection. The reflection is a
/// sublayer so it shares the cover's 3D rotation.
private final class CoverLayer: CALayer {
    private let reflectionLayer = CALayer()
    /// The image at the cover's own size, clipped to the reflection's half height: the reflected
    /// picture keeps the cover's scale rather than being fitted into the half-height box.
    private let reflectionArt = CALayer()
    private let reflectionMask = CAGradientLayer()

    override init() {
        super.init()
        reflectionLayer.transform = CATransform3DMakeScale(1, -1, 1)
        reflectionLayer.masksToBounds = true
        reflectionLayer.addSublayer(reflectionArt)
        reflectionMask.colors = [
            NSColor(white: 1, alpha: 1).cgColor,
            NSColor(white: 1, alpha: 0).cgColor,
        ]
        // The flip turns the mask over too, so its y 0 is the edge that meets the cover.
        reflectionMask.startPoint = CGPoint(x: 0.5, y: 0)
        reflectionMask.endPoint = CGPoint(x: 0.5, y: 0.6)
        reflectionLayer.mask = reflectionMask
        addSublayer(reflectionLayer)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var textLayer: CATextLayer?
    private(set) var busy: ArtBusyLayer?

    func showBusy(_ layer: ArtBusyLayer) {
        addSublayer(layer)
        busy = layer
    }

    func setImage(_ image: NSImage, gravity: CALayerContentsGravity) {
        // An image that will not decode leaves the placeholder up.
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        show(cgImage, gravity: gravity)
    }

    /// `image` on the cover and its reflection: the art, or the placeholder while there is none.
    func show(_ image: CGImage?, gravity: CALayerContentsGravity) {
        for layer in [self, reflectionArt] {
            layer.contentsGravity = gravity
            layer.contents = image
        }
    }

    /// A centered text label (used for the synthetic Back cover). One cheap CATextLayer.
    func setLabel(_ text: String, color: NSColor) {
        let label = textLayer ?? {
            let l = CATextLayer()
            l.alignmentMode = .center
            l.truncationMode = .end
            l.isWrapped = true
            l.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
            addSublayer(l)
            textLayer = l
            return l
        }()
        label.string = text
        label.foregroundColor = color.cgColor
        label.fontSize = 30
    }

    func updateReflection(strength: CGFloat) {
        busy?.frame = bounds
        let reflectionHeight = bounds.height * 0.5
        // Reflection sits directly below the cover; the flip transform mirrors it downward.
        reflectionLayer.frame = CGRect(x: 0, y: -reflectionHeight, width: bounds.width, height: reflectionHeight)
        // The image sits at the cover's own position, mirrored, so the visible half is the cover's bottom half.
        reflectionArt.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        reflectionMask.frame = reflectionLayer.bounds
        reflectionLayer.opacity = Float(strength)
        if let textLayer {
            textLayer.frame = CGRect(x: 8, y: bounds.height / 2 - 24, width: bounds.width - 16, height: 48)
        }
    }
}
