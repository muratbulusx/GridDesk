import Foundation

/// Remembers where recently vanished items were, so they return to their place. Covers "Put Back" from the
/// Trash, undo, and apps that save by replacing the file (the name disappears for a moment).
public struct CellMemory {
    private struct Entry {
        let cell: Cell
        let renamedTo: String?
        let date: Date
    }

    private var entries: [String: Entry] = [:]
    private let maxAge: TimeInterval
    /// An app that saves safely renames the old file away and creates the new one right after.
    private let replaceWindow: TimeInterval

    public init(maxAge: TimeInterval = 600, replaceWindow: TimeInterval = 5) {
        self.maxAge = maxAge
        self.replaceWindow = replaceWindow
    }

    public mutating func remember(_ name: String, at cell: Cell, renamedTo: String? = nil, now: Date = Date()) {
        entries[name] = Entry(cell: cell, renamedTo: renamedTo, date: now)
    }

    /// Gives every name in `names` that has no cell in `layout` its remembered one (or the nearest free cell).
    public mutating func restore(_ names: [String], into layout: [String: Cell], in grid: GridMetrics,
                                 now: Date = Date()) -> [String: Cell] {
        entries = entries.filter { _, e in now.timeIntervalSince(e.date) < (e.renamedTo == nil ? maxAge : replaceWindow) }
        var result = layout
        var returning: [String: Cell] = [:]
        for name in names where result[name] == nil {
            guard let entry = entries.removeValue(forKey: name) else { continue }
            if let other = entry.renamedTo, result[other] == entry.cell {
                // The old version was renamed away and took the cell with it: the real file gets it back.
                result[name] = entry.cell
                result[other] = LayoutEngine.nearestFree(to: entry.cell, occupied: Set(result.values), in: grid) ?? entry.cell
            } else {
                returning[name] = entry.cell
            }
        }
        return LayoutEngine.merging(returning, into: result, in: grid)
    }
}
