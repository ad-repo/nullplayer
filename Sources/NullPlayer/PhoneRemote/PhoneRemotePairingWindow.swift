import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// The window with the QR code that pairs a phone.
@MainActor
enum PhoneRemotePairingWindow {
    private static var window: NSWindow?

    /// Read anew each time: the Mac's address and the key can both have changed.
    static func show() {
        let content = NSHostingController(rootView: PhoneRemotePairingView(url: PhoneRemoteServer.pairingURL))
        if let window {
            window.contentViewController = content
        } else {
            let window = NSWindow(contentViewController: content)
            window.title = "Phone Remote"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The code on show stopped working: the remote was switched off.
    static func close() { window?.close() }

    static func qrCode(for text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let code = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: code, size: output.extent.size)
    }
}

private struct PhoneRemotePairingView: View {
    let url: URL?

    var body: some View {
        VStack(spacing: 16) {
            if let url, let code = PhoneRemotePairingWindow.qrCode(for: url.absoluteString) {
                Text("Scan with your phone's camera").font(.headline)
                Image(nsImage: code)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 220, height: 220)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("QR code that pairs a phone")
                Text("The phone has to be on the same network as this Mac. Anyone with this code can control "
                    + "playback until you choose Unpair All Phones.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                }
            } else {
                Text("This Mac isn't on a network").font(.headline)
                Text("Connect it to the network your phone uses, then choose Show QR Code again.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(width: 320)
    }
}
