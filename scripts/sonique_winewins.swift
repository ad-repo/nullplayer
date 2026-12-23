// Prints every on-screen window owned by a Wine process: id x y width height title. With process ids as
// arguments, only the windows those processes own (the AIMP oracle passes AIMP.exe's).
// winhelper filters to NullPlayer's windows; Wine's are owned by the preloader, so they need this.
import CoreGraphics

// A pid that does not parse must not be dropped: with none left the filter would list every Wine window.
let pids = Set(CommandLine.arguments.dropFirst().map { arg -> Int in
    guard let pid = Int(arg) else {
        fputs("usage: sonique_winewins [pid…]: not a pid: \(arg)\n", stderr)
        exit(2)
    }
    return pid
})
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in windows where (w["kCGWindowOwnerName"] as? String ?? "").lowercased().contains("wine")
    && (pids.isEmpty || pids.contains(w["kCGWindowOwnerPID"] as? Int ?? -1)) {
    let b = w["kCGWindowBounds"] as? [String: Any] ?? [:]
    print(w["kCGWindowNumber"] ?? 0, b["X"] ?? 0, b["Y"] ?? 0, b["Width"] ?? 0, b["Height"] ?? 0,
          w["kCGWindowName"] as? String ?? "")
}
