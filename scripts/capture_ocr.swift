// Text in window captures, by Vision: one line per recognised string, "<file>\t<text>".
//
//   capture_ocr <png>...
//
// Used to count, over a pairing's captures, which skins show a given text form (the *OCR* counts in
// tasks/AIMP_TASKS.md rows 77–85). Small or stylised text is missed, so a count is a floor.
// About 4 s an image; run several at once: find <dir> -name '*.png' -print0 | xargs -0 -n 20 -P 8 <bin>
// Build: swiftc -O scripts/capture_ocr.swift -o "$HOME/Library/Application Support/NullPlayer/AIMPOracle/ocr"
import AppKit
import Vision

for path in CommandLine.arguments.dropFirst() {
    guard let image = NSImage(contentsOfFile: path),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false  // "00:00:01:00" and "353 kbps" are not words
    try? VNImageRequestHandler(cgImage: cg).perform([request])
    for observation in request.results ?? [] {
        if let text = observation.topCandidates(1).first?.string { print("\(path)\t\(text)") }
    }
}
