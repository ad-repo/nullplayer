import AppKit

// MARK: - The Mini Player

extension AIMPSkinMainWindowController {
    /// AIMP 5.40's minimize to the tray with the Mini Player on: the skin's Minimize key (and the tray
    /// toggle, its alias) show the skin's Mini Player in the deck's place. False where the skin has
    /// none drawing anything, where it is docked in the deck (the materializer shows no docked form on
    /// its own), or it is up already: the windows then go to the Dock.
    func showMiniPlayer() -> Bool {
        guard let runtime, let mini = runtime.skin.miniPlayer, forms.hasContent(mini.name),
              runtime.flow.miniPlayerIsWindowed, !runtime.flow.isVisible(mini.name) else { return false }
        runtime.setVisible(mini.name, true)
        return true
    }

    /// Whether the Mini Player holds `window` ordered out, to come back with the deck (`hideDeck`).
    func isHeldByMiniPlayer(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return hiddenWithDeck.contains { $0 === window }
    }

    /// The deck goes while the skin's Mini Player shows (its forms with it,
    /// `AIMPSkinFormWindowMaterializer.update`) and comes back when it hides or the skin goes. A deck
    /// brought back some other way (the Dock icon) hides the Mini Player; that hide updates the forms
    /// itself, re-entrantly, as the state's change does. With no skin running (one that failed to load
    /// while the Mini Player showed) there is no Mini Player: the deck comes back.
    func syncDeckWithMiniPlayer(_ deck: NSWindow) {
        let miniShown = runtime.map(showsMiniPlayer) ?? false
        switch (miniShown, deckHiddenForMiniPlayer) {
        case (true, false): hideDeck(deck)
        case (false, true): restoreDeck(deck)
        case (true, true) where deck.isVisible:
            restoreDeck(deck)
            runtime?.setVisible(AIMPFormRole.miniPlayerForm, false)
        default: break
        }
    }

    /// Whether `runtime`'s skin has a Mini Player drawing something, in a window of its own, and its
    /// state has it shown: one docked in the deck shows with it (row 163).
    private func showsMiniPlayer(_ runtime: AIMPSkinRuntime) -> Bool {
        guard runtime.flow.miniPlayerIsWindowed, let mini = runtime.skin.miniPlayer else { return false }
        return runtime.flow.isVisible(mini.name) && forms.hasContent(mini.name)
    }

    /// A window shown while the Mini Player holds it (the Windows menu, the video's own toggle) is no
    /// longer the Mini Player's to bring back: a later hide by the user must stick. Watched on the
    /// windows themselves, as a show reaches the screen whichever path made it.
    func watchHeldWindows() {
        if hiddenWithDeck.isEmpty {
            heldWindowsWatch.map(NotificationCenter.default.removeObserver)
            heldWindowsWatch = nil
        } else if heldWindowsWatch == nil {
            heldWindowsWatch = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let window = note.object as? NSWindow, window.isVisible else { return }
                MainActor.assumeIsolated { self?.hiddenWithDeck.removeAll { $0 === window } }
            }
        }
    }

    /// The deck goes, and NullPlayer's own windows with it (its equalizer, the library browser,
    /// Spectrum), as a minimize sends them: AIMP hides every window of its own behind the Mini Player.
    /// The skin's other forms are the materializer's, which hides them with the deck.
    private func hideDeck(_ deck: NSWindow) {
        deckHiddenForMiniPlayer = true
        let skinWindows = forms.materializedAuxiliaryWindows
        hiddenWithDeck = WindowManager.shared.visibleWindows().filter { window in
            window !== deck && !skinWindows.contains { $0 === window }
        }
        deck.orderOut(nil)
        hiddenWithDeck.forEach { $0.orderOut(nil) }
    }

    /// The deck and the windows `hideDeck` hid come back as they were.
    private func restoreDeck(_ deck: NSWindow) {
        deckHiddenForMiniPlayer = false
        pointerLeavesMiniPlayer?.cancel()
        pointerOverMiniPlayer = false
        let hidden = hiddenWithDeck
        hiddenWithDeck = []
        deck.makeKeyAndOrderFront(nil)
        hidden.forEach { $0.orderFront(nil) }
    }

    /// The windows still held come back as the controller goes (a switch to another family): the ones
    /// that outlive it (the video window, Equalizer Studio) have no one else to bring them back; the rest
    /// close with the family and reopen from its snapshot (`captureModeDependentLayout(countingHeld:)`).
    func releaseHeldWindows() {
        let held = hiddenWithDeck
        hiddenWithDeck = []
        deckHiddenForMiniPlayer = false
        held.forEach { $0.orderFront(nil) }
    }

    /// The pointer over the Mini Player or one of its children shows them; leaving, they go a moment
    /// later, so crossing from the one onto the other keeps them.
    func skinView(_ view: AIMPSkinMainView, pointerIsInside inside: Bool) {
        guard let name = view.formName, let runtime,
              name == AIMPFormRole.miniPlayerForm || runtime.skin.isMiniPlayerChild(name) else { return }
        pointerLeavesMiniPlayer?.cancel()
        if inside {
            pointerOverMiniPlayer = true
            updateCompanionVisibility()
            return
        }
        let leave = DispatchWorkItem { [weak self] in
            self?.pointerOverMiniPlayer = false
            self?.updateCompanionVisibility()
        }
        pointerLeavesMiniPlayer = leave
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: leave)
    }
}
