import CoreGraphics
import Foundation

/// How far the listener has scrolled a `browse` list, and the size of its entries, which are all alike: only those in view
/// are laid out, so a list of thousands costs a frame no more than a short one. A shelf (`browse` on a node of its own) moves
/// an entry with each `step` points and comes to rest on one.
struct PlexampListView {
    /// How a shelf's node has it (skins.md, the library's key table).
    struct Shelf: Equatable {
        /// Entries it stops short of each end.
        var inset: CGFloat = 0
        /// Whether it rests on an entry, and whether that one is then the picked one.
        var snaps = true, picks = false
    }

    /// How far it is scrolled, in points of `pitch` an entry.
    private(set) var offset: CGFloat = 0
    /// From one entry to the next, known once a frame has laid some out; a shelf's `step`.
    private(set) var pitch: CGFloat = 0
    /// How much of it shows, along the way it goes.
    private(set) var extent: CGFloat = 0
    private(set) var count = 0
    private(set) var shelf: Shelf?
    /// From one of its `browse` rows to the next, and how much of them shows, while a shelf of the same list is up and has the place.
    private var rowSize: (pitch: CGFloat, extent: CGFloat)?
    /// Whether the list is to begin at the one playing when its page comes up.
    var startsAtCurrent = false
    /// Whether the pointer holds it still (a thumb or a shelf dragged by hand): it is not let be until it is let go.
    var isHeld = false
    /// Where the picked entry was when last looked at, and the one a swipe has come to rest on since, for the library to pick.
    var pickedSeen = -1
    var rested: Int?

    private var movedAt: TimeInterval = 0, advancedAt: TimeInterval = 0
    /// The entry a shelf is on its way to, and whether it is to look for one once it is let be.
    private var goal: CGFloat?
    private var isLoose = false
    /// Before its first frame: enough to fill any window.
    private static let firstRows = 24
    /// How long a shelf waits for more before it looks for its entry, and how quickly it then goes there. Not from the spec; a
    /// nudged shelf was back within 1.2 s in Plexamp 5.1.0-beta.6.
    static let rests: TimeInterval = 0.15
    private static let pace = 0.08

    /// The least and the most it is scrolled, a shelf too short for its insets being held at its middle.
    private var bounds: ClosedRange<CGFloat> {
        guard let shelf else { return 0...max(0, CGFloat(count) * pitch - extent) }
        let last = CGFloat(max(0, count - 1)), inset = min(shelf.inset, last / 2)
        return inset * pitch...(last - inset) * pitch
    }
    var at: CGFloat { pitch > 0 ? offset / pitch : 0 }
    var share: CGFloat { bounds.upperBound > bounds.lowerBound ? (offset - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound) : 0 }
    var page: CGFloat { count > 0 && pitch > 0 ? min(1, extent / (CGFloat(count) * pitch)) : 1 }
    var isMoving: Bool { goal != nil || ProcessInfo.processInfo.systemUptime - movedAt < Self.rests }

    /// The rows in view of a list of `count`, and one after: `item.index` is 0 for the first that shows (measured in Plexamp 5.1.0-beta.6).
    func rows(of count: Int) -> Range<Int> {
        guard pitch > 0 else { return 0..<min(count, Self.firstRows) }
        let first = min(max(0, Int(offset / pitch)), count)
        return first..<min(count, max(first, Int((offset + extent) / pitch) + 2))
    }

    /// Takes the size of a list as laid out, or of a shelf; where it has got to stays, however far apart its entries now are.
    mutating func measure(pitch: CGFloat, extent: CGFloat, count: Int, shelf: Shelf? = nil) {
        if self.pitch > 0 { offset *= pitch / self.pitch }
        (self.pitch, self.extent, self.shelf) = (pitch, extent, shelf)
        if shelf == nil { rowSize = nil }
        hold(count: count)
    }

    /// Takes the size of its `browse` rows beside a shelf of the same list.
    mutating func measureRows(pitch: CGFloat, extent: CGFloat) { rowSize = (pitch, extent) }

    /// The list as its `browse` rows show it: beside a shelf, as near to the shelf's place as they go.
    // ponytail: the shelf's `inset` then holds the rows off their own ends too; no skin has both.
    var asRows: PlexampListView {
        guard let rowSize else { return self }
        var rows = self
        (rows.pitch, rows.extent, rows.shelf) = (rowSize.pitch, rowSize.extent, nil)
        rows.offset = rows.bounded(at * rowSize.pitch)
        return rows
    }

    /// Scrolls its `browse` rows `delta` points, and a shelf of the same list with them.
    mutating func scrollRows(by delta: CGFloat) {
        let rows = asRows
        // Held at an end of the rows, which is not the shelf's place, a delta that moves nothing moves nothing here.
        let target = rows.bounded(rows.offset - delta)
        guard target != rows.offset else { return }
        move(to: target * pitch / max(rows.pitch, 0.001))
    }

    /// Takes the length of a list; one that got shorter is held to its end. Before its rows are chosen, as a list with none laid out is never measured.
    mutating func hold(count: Int) {
        self.count = count
        offset = bounded(offset)
        // A goal set before the list got shorter, or its inset grew, is brought within the bounds too, or it is never let be.
        if let goal, pitch > 0 { self.goal = bounded(goal * pitch) / pitch }
    }

    private func bounded(_ offset: CGFloat) -> CGFloat { min(max(bounds.lowerBound, offset), bounds.upperBound) }

    /// Scrolls it `delta` points of an entry every `step`.
    mutating func scroll(by delta: CGFloat) { move(to: offset - delta) }

    /// Puts it a share of the way along, as its scroll bar says.
    mutating func scroll(toShare share: CGFloat) { move(to: bounds.lowerBound + share * (bounds.upperBound - bounds.lowerBound)) }

    private mutating func move(to offset: CGFloat) {
        self.offset = bounded(offset)
        (goal, isLoose, movedAt) = (nil, shelf?.snaps == true, ProcessInfo.processInfo.systemUptime)
    }

    /// Puts an entry where the shelf rests, at once or on its way.
    mutating func go(to index: Int, slides: Bool) {
        isLoose = false
        goal = slides ? bounded(CGFloat(index) * pitch) / max(pitch, 0.001) : nil
        if !slides { offset = bounded(CGFloat(index) * pitch) }
    }

    /// Moves a shelf on to the entry it is to rest on.
    mutating func advance(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let dt = now - advancedAt
        advancedAt = now
        guard pitch > 0 else { return }
        if isLoose, !isHeld, now - movedAt >= Self.rests {
            isLoose = false
            goal = bounded(at.rounded() * pitch) / pitch
            if shelf?.picks == true { rested = Int(at.rounded()) }
        }
        guard let goal else { return }
        let next = goal + (at - goal) * CGFloat(exp(-max(0, dt) / Self.pace))
        let isThere = abs(next - goal) < 0.002
        offset = (isThere ? goal : next) * pitch
        if isThere { self.goal = nil }
    }
}
