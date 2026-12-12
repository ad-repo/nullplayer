import AppKit

extension NSWindow {
    /// Never seen: transparent, however the code under test orders it.
    func makeUnseen() {
        alphaValue = 0
    }

    /// Ordered in, so it reads as shown to the code under test, but never seen: a test shows no window.
    func orderInUnseen() {
        makeUnseen()
        orderFront(nil)
    }
}
