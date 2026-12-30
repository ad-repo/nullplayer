import Foundation

/// The embedded pages the surface coordinator opens, closes and asks about. A ClassicPro strip owns
/// the pages that are its tabs (B350); every other page is whatever the skin's holders show.
extension WinampModernMainWindowController {
    /// Bring the player forward and show the page: select its tab, or ask the skin for it.
    func revealEmbeddedPage(_ kind: WinampModernComponentKind, scripts: WinampModernScriptRuntime,
                            allowAutoOpenFallback: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        defer { skinView?.needsDisplay = true }
        if let strip = classicProTabs, let tab = strip.tab(for: kind) {
            // During the load a reveal is the session restore, and the strip has restored its own
            // tabs: selecting Playlist then closed the side view and the engine reopened a Media
            // Library tab the user had closed (B358).
            if scripts.loadHasSettled || !tab.isInStrip { strip.open(tab) }
            return true
        }
        return revealEmbeddedSurface(kind, scripts: scripts, allowAutoOpenFallback: allowAutoOpenFallback)
    }

    /// `WINAMP_MODERN_NO_LOOKFOR_REVEAL=1`: the A/B switch for B385 (`harness.md`): a reveal no longer
    /// asks the skin `onLookForComponent` after its `onGetCancelComponent` left no holder visible.
    private static let lookForComponentRevealDisabled =
        ProcessInfo.processInfo.environment["WINAMP_MODERN_NO_LOOKFOR_REVEAL"] == "1"

    /// Tuneup_v1 (B385): its `onGetCancelComponent` only *hides* the inline playlist group; the group is
    /// shown by `onLookForComponent`, the event a skin answers with where it hosts the component. A
    /// skin whose cancel handler did not put a holder on screen is asked that next. True when it did.
    func skinHostsComponent(_ kind: WinampModernComponentKind, guid: String,
                            scripts: WinampModernScriptRuntime) -> Bool {
        guard !Self.lookForComponentRevealDisabled else { return false }
        let answered: Int
        do {
            answered = try scripts.dispatchSystem(event: "onlookforcomponent", arguments: [.string(guid)])
        } catch {
            // A skin handler that throws is the skin's fault; the reveal goes on to the autoopen fallback.
            #if DEBUG
            NSLog("WinampModern reveal %@ onLookForComponent threw %@", kind.rawValue, String(describing: error))
            #endif
            return false
        }
        return answered > 0 && hasVisibleHolder(kind)
    }

    /// Put the page away: take its tab out of the strip, or tell the skin it is going.
    func concealEmbeddedPage(_ kind: WinampModernComponentKind, scripts: WinampModernScriptRuntime) {
        defer { skinView?.needsDisplay = true }
        if let strip = classicProTabs, let tab = strip.tab(for: kind) {
            strip.close(tab)
        } else {
            concealEmbeddedSurface(kind, scripts: scripts)
        }
    }

    /// Whether the player draws the page: its tab is in the strip, or a holder of its kind is visible.
    func showsEmbeddedPage(_ kind: WinampModernComponentKind) -> Bool {
        if let tab = classicProTabs?.tab(for: kind) { return tab.isInStrip }
        return hasVisibleHolder(kind)
    }

    /// The other half of the reveal contract: `System.onGetCancelComponent(guid, false)` tells the
    /// skin a component is going away, and the skin picks what fills its place — ClassicPro's
    /// `openDefaultTab` switches the SUI to another tab, or folds the side playlist away (B350).
    /// No fallback: a skin that leaves the holder up has declined, and the page stays.
    private func concealEmbeddedSurface(_ kind: WinampModernComponentKind,
                                        scripts: WinampModernScriptRuntime) {
        guard let guid = WinampModernComponentRegistry.canonicalGUID(for: kind) else { return }
        let handled = (try? scripts.dispatchSystem(event: "ongetcancelcomponent",
                                                   arguments: [.string(guid), .boolean(false)])) ?? 0
        #if DEBUG
        NSLog("WinampModern conceal %@ guid=%@ handlers=%d", kind.rawValue, guid, handled)
        #else
        _ = handled
        #endif
    }

