import CoreGraphics
import XCTest
@testable import GridDeskCore

final class GridMetricsTests: XCTestCase {

    // 400x300 area, 80x100 cells, margin 8 -> usable 384x284 -> 4 columns x 2 rows.
    private func sampleGrid() -> GridMetrics {
        GridMetrics(area: CGRect(x: 0, y: 0, width: 400, height: 300), cellWidth: 80, cellHeight: 100, margin: 8)
    }

    func testAreaInitComputesColumnsRowsAndOrigin() {
        let g = sampleGrid()
        XCTAssertEqual(g.columns, 4)
        XCTAssertEqual(g.rows, 2)
        XCTAssertEqual(g.cellCount, 8)
        XCTAssertEqual(g.origin, CGPoint(x: 8, y: 8))
        XCTAssertEqual(g.cellWidth, 80)
        XCTAssertEqual(g.cellHeight, 100)
    }

    func testAreaInitRespectsAreaOffsetAndMargin() {
        let g = GridMetrics(area: CGRect(x: 100, y: 50, width: 300, height: 300), cellWidth: 50, cellHeight: 50, margin: 20)
        // usable 260x260 -> 5 x 5
        XCTAssertEqual(g.columns, 5)
        XCTAssertEqual(g.rows, 5)
        XCTAssertEqual(g.origin, CGPoint(x: 120, y: 70))
    }

    func testAreaInitExactFitAndZeroMargin() {
        let g = GridMetrics(area: CGRect(x: 0, y: 0, width: 300, height: 200), cellWidth: 100, cellHeight: 100, margin: 0)
        XCTAssertEqual(g.columns, 3)
        XCTAssertEqual(g.rows, 2)
        XCTAssertEqual(g.origin, .zero)
    }

    func testAreaSmallerThanCellYieldsOneByOne() {
        let g = GridMetrics(area: CGRect(x: 0, y: 0, width: 20, height: 10), cellWidth: 80, cellHeight: 100)
        XCTAssertEqual(g.columns, 1)
        XCTAssertEqual(g.rows, 1)
    }

    func testMemberwiseInitClampsDegenerateValues() {
        let g = GridMetrics(cellWidth: 0, cellHeight: -5, origin: .zero, columns: 0, rows: -3)
        XCTAssertEqual(g.cellWidth, 1)
        XCTAssertEqual(g.cellHeight, 1)
        XCTAssertEqual(g.columns, 1)
        XCTAssertEqual(g.rows, 1)
    }

    func testFrameForCell() {
        let g = sampleGrid()
        XCTAssertEqual(g.frame(for: Cell(col: 0, row: 0)), CGRect(x: 8, y: 8, width: 80, height: 100))
        XCTAssertEqual(g.frame(for: Cell(col: 2, row: 1)), CGRect(x: 168, y: 108, width: 80, height: 100))
    }

    func testCellAtPointInside() {
        let g = sampleGrid()
        XCTAssertEqual(g.cell(at: CGPoint(x: 8, y: 8)), Cell(col: 0, row: 0))
        XCTAssertEqual(g.cell(at: CGPoint(x: 87.9, y: 107.9)), Cell(col: 0, row: 0))
        XCTAssertEqual(g.cell(at: CGPoint(x: 88, y: 108)), Cell(col: 1, row: 1))
        XCTAssertEqual(g.cell(at: CGPoint(x: 250, y: 150)), Cell(col: 3, row: 1))
    }

    func testCellAtPointRoundTripsWithFrameCenter() {
        let g = sampleGrid()
        for cell in g.allCells {
            let f = g.frame(for: cell)
            XCTAssertEqual(g.cell(at: CGPoint(x: f.midX, y: f.midY)), cell)
        }
    }

    func testCellAtPointClampsOutsideGrid() {
        let g = sampleGrid()
        // Left/top margin and negative coordinates -> clamped to (0,0).
        XCTAssertEqual(g.cell(at: CGPoint(x: 2, y: 2)), Cell(col: 0, row: 0))
        XCTAssertEqual(g.cell(at: CGPoint(x: -500, y: -500)), Cell(col: 0, row: 0))
        // Far right/bottom -> last cell.
        XCTAssertEqual(g.cell(at: CGPoint(x: 10_000, y: 10_000)), Cell(col: 3, row: 1))
        // Mixed.
        XCTAssertEqual(g.cell(at: CGPoint(x: -1, y: 10_000)), Cell(col: 0, row: 1))
        XCTAssertEqual(g.cell(at: CGPoint(x: 10_000, y: 20)), Cell(col: 3, row: 0))
    }

    func testContainsAndClamp() {
        let g = sampleGrid()
        XCTAssertTrue(g.contains(Cell(col: 0, row: 0)))
        XCTAssertTrue(g.contains(Cell(col: 3, row: 1)))
        XCTAssertFalse(g.contains(Cell(col: 4, row: 0)))
        XCTAssertFalse(g.contains(Cell(col: 0, row: 2)))
        XCTAssertFalse(g.contains(Cell(col: -1, row: 0)))
        XCTAssertEqual(g.clamp(Cell(col: 9, row: -4)), Cell(col: 3, row: 0))
        XCTAssertEqual(g.clamp(Cell(col: 2, row: 1)), Cell(col: 2, row: 1))
    }

    func testAllCellsIsColumnMajor() {
        let g = GridMetrics(cellWidth: 10, cellHeight: 10, origin: .zero, columns: 3, rows: 2)
        XCTAssertEqual(g.allCells, [
            Cell(col: 0, row: 0), Cell(col: 0, row: 1),
            Cell(col: 1, row: 0), Cell(col: 1, row: 1),
            Cell(col: 2, row: 0), Cell(col: 2, row: 1),
        ])
        XCTAssertEqual(g.allCells.count, g.cellCount)
    }

    func testColumnMajorLess() {
        XCTAssertTrue(Cell.columnMajorLess(Cell(col: 0, row: 5), Cell(col: 1, row: 0)))
        XCTAssertTrue(Cell.columnMajorLess(Cell(col: 1, row: 0), Cell(col: 1, row: 1)))
        XCTAssertFalse(Cell.columnMajorLess(Cell(col: 1, row: 1), Cell(col: 1, row: 1)))
        XCTAssertFalse(Cell.columnMajorLess(Cell(col: 2, row: 0), Cell(col: 1, row: 9)))
    }

    func testCellCodableRoundTripAndDescription() throws {
        let c = Cell(col: 3, row: 7)
        let decoded = try JSONDecoder().decode(Cell.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(decoded, c)
        XCTAssertEqual(c.description, "(3,7)")
    }
}
