// Text in window captures, by Vision: one line per recognised string, "<file>\t<text>".
//
//   capture_ocr <png>...
//
// Used to count, over a pairing's captures, which skins show a given text form (the *OCR* counts in
// tasks/AIMP_TASKS.md rows 77–85). Small or stylised text is missed, so a count is a floor. A file
// that cannot be read or recognised is named on stderr and the exit status is 1, so a failed image
// is never counted as one with no text; a path holding a tab or newline is refused (it would break
// the TSV). About 4 s an image; run several at once, each batch to its own file: parallel workers
// sharing one output file can split a row, since stdio flushes in blocks, and POSIX does not make
// their writes to the file atomic. Then merge the parts:
//   mkdir ocr-parts && find <dir> -name '*.png' -print0 | xargs -0 -n 20 -P 8 sh -c \
//     '<bin> "$@" > "$(mktemp ocr-parts/XXXXXX)"' sh
//   cat ocr-parts/* > ocr.tsv
// Build: swiftc -O scripts/capture_ocr.swift -o "$HOME/Library/Application Support/NullPlayer/AIMPOracle/ocr"
import AppKit
import Vision

func fail(_ path: String, _ why: String) {
    FileHandle.standardError.write("capture_ocr: \(path): \(why)\n".data(using: .utf8)!)
    failed = true
}
var failed = false
for path in CommandLine.arguments.dropFirst() {
    guard !path.contains("\t"), !path.contains("\n") else { fail(path, "tab or newline in the path"); continue }
    guard let image = NSImage(contentsOfFile: path),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fail(path, "not an image"); continue }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false  // "00:00:01:00" and "353 kbps" are not words
    do { try VNImageRequestHandler(cgImage: cg).perform([request]) } catch { fail(path, "\(error)"); continue }
    for observation in request.results ?? [] {
        if let text = observation.topCandidates(1).first?.string { print("\(path)\t\(text)") }
    }
}
exit(failed ? 1 : 0)