    /// Show the library in the skin's own window at launch, instead of waiting for the user to pick
    /// Windows → Library Browser.
    ///
    /// cPro-Bento opens on its Media Library tab, but the holder that tab displays is only built when
    /// the component is *revealed* — so the default view was an empty pane until you opened the
    /// library from the menu. Revealing it once here is the same route the menu takes, so there is no
    /// second code path to keep in step. Only for a skin that actually embeds the library: one that
    /// declares its own library window, or falls back to the classic one, is left alone so nothing
    /// pops open a window at launch.
    func revealEmbeddedLibraryAtStartup() {
        // A ClassicPro strip restores its own tabs, and revealing the library would pull a Media
        // Library tab the user closed back into the strip (B350).
        guard classicProTabs == nil,
              let coordinator = surfaceCoordinator, coordinator.isEmbedded(.library) else { return }
        // A page the user left closed stays closed: Big Bento restores its own collapsed player, and
        // the announcement would open the library in it again.
        if let configuration = loadedSkin?.configuration,
           WinampModernSkinState.libraryPageWasShown(in: configuration) == false { return }
        // Startup is advisory: let the skin reconcile its own selected tab from
        // onGetCancelComponent, but do not force hidden ancestors visible behind its bookkeeping.
        // Explicit user/script reveals still retain the Wasabi `autoopen` fallback below.
        coordinator.showSurface(.library, allowEmbeddedAutoOpenFallback: false)
        skinView?.needsLayout = true
        skinView?.needsDisplay = true
    }

    /// The skin is going away: store which pages the next launch should find open.
    func recordPagesForNextLaunch() {
        classicProTabs?.recordClosedTabs()
        recordEmbeddedLibraryPage()
    }

    /// Store whether the library page is on screen, for the next launch's
    /// `revealEmbeddedLibraryAtStartup`: as the skin goes away, and as the player leaves a layout, since
    /// a shade it is then quit from has no library to read. A ClassicPro strip records its own tabs, and
    /// a skin put away before its load settled is still restoring its page.
    func recordEmbeddedLibraryPage() {
        guard classicProTabs == nil, surfaceCoordinator?.isEmbedded(.library) == true,
              let view = skinView, view.scripts.loadHasSettled, let loadedSkin,
              let shown = Self.showsPage(.library, in: view.renderer) else { return }
        WinampModernSkinState.setLibraryPageWasShown(shown, in: loadedSkin.configuration)
    }

    /// Whether the active layout shows the page, or nil when the layout has no holder for it: a player
    /// left in its shade says nothing about the page in its normal layout.
    static func showsPage(_ kind: WinampModernComponentKind, in renderer: WasabiSceneRenderer) -> Bool? {
        guard holds(kind, in: renderer.layout) else { return nil }
        return renderer.componentHolders().contains { $0.kind == kind }
    }

    /// Whether the subtree declares a holder of this kind, visible or not.
    private static func holds(_ kind: WinampModernComponentKind, in object: WasabiObject) -> Bool {
        (WinampModernComponentRegistry.isHolderElement(object.tag)
            && WasabiSceneRenderer.componentKind(of: object) == kind)
            || object.children.contains { holds(kind, in: $0) }
    }

    /// A skin can hold a component in another layout of the player rather than in this one:
    /// AmpTunes_III's Video tab is a layout of its own (`iWinamp Video`), reached by the skin's
    /// `action="SWITCH"` button. This switches there, as that button does, and the window takes that
    /// layout's size; left to the `autoopen` fallback, which only searches the active layout, a film
    /// opened in NullPlayer's own window and jumped into the tab only when the user picked it.
    /// Every layout holding the component is tried in order; if none shows it, the layout the user
    /// was on is restored.
    func revealBySwitchingLayout(_ kind: WinampModernComponentKind) -> Bool {
        guard let view = skinView else { return false }
        let active = view.renderer.layout
        let candidates = view.renderer.container.children.filter {
            $0.tag.is(.layout) && $0.stableID != active.stableID && Self.holds(kind, in: $0)
        }
        guard !candidates.isEmpty else { return false }
        // The library page is the user's in the layout they leave, not in the ones tried here.
        recordEmbeddedLibraryPage()
        let recordOnSwitch = view.willSwitchLayout
        view.willSwitchLayout = nil
        defer { view.willSwitchLayout = recordOnSwitch }
        for target in candidates {
            if let id = target.xmlID, view.activateLayout(id: id), hasVisibleHolder(kind) { return true }
        }
        // None showed it (its holder hidden there too): put the user's layout back, so the
        // `autoopen` fallback after this works on the layout that is on screen.
        if view.renderer.layout.stableID != active.stableID, let id = active.xmlID {
            _ = view.activateLayout(id: id)
        }
        return false
    }
}
