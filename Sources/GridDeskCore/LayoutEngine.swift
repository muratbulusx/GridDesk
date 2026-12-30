import Foundation

/// Pure functions that decide which grid cell every desktop item occupies.
/// `ID` is whatever identifies an item (GridDesk uses the file name).
public enum LayoutEngine {

    /// First free cell in column-major order (top-left first), or nil when the grid is full.
    public static func firstFree(occupied: Set<Cell>, in grid: GridMetrics) -> Cell? {
        for c in 0..<grid.columns {
            for r in 0..<grid.rows {
                let cell = Cell(col: c, row: r)
                if !occupied.contains(cell) { return cell }
            }
        }
        return nil
    }

    /// Free cell closest to `target` (Euclidean in cell units; ties broken column-major), or nil when full.
    public static func nearestFree(to target: Cell, occupied: Set<Cell>, in grid: GridMetrics) -> Cell? {
        let t = grid.clamp(target)
        if !occupied.contains(t) { return t }
        var best: Cell?
        var bestDist = Int.max
        let maxRadius = max(grid.columns, grid.rows)
        var radius = 1
        while radius <= maxRadius {
            // Scan the square ring at `radius`; stop once a ring produced a hit and no later ring can beat it.
            for dc in -radius...radius {
                for dr in -radius...radius where abs(dc) == radius || abs(dr) == radius {
                    let cell = Cell(col: t.col + dc, row: t.row + dr)
                    guard grid.contains(cell), !occupied.contains(cell) else { continue }
                    let d = dc * dc + dr * dr
                    if d < bestDist || (d == bestDist && best.map({ Cell.columnMajorLess(cell, $0) }) == true) {
                        best = cell
                        bestDist = d
                    }
                }
            }
            // Any cell on ring r+1 has distance >= (r+1)^2. Stop only when it is strictly better,
            // so an equally near cell on the next ring can still win the column-major tie break.
            if best != nil && bestDist < (radius + 1) * (radius + 1) { break }
            radius += 1
        }
        return best
    }

    /// Where items go when the grid is completely full: they stack on the last cell.
    public static func overflowCell(in grid: GridMetrics) -> Cell {
        Cell(col: grid.columns - 1, row: grid.rows - 1)
    }

    /// Keeps every item at its saved cell when that cell is inside the grid and not taken by an earlier item.
    /// Items without a valid saved cell are placed: out-of-grid ones near their clamped cell,
    /// brand-new ones in the first free cell from the top-left (in the order given).
    public static func place<ID: Hashable>(ids: [ID], saved: [ID: Cell], in grid: GridMetrics) -> [ID: Cell] {
        var result: [ID: Cell] = [:]
        var occupied = Set<Cell>()
        var outOfGrid: [ID] = []
        var fresh: [ID] = []

        for id in ids {
            if let cell = saved[id] {
                if grid.contains(cell), !occupied.contains(cell) {
                    result[id] = cell
                    occupied.insert(cell)
                } else {
                    outOfGrid.append(id)
                }
            } else {
                fresh.append(id)
            }
        }
        for id in outOfGrid {
            let cell = nearestFree(to: saved[id]!, occupied: occupied, in: grid) ?? overflowCell(in: grid)
            result[id] = cell
            occupied.insert(cell)
        }
        for id in fresh {
            let cell = firstFree(occupied: occupied, in: grid) ?? overflowCell(in: grid)
            result[id] = cell
            occupied.insert(cell)
        }
        return result
    }

    /// Lays items out one after another, column-major from the top-left (Windows "Auto arrange").
    /// `ids` must already be sorted.
    public static func arranged<ID: Hashable>(ids: [ID], in grid: GridMetrics) -> [ID: Cell] {
        var result: [ID: Cell] = [:]
        let cells = grid.allCells
        for (i, id) in ids.enumerated() {
            result[id] = i < cells.count ? cells[i] : overflowCell(in: grid)
        }
        return result
    }

    /// Moves a group of items by the offset `to - from` (the cell the drag started on and the drop cell).
    /// Items keep their relative arrangement; any that would land outside the grid or on another item
    /// go to the nearest free cell instead.
    public static func move<ID: Hashable>(ids moving: [ID], from anchor: Cell, to target: Cell,
                                          layout: [ID: Cell], in grid: GridMetrics) -> [ID: Cell] {
        let movingSet = Set(moving)
        var result = layout
        var occupied = Set(layout.compactMap { movingSet.contains($0.key) ? nil : $0.value })
        let dc = target.col - anchor.col
        let dr = target.row - anchor.row

        // Place items closest to the anchor first so the grabbed item lands exactly where it was dropped.
        let ordered = moving.filter { layout[$0] != nil }.sorted { a, b in
            let ca = layout[a]!, cb = layout[b]!
            let da = abs(ca.col - anchor.col) + abs(ca.row - anchor.row)
            let db = abs(cb.col - anchor.col) + abs(cb.row - anchor.row)
            return da != db ? da < db : Cell.columnMajorLess(ca, cb)
        }
        for id in ordered {
            let old = layout[id]!
            let desired = Cell(col: old.col + dc, row: old.row + dr)
            let cell: Cell
            if grid.contains(desired), !occupied.contains(desired) {
                cell = desired
            } else {
                cell = nearestFree(to: desired, occupied: occupied, in: grid) ?? old
            }
            result[id] = cell
            occupied.insert(cell)
        }
        return result
    }

    /// Adds `extra` to `layout` without disturbing it: an item whose cell is taken goes to the nearest free one.
    /// Cells outside the grid are kept as a preference for when the grid grows again.
    public static func merging<ID: Hashable & Comparable>(_ extra: [ID: Cell], into layout: [ID: Cell],
                                                          in grid: GridMetrics) -> [ID: Cell] {
        var result = layout
        var occupied = Set(layout.values)
        for (id, cell) in extra.sorted(by: { $0.key < $1.key }) where result[id] == nil {
            let target = occupied.contains(cell) ? nearestFree(to: cell, occupied: occupied, in: grid) ?? cell : cell
            result[id] = target
            occupied.insert(target)
        }
        return result
    }

    /// Re-keys saved cells after files were renamed (`old name -> new name`).
    public static func applyingRenames<ID: Hashable>(_ renames: [ID: ID], to layout: [ID: Cell]) -> [ID: Cell] {
        guard !renames.isEmpty else { return layout }
        // Treat the renames as simultaneous: take every old key out first, then insert the new keys.
        // Doing it pair by pair loses cells for swaps (a->b, b->a) and chains (a->b, b->c),
        // depending on Dictionary iteration order.
        var result = layout
        var moved: [(ID, Cell)] = []
        for (old, new) in renames {
            if let cell = layout[old] { moved.append((new, cell)) }
        }
        for old in renames.keys { result.removeValue(forKey: old) }
        for (new, cell) in moved { result[new] = cell }
        return result
    }
}
