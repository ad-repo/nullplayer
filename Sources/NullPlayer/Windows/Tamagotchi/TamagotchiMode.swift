import AppKit

/// Tamagotchi mode: every NullPlayer window gives way to one egg with a pet in it that lives on what is played.
/// A double-click on the egg brings the windows back. `PetKeeper` keeps the pet, on screen or not.
final class TamagotchiMode {
    static let shared = TamagotchiMode()

    /// Everything the user reads of the name comes from here.
    static let title = "Tamagotchi Mode"

    private static let petKey = "tamagotchiPet"
    private static let lcdKey = "tamagotchiLCDLook"
    private static let sizeKey = "tamagotchiSize"
    private static let originKey = "tamagotchiOrigin"

    private var overlay: PetOverlay?
    private var changes: NSObjectProtocol?

    var isActive: Bool { overlay != nil }

    /// The folder of an added pet, or nil for NullPlayer's own.
    var pet: String? {
        get { UserDefaults.standard.string(forKey: Self.petKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.petKey)
            shownLook = nil
            failedLook = nil
            updateLook()
        }
    }

    var isLCD: Bool {
        get { UserDefaults.standard.object(forKey: Self.lcdKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.lcdKey)
            overlay?.screenView.isLCD = newValue
        }
    }

    var size: PetEggSize {
        get { UserDefaults.standard.string(forKey: Self.sizeKey).flatMap(PetEggSize.init) ?? .large }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.sizeKey)
            guard let overlay else { return }
            // About its middle.
            let old = overlay.frame, size = newValue.size
            let moved = CGRect(x: old.midX - size.width / 2, y: old.midY - size.height / 2, width: size.width, height: size.height)
            overlay.setFrame(Self.place(moved, on: NSScreen.screens.map(\.visibleFrame), fallback: overlay.screen?.visibleFrame ?? old), display: true)
            overlay.invalidateShadow()
        }
    }

    func enter() {
        guard let main = WindowManager.shared.mainWindowController?.window, let screen = main.screen ?? NSScreen.main,
              let standIn = WindowStandIn.begin(onRestore: { [weak self] in self?.leave() }) else { return }
        PetKeeper.shared.ensurePet()
        let size = self.size.size
        let saved = UserDefaults.standard.string(forKey: Self.originKey).map(NSPointFromString)
        let overlay = PetOverlay(frame: Self.place(CGRect(origin: saved ?? CGPoint(x: main.frame.midX - size.width / 2, y: main.frame.midY - size.height / 2), size: size),
                                                   on: NSScreen.screens.map(\.visibleFrame), fallback: screen.visibleFrame),
                                 tint: .petShell(from: main.contentView?.displayedPicture())) { standIn.restore() }
        self.overlay = overlay
        shownLook = nil
        failedLook = nil
        overlay.screenView.isLCD = isLCD
        updateLook()
        changes = NotificationCenter.default.addObserver(forName: PetKeeper.didChange, object: nil, queue: .main) { [weak self] _ in self?.updateLook() }
        overlay.appear()
        standIn.hide()
        NSLog("Tamagotchi: the windows gave way to the egg")
    }

    private func leave() {
        guard let overlay else { return }
        UserDefaults.standard.set(NSStringFromPoint(overlay.frame.origin), forKey: Self.originKey)
        self.overlay = nil
        changes.map(NotificationCenter.default.removeObserver)
        changes = nil
        overlay.dismiss()
        NSLog("Tamagotchi: windows restored")
    }

    /// `egg` moved so that the whole egg is on the screen it is mostly on, or on `fallback`.
    static func place(_ egg: CGRect, on screens: [CGRect], fallback: CGRect) -> CGRect {
        let area = screens.first { $0.contains(CGPoint(x: egg.midX, y: egg.midY)) } ?? fallback
        return CGRect(x: max(area.minX, min(egg.minX, area.maxX - egg.width)), y: max(area.minY, min(egg.minY, area.maxY - egg.height)),
                      width: egg.width, height: egg.height)
    }

    // MARK: - The pet's look

    private var shownLook: URL?
    /// A pet folder that failed to load: not tried again until the pet is chosen anew.
    private var failedLook: URL?

    /// Gives the screen the pictures for the pet's stage, if they are not up already.
    private func updateLook() {
        guard let screen = overlay?.screenView, let life = PetKeeper.shared.life else { return }
        if let pet {
            let folder = PetPack.userDirectory.appendingPathComponent(pet)
            if show(folder, growing: true, on: screen) { return }
        }
        // Its own pets, and what stands in for an added one that has gone from the folder.
        guard let own = PetPack.bundled(life.stage() == .adult ? "adult" : "baby") else { return }
        _ = show(own, growing: false, on: screen)
    }

    private func show(_ folder: URL, growing: Bool, on screen: PetScreen) -> Bool {
        if folder == shownLook { return true }
        if folder == failedLook { return false }
        do {
            screen.pack = try PetPack(folder: folder)
        } catch {
            failedLook = folder
            NSLog("Tamagotchi: %@ could not be shown: %@", folder.lastPathComponent, error.localizedDescription)
            return false
        }
        screen.growsInSize = growing
        shownLook = folder
        return true
    }
}
