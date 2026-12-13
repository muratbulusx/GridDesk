import CoreGraphics
import Foundation

/// A cell in the desktop grid. Column 0 / row 0 is the top-left cell (Windows style).
public struct Cell: Hashable, Codable, Sendable, CustomStringConvertible {
    public var col: Int
    public var row: Int

    public init(col: Int, row: Int) {
        self.col = col
        self.row = row
    }

    public var description: String { "(\(col),\(row))" }

    /// Column-major order: top-to-bottom, then left-to-right (like Windows "auto arrange").
    public static func columnMajorLess(_ a: Cell, _ b: Cell) -> Bool {
        a.col != b.col ? a.col < b.col : a.row < b.row
    }
}

/// Geometry of the grid inside one screen area. Coordinates are *flipped* (origin top-left, y grows down),
/// matching a flipped NSView.
public struct GridMetrics: Equatable, Sendable {
    public var cellWidth: CGFloat
    public var cellHeight: CGFloat
    /// Top-left corner of cell (0,0).
    public var origin: CGPoint
    public var columns: Int
    public var rows: Int

    public init(cellWidth: CGFloat, cellHeight: CGFloat, origin: CGPoint, columns: Int, rows: Int) {
        self.cellWidth = max(1, cellWidth)
        self.cellHeight = max(1, cellHeight)
        self.origin = origin
        self.columns = max(1, columns)
        self.rows = max(1, rows)
    }

    /// Builds the grid that fits inside `area` (flipped coordinates) with the given margins.
    public init(area: CGRect, cellWidth: CGFloat, cellHeight: CGFloat, margin: CGFloat = 8) {
        let usableW = max(cellWidth, area.width - 2 * margin)
        let usableH = max(cellHeight, area.height - 2 * margin)
        let cols = max(1, Int((usableW / cellWidth).rounded(.down)))
        let rows = max(1, Int((usableH / cellHeight).rounded(.down)))
        self.init(cellWidth: cellWidth,
                  cellHeight: cellHeight,
                  origin: CGPoint(x: area.minX + margin, y: area.minY + margin),
                  columns: cols,
                  rows: rows)
    }

    public var cellCount: Int { columns * rows }

    public func contains(_ cell: Cell) -> Bool {
        cell.col >= 0 && cell.col < columns && cell.row >= 0 && cell.row < rows
    }

    public func clamp(_ cell: Cell) -> Cell {
        Cell(col: min(max(cell.col, 0), columns - 1), row: min(max(cell.row, 0), rows - 1))
    }

    public func frame(for cell: Cell) -> CGRect {
        CGRect(x: origin.x + CGFloat(cell.col) * cellWidth,
               y: origin.y + CGFloat(cell.row) * cellHeight,
               width: cellWidth,
               height: cellHeight)
    }

    /// The cell under `point` (clamped into the grid).
    public func cell(at point: CGPoint) -> Cell {
        let c = Int(((point.x - origin.x) / cellWidth).rounded(.down))
        let r = Int(((point.y - origin.y) / cellHeight).rounded(.down))
        return clamp(Cell(col: c, row: r))
    }

    /// All cells in column-major order.
    public var allCells: [Cell] {
        var out: [Cell] = []
        out.reserveCapacity(cellCount)
        for c in 0..<columns {
            for r in 0..<rows { out.append(Cell(col: c, row: r)) }
        }
        return out
    }
}
