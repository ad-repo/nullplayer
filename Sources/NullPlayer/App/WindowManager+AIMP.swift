import Foundation

/// The AIMP skin's own library, as the library routing in `WindowManager` reaches it.
extension WindowManager {
    /// The AIMP skin's embedded library browser, when the skin draws its library lists.
    var aimpLibraryHost: AIMPSkinLibraryHost? {
        guard uiMode.controllerFamily == .aimp, let controller = mainWindowController as? AIMPSkinMainWindowController,
              controller.drawsSurface(.library) else { return nil }
        return controller.libraryHost
    }
}
