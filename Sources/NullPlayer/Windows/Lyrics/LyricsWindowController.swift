import AppKit

final class LyricsWindowController: AuxiliarySurfaceWindowController {
    init() {
        super.init(surface: LyricsWindowView(frame: NSRect(x: 0, y: 0, width: 360, height: 260)),
                   title: "Lyrics", size: NSSize(width: 360, height: 260), minSize: NSSize(width: 250, height: 160),
                   accessibilityID: "LyricsWindow", accessibilityLabel: "Lyrics",
                   close: { WindowManager.shared.toggleLyrics() })
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// The playing track's lyrics. Timed (LRC) lyrics follow playback: the current line is bright and
/// kept centred. Plain lyrics just scroll.
final class LyricsWindowView: AuxiliarySurfaceView {
    private let scroll = NSScrollView()
    private let document = LyricsDocumentView()
    private var timer: Timer?
    private var loadTask: Task<Void, Never>?
    /// The track whose lyrics are shown or loading (nil: nothing playing), once `loaded`.
    private var loadedTrack: Track?
    private var loaded = false

    init(frame: NSRect) {
        super.init(frame: frame, chromeTitle: "LYRICS")
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = document
        document.contextMenu = { [weak self] in self?.contextMenu() }
        addSubview(scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(trackDidChange), name: .audioTrackDidChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit {
        timer?.invalidate()
        loadTask?.cancel()
    }

    override func layout() {
        super.layout()
        scroll.frame = contentArea
        document.relayout(width: scroll.contentSize.width, visibleHeight: scroll.contentSize.height, scale: controlScale)
        scrollToCurrentLine(animated: false)
        finishLayout()
    }

    override func refresh() {
        super.refresh()
        document.color = textColor
        document.needsDisplay = true
    }

    override func resume() {
        super.resume()
        load()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
    }

    override func suspend() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func trackDidChange() {
        if timer != nil { load() }
    }

    private func load() {
        let track = WindowManager.shared.audioEngine.currentTrack
        guard !loaded || loadedTrack?.id != track?.id else { return }
        loaded = true
        loadedTrack = track
        loadTask?.cancel()
        show(nil, message: track == nil ? "Nothing playing" : "Looking for lyrics…")
        guard let track else { return }
        loadTask = Task { @MainActor [weak self] in
            let lyrics = await LyricsProvider.lyrics(for: track)
            guard let self, !Task.isCancelled, self.loadedTrack?.id == track.id else { return }
            self.show(lyrics, message: lyrics == nil ? "No lyrics found" : nil)
        }
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let online = menu.addItem(withTitle: "Search Online (LRCLIB)", action: #selector(toggleOnlineLookup), keyEquivalent: "")
        online.target = self
        online.state = LyricsProvider.onlineLookup ? .on : .off
        online.toolTip = "Look up lyrics on lrclib.net for tracks that have none of their own. Sends the artist, title, album and length."
        let save = menu.addItem(withTitle: "Save Lyrics to File", action: #selector(saveLyrics), keyEquivalent: "")
        save.target = self
        save.isEnabled = document.lyrics != nil && loadedTrack.flatMap(LyricsProvider.saveTarget) != nil
        save.toolTip = "Writes the lyrics as a .lrc beside the track. An existing .lrc is never replaced."
        return menu
    }

    @objc private func toggleOnlineLookup() {
        LyricsProvider.onlineLookup.toggle()
        loaded = false
        load()
    }

    @objc private func saveLyrics() {
        guard let lyrics = document.lyrics, let target = loadedTrack.flatMap(LyricsProvider.saveTarget) else { return }
        do { try LyricsProvider.save(lyrics, to: target) } catch { NSAlert(error: error).runModal() }
    }

    private func show(_ lyrics: Lyrics?, message: String?) {
        document.lyrics = lyrics
        document.message = message
        document.relayout(width: scroll.contentSize.width, visibleHeight: scroll.contentSize.height, scale: controlScale)
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        tick()
    }

    private func tick() {
        let lineChanged = document.setTime(WindowManager.shared.audioEngine.currentTime)
        if lineChanged { scrollToCurrentLine(animated: true) }
    }

    private func scrollToCurrentLine(animated: Bool) {
        guard let rect = document.currentLineRect else { return }
        let clip = scroll.contentView
        let maxY = max(0, document.frame.height - clip.bounds.height)
        let origin = NSPoint(x: 0, y: min(maxY, max(0, rect.midY - clip.bounds.height / 2)))
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                clip.animator().setBoundsOrigin(origin)
            }
        } else { clip.setBoundsOrigin(origin) }
        scroll.reflectScrolledClipView(clip)
    }
}

/// The lines, laid out top to bottom and centred, each wrapped to the width.
private final class LyricsDocumentView: NSView {
    var lyrics: Lyrics? { didSet { currentLine = nil; currentWord = nil } }
    var message: String?
    var color: NSColor = .white
    var contextMenu: (() -> NSMenu?)?
    private var font = NSFont.systemFont(ofSize: 13)
    private var lineRects: [NSRect] = []
    private var currentLine: Int?
    private var currentWord: Int?

    override var isFlipped: Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { contextMenu?() }

    var currentLineRect: NSRect? { currentLine.map { lineRects[$0] } }

    /// Moves the highlight to `time`; true when the current line changed.
    func setTime(_ time: TimeInterval) -> Bool {
        let line = lyrics?.lineIndex(at: time)
        let word = line.flatMap { lyrics?.lines[$0].wordIndex(at: time) }
        guard line != currentLine || word != currentWord else { return false }
        let lineChanged = line != currentLine
        currentLine = line
        currentWord = word
        needsDisplay = true
        return lineChanged
    }

    func relayout(width: CGFloat, visibleHeight: CGFloat, scale: CGFloat) {
        font = .systemFont(ofSize: 13 * scale)
        let padding = 10 * scale
        let textWidth = max(1, width - padding * 2)
        // Timed lyrics pad half a view above and below, so the first and last lines can centre.
        var y = lyrics?.isSynced == true ? visibleHeight / 2 : padding
        lineRects = (lyrics?.lines ?? []).map { line in
            let height = attributed(line.text.isEmpty ? " " : line.text, color: color)
                .boundingRect(with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                              options: [.usesLineFragmentOrigin, .usesFontLeading]).height.rounded(.up)
            defer { y += height + 6 * scale }
            return NSRect(x: padding, y: y, width: textWidth, height: height)
        }
        y += lyrics?.isSynced == true ? visibleHeight / 2 : padding
        frame = NSRect(x: 0, y: 0, width: width, height: max(y, visibleHeight))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if let message {
            let text = attributed(message, color: color.withAlphaComponent(0.6))
            let height = text.boundingRect(with: NSSize(width: bounds.width, height: .greatestFiniteMagnitude),
                                           options: [.usesLineFragmentOrigin]).height
            text.draw(with: NSRect(x: 0, y: visibleRect.midY - height / 2, width: bounds.width, height: height),
                      options: [.usesLineFragmentOrigin])
            return
        }
        guard let lyrics else { return }
        let dim = lyrics.isSynced ? color.withAlphaComponent(0.45) : color
        for (index, rect) in lineRects.enumerated() where rect.intersects(dirtyRect) {
            let line = lyrics.lines[index]
            let text = attributed(line.text, color: index == currentLine ? color : dim)
            // Word-by-word: the words sung so far are bright, the rest of the line dim.
            if index == currentLine, let word = currentWord {
                let sung = line.words[...word].reduce(0) { $0 + $1.text.utf16.count }
                text.addAttribute(.foregroundColor, value: dim, range: NSRange(location: sung, length: text.length - sung))
            }
            text.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
    }

    private func attributed(_ string: String, color: NSColor) -> NSMutableAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return NSMutableAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}
