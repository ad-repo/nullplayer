import AppKit

extension AIMPSkinMainView {
    /// `AIMP_RESIZE_TRACE=1`: each frame that lands, its size against the window's, adopted or
    /// dropped, and its cost. A frame shown at another size than its window's is an error line.
    func traceResize(_ output: AIMPSkinFrameScheduler.RenderOutput, adopted: Bool) {
        guard AIMPSkinTrace.resize else { return }
        func text(_ size: CGSize?) -> String { size.map { "\(Int($0.width))x\(Int($0.height))" } ?? "-" }
        let window = CGSize(width: bounds.width / uiScale, height: bounds.height / uiScale)
        let crop = drawnFrame.map { $0.imageRect(shownRect) } ?? .zero
        let image = drawnFrame.map { CGRect(x: 0, y: 0, width: $0.image.width, height: $0.image.height) } ?? .zero
        // A form's view draws before it has a window (`AIMPSkinFormWindowMaterializer`): only a window's size is compared.
        let windowMismatch = self.window != nil && window != shownRect.size
        let mismatch = adopted && output.frame != nil && (output.size != settledCanvas || windowMismatch || !image.contains(crop))
        NSLog("[aimp/resize]%@ %@ frame=%@ settled=%@ window=%@ shown=%@ canvas=%@ drag=%@ draw=%.1fms measure=%.1fms",
              mismatch ? " ERROR mismatch" : "", adopted ? "adopted" : "dropped", text(output.size), text(settledCanvas), text(window),
              text(shownRect.size), text(sizing.canvas), sizing.drag == nil ? "no" : "yes",
              output.cost.draw * 1000, output.cost.measure * 1000)
    }
}
