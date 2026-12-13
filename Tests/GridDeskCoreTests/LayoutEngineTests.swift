import CoreGraphics
import XCTest
@testable import GridDeskCore

final class LayoutEngineTests: XCTestCase {

    private func grid(_ columns: Int, _ rows: Int) -> GridMetrics {
        GridMetrics(cellWidth: 80, cellHeight: 100, origin: .zero, columns: columns, rows: rows)
    }

    private func c(_ col: Int, _ row: Int) -> Cell { Cell(col: col, row: row) }

    private func assertNoSharedCells<ID>(_ layout: [ID: Cell], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set(layout.values).count, layout.count, "two items share a cell: \(layout)", file: file, line: line)
    }

    // MARK: - firstFree

    func testFirstFreeEmptyGridIsTopLeft() {
        XCTAssertEqual(LayoutEngine.firstFree(occupied: [], in: grid(4, 3)), c(0, 0))
    }

    func testFirstFreeGoesDownFirst() {
        let g = grid(4, 3)
        XCTAssertEqual(LayoutEngine.firstFree(occupied: [c(0, 0)], in: g), c(0, 1))
        XCTAssertEqual(LayoutEngine.firstFree(occupied: [c(0, 0), c(0, 1)], in: g), c(0, 2))
        XCTAssertEqual(LayoutEngine.firstFree(occupied: [c(0, 0), c(0, 1), c(0, 2)], in: g), c(1, 0))
        // A free cell further right in row 0 does not beat a free cell lower in column 0.
        XCTAssertEqual(LayoutEngine.firstFree(occupied: [c(0, 0), c(1, 0)], in: g), c(0, 1))
    }

    func testFirstFreeFullGridIsNil() {
        let g = grid(3, 2)
        XCTAssertNil(LayoutEngine.firstFree(occupied: Set(g.allCells), in: g))
    }

    func testFirstFreeIgnoresOccupiedCellsOutsideGrid() {
        XCTAssertEqual(LayoutEngine.firstFree(occupied: [c(-1, 0), c(9, 9)], in: grid(2, 2)), c(0, 0))
    }

    // MARK: - nearestFree

    func testNearestFreeReturnsFreeTargetItself() {
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(2, 1), occupied: [c(0, 0)], in: grid(4, 3)), c(2, 1))
    }

    func testNearestFreeOccupiedTargetPicksAdjacent() {
        // Only (3,1) is free among the four orthogonal neighbours of (2,1).
        let occupied: Set<Cell> = [c(2, 1), c(1, 1), c(2, 0), c(2, 2)]
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(2, 1), occupied: occupied, in: grid(5, 5)), c(3, 1))
    }

    func testNearestFreePrefersOrthogonalOverDiagonal() {
        // Diagonals (1,1),(3,1),(1,3),(3,3) are free but distance 2; (2,3) is distance 1.
        let occupied: Set<Cell> = [c(2, 2), c(1, 2), c(3, 2), c(2, 1)]
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(2, 2), occupied: occupied, in: grid(5, 5)), c(2, 3))
    }

    func testNearestFreeTiesBrokenColumnMajor() {
        // All four neighbours are free and at distance 1 -> left neighbour wins (smallest column).
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(2, 2), occupied: [c(2, 2)], in: grid(5, 5)), c(1, 2))
        // Left blocked -> (2,1) (same column as (2,3), smaller row) beats (3,2).
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(2, 2), occupied: [c(2, 2), c(1, 2)], in: grid(5, 5)), c(2, 1))
        // Only diagonals free -> (1,1).
        let blocked: Set<Cell> = [c(2, 2), c(1, 2), c(3, 2), c(2, 1), c(2, 3)]
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(2, 2), occupied: blocked, in: grid(5, 5)), c(1, 1))
    }

    func testNearestFreeTieAcrossRingsBrokenColumnMajor() {
        // Target (10,10). Everything within Chebyshev radius 5 is taken except:
        //   (14,13): ring 4, distance 4^2 + 3^2 = 25
        //   (5,10):  ring 5, distance 5^2 + 0^2 = 25
        // Both are equally near, so column-major order must pick (5,10).
        let g = grid(20, 20)
        let t = c(10, 10)
        var occupied = Set<Cell>()
        for cell in g.allCells where max(abs(cell.col - t.col), abs(cell.row - t.row)) <= 5 {
            occupied.insert(cell)
        }
        occupied.remove(c(14, 13))
        occupied.remove(c(5, 10))
        XCTAssertEqual(LayoutEngine.nearestFree(to: t, occupied: occupied, in: g), c(5, 10))
    }

    func testNearestFreeFindsFarCell() {
        let g = grid(6, 4)
        var occupied = Set(g.allCells)
        occupied.remove(c(5, 3))
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(0, 0), occupied: occupied, in: g), c(5, 3))
    }

    func testNearestFreeFullGridIsNil() {
        let g = grid(3, 3)
        XCTAssertNil(LayoutEngine.nearestFree(to: c(1, 1), occupied: Set(g.allCells), in: g))
    }

    func testNearestFreeOutOfGridTargetClamps() {
        let g = grid(4, 3)
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(10, -2), occupied: [], in: g), c(3, 0))
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(-5, 99), occupied: [], in: g), c(0, 2))
        // Clamped cell taken -> nearest to the clamped cell, never outside the grid.
        XCTAssertEqual(LayoutEngine.nearestFree(to: c(10, -2), occupied: [c(3, 0)], in: g), c(2, 0))
    }

    func testNearestFreeMatchesBruteForce() {
        var rng = SeededRNG(seed: 42)
        for _ in 0..<300 {
            let g = grid(Int.random(in: 1...9, using: &rng), Int.random(in: 1...9, using: &rng))
            let occupied = Set(g.allCells.filter { _ in Int.random(in: 0..<100, using: &rng) < 70 })
            let target = c(Int.random(in: -3...12, using: &rng), Int.random(in: -3...12, using: &rng))
            let t = g.clamp(target)
            let expected = g.allCells
                .filter { !occupied.contains($0) }
                .min { a, b in
                    let da = (a.col - t.col) * (a.col - t.col) + (a.row - t.row) * (a.row - t.row)
                    let db = (b.col - t.col) * (b.col - t.col) + (b.row - t.row) * (b.row - t.row)
                    return da != db ? da < db : Cell.columnMajorLess(a, b)
                }
            XCTAssertEqual(LayoutEngine.nearestFree(to: target, occupied: occupied, in: g), expected,
                           "grid \(g.columns)x\(g.rows) target \(target)")
        }
    }

    // MARK: - overflowCell

    func testOverflowCellIsLastCell() {
        XCTAssertEqual(LayoutEngine.overflowCell(in: grid(4, 3)), c(3, 2))
        XCTAssertEqual(LayoutEngine.overflowCell(in: grid(1, 1)), c(0, 0))
    }

    // MARK: - place

    func testPlaceKeepsValidSavedCells() {
        let saved = ["a": c(2, 1), "b": c(0, 0), "c": c(3, 2)]
        let result = LayoutEngine.place(ids: ["a", "b", "c"], saved: saved, in: grid(4, 3))
        XCTAssertEqual(result, saved)
    }

    func testPlaceOnlyReturnsRequestedIDs() {
        let saved = ["a": c(1, 1), "gone": c(0, 0)]
        let result = LayoutEngine.place(ids: ["a"], saved: saved, in: grid(4, 3))
        XCTAssertEqual(result, ["a": c(1, 1)])
    }

    func testPlaceDuplicateSavedCellRelocatesSecondItemNearby() {
        let saved = ["a": c(1, 1), "b": c(1, 1)]
        let result = LayoutEngine.place(ids: ["a", "b"], saved: saved, in: grid(4, 3))
        XCTAssertEqual(result["a"], c(1, 1))
        XCTAssertEqual(result["b"], c(0, 1)) // nearest free neighbour of (1,1), column-major tie break
        // Order of ids decides who keeps the cell.
        let swapped = LayoutEngine.place(ids: ["b", "a"], saved: saved, in: grid(4, 3))
        XCTAssertEqual(swapped["b"], c(1, 1))
        XCTAssertEqual(swapped["a"], c(0, 1))
    }

    func testPlaceOutOfGridSavedCellGoesNearClampedCell() {
        let g = grid(4, 3)
        XCTAssertEqual(LayoutEngine.place(ids: ["a"], saved: ["a": c(10, 0)], in: g), ["a": c(3, 0)])
        XCTAssertEqual(LayoutEngine.place(ids: ["a"], saved: ["a": c(-2, 7)], in: g), ["a": c(0, 2)])

        // Clamped cell taken by an item with a valid saved cell (even one listed later).
        let result = LayoutEngine.place(ids: ["a", "b"], saved: ["a": c(10, 0), "b": c(3, 0)], in: g)
        XCTAssertEqual(result["b"], c(3, 0))
        XCTAssertEqual(result["a"], c(2, 0))
    }

    func testPlaceNewItemsFillFirstFreeInGivenOrder() {
        let g = grid(4, 3)
        let result = LayoutEngine.place(ids: ["n1", "x", "n2", "n3", "n4"], saved: ["x": c(0, 1)], in: g)
        XCTAssertEqual(result["x"], c(0, 1))
        XCTAssertEqual(result["n1"], c(0, 0))
        XCTAssertEqual(result["n2"], c(0, 2))
        XCTAssertEqual(result["n3"], c(1, 0))
        XCTAssertEqual(result["n4"], c(1, 1))
    }

    func testPlaceRelocatedItemsBeforeNewItems() {
        // "dup" is relocated near (0,0) before the new item takes the first free cell.
        let g = grid(3, 3)
        let result = LayoutEngine.place(ids: ["new", "a", "dup"], saved: ["a": c(0, 0), "dup": c(0, 0)], in: g)
        XCTAssertEqual(result["a"], c(0, 0))
        XCTAssertEqual(result["dup"], c(0, 1))
        XCTAssertEqual(result["new"], c(0, 2))
    }

    func testPlaceOverflowWhenGridFull() {
        let g = grid(2, 1)
        let result = LayoutEngine.place(ids: ["a", "b", "c", "d"], saved: ["d": c(9, 9)], in: g)
        // "d" (out of grid) is placed first, near its clamped cell (1,0).
        XCTAssertEqual(result["d"], c(1, 0))
        XCTAssertEqual(result["a"], c(0, 0))
        XCTAssertEqual(result["b"], LayoutEngine.overflowCell(in: g))
        XCTAssertEqual(result["c"], LayoutEngine.overflowCell(in: g))
        XCTAssertEqual(result.count, 4)
    }

    func testPlaceNeverOverlapsWhenThereIsRoom() {
        var rng = SeededRNG(seed: 7)
        for _ in 0..<200 {
            let g = grid(Int.random(in: 1...6, using: &rng), Int.random(in: 1...6, using: &rng))
            let n = Int.random(in: 0...g.cellCount, using: &rng)
            let ids = (0..<n).map { "item\($0)" }
            var saved: [String: Cell] = [:]
            for id in ids where Bool.random(using: &rng) {
                saved[id] = c(Int.random(in: -2...8, using: &rng), Int.random(in: -2...8, using: &rng))
            }
            let result = LayoutEngine.place(ids: ids, saved: saved, in: g)
            XCTAssertEqual(result.count, n)
            assertNoSharedCells(result)
            XCTAssertTrue(result.values.allSatisfy(g.contains))
        }
    }

    // MARK: - arranged

    func testArrangedSequentialColumnMajor() {
        let result = LayoutEngine.arranged(ids: ["a", "b", "c", "d"], in: grid(3, 2))
        XCTAssertEqual(result, ["a": c(0, 0), "b": c(0, 1), "c": c(1, 0), "d": c(1, 1)])
    }

    func testArrangedOverflow() {
        let g = grid(2, 2)
        let result = LayoutEngine.arranged(ids: ["a", "b", "c", "d", "e", "f"], in: g)
        XCTAssertEqual(result["d"], c(1, 1))
        XCTAssertEqual(result["e"], LayoutEngine.overflowCell(in: g))
        XCTAssertEqual(result["f"], LayoutEngine.overflowCell(in: g))
    }

    func testArrangedEmpty() {
        XCTAssertTrue(LayoutEngine.arranged(ids: [String](), in: grid(2, 2)).isEmpty)
    }

    // MARK: - move

    func testMoveSingleItemToEmptyCell() {
        let layout = ["a": c(0, 0), "b": c(0, 1)]
        let result = LayoutEngine.move(ids: ["a"], from: c(0, 0), to: c(2, 1), layout: layout, in: grid(4, 3))
        XCTAssertEqual(result, ["a": c(2, 1), "b": c(0, 1)])
    }

    func testMoveOntoOccupiedCellGoesToNearestFree() {
        let layout = ["a": c(0, 0), "b": c(2, 1)]
        let result = LayoutEngine.move(ids: ["a"], from: c(0, 0), to: c(2, 1), layout: layout, in: grid(4, 3))
        XCTAssertEqual(result["b"], c(2, 1), "stationary item must not move")
        XCTAssertEqual(result["a"], c(1, 1))
    }

    func testMoveGroupKeepsRelativeShape() {
        let layout = ["a": c(0, 0), "b": c(0, 1), "c": c(1, 0), "x": c(3, 2)]
        let result = LayoutEngine.move(ids: ["a", "b", "c"], from: c(0, 0), to: c(1, 1), layout: layout, in: grid(4, 3))
        XCTAssertEqual(result, ["a": c(1, 1), "b": c(1, 2), "c": c(2, 1), "x": c(3, 2)])
    }

    func testMoveGroupOverlappingItsOwnOldCells() {
        // Shift a vertical column of three down by one: members' old cells must not block each other.
        let layout = ["a": c(0, 0), "b": c(0, 1), "c": c(0, 2)]
        let result = LayoutEngine.move(ids: ["a", "b", "c"], from: c(0, 1), to: c(0, 2), layout: layout, in: grid(3, 5))
        XCTAssertEqual(result, ["a": c(0, 1), "b": c(0, 2), "c": c(0, 3)])
    }

    func testMoveGroupPartlyOffGrid() {
        let g = grid(4, 3)
        let layout = ["a": c(0, 0), "b": c(1, 0), "x": c(0, 2)]
        let result = LayoutEngine.move(ids: ["a", "b"], from: c(0, 0), to: c(3, 0), layout: layout, in: g)
        XCTAssertEqual(result["a"], c(3, 0))
        // b would land on (4,0) -> clamped (3,0) is taken by a -> nearest free (2,0).
        XCTAssertEqual(result["b"], c(2, 0))
        XCTAssertEqual(result["x"], c(0, 2))
        assertNoSharedCells(result)
        XCTAssertTrue(result.values.allSatisfy(g.contains))
    }

    func testDraggedItemLandsExactlyOnDropCellDespiteGroupCollision() {
        // Grab "b" (at the anchor) and drop it on (0,0); "a" would go to (-1,0) whose clamped cell is the drop cell.
        // "a" is listed first, but the grabbed item must still get the drop cell.
        let layout = ["a": c(0, 0), "b": c(1, 0)]
        let result = LayoutEngine.move(ids: ["a", "b"], from: c(1, 0), to: c(0, 0), layout: layout, in: grid(4, 3))
        XCTAssertEqual(result["b"], c(0, 0))
        XCTAssertEqual(result["a"], c(0, 1))
    }

    func testDraggedItemWinsOverFartherMembersPushedOffTheBottom() {
        let g = grid(3, 3)
        // Column of three; grab the bottom one and drop it on the bottom row of column 2.
        let layout = ["top": c(0, 0), "mid": c(0, 1), "bottom": c(0, 2)]
        let result = LayoutEngine.move(ids: ["top", "mid", "bottom"], from: c(0, 2), to: c(2, 2), layout: layout, in: g)
        XCTAssertEqual(result["bottom"], c(2, 2))
        XCTAssertEqual(result["mid"], c(2, 1))
        XCTAssertEqual(result["top"], c(2, 0))

        // Grab the top one and drop it on the bottom-right cell: mid and bottom fall off and are re-placed nearby.
        let pushed = LayoutEngine.move(ids: ["mid", "bottom", "top"], from: c(0, 0), to: c(2, 2), layout: layout, in: g)
        XCTAssertEqual(pushed["top"], c(2, 2))
        assertNoSharedCells(pushed)
        XCTAssertTrue(pushed.values.allSatisfy(g.contains))
    }

    func testMoveOntoOwnOldCellIsNoOp() {
        let layout = ["a": c(1, 1), "b": c(2, 1), "x": c(0, 0)]
        XCTAssertEqual(LayoutEngine.move(ids: ["a"], from: c(1, 1), to: c(1, 1), layout: layout, in: grid(4, 3)), layout)
        XCTAssertEqual(LayoutEngine.move(ids: ["a", "b"], from: c(1, 1), to: c(1, 1), layout: layout, in: grid(4, 3)), layout)
    }

    func testMoveIgnoresIDsMissingFromLayout() {
        let layout = ["a": c(0, 0)]
        let result = LayoutEngine.move(ids: ["a", "ghost"], from: c(0, 0), to: c(1, 0), layout: layout, in: grid(4, 3))
        XCTAssertEqual(result, ["a": c(1, 0)])
    }

    func testMoveNeverOverlapsWhenThereIsRoom() {
        var rng = SeededRNG(seed: 99)
        for _ in 0..<200 {
            let g = grid(Int.random(in: 2...7, using: &rng), Int.random(in: 2...7, using: &rng))
            let cells = g.allCells.shuffled(using: &rng)
            let n = Int.random(in: 1...g.cellCount, using: &rng)
            var layout: [String: Cell] = [:]
            for i in 0..<n { layout["item\(i)"] = cells[i] }
            let moving = layout.keys.filter { _ in Bool.random(using: &rng) }.sorted()
            guard let grabbed = moving.first else { continue }
            let anchor = layout[grabbed]!
            let target = c(Int.random(in: 0..<g.columns, using: &rng), Int.random(in: 0..<g.rows, using: &rng))
            let result = LayoutEngine.move(ids: moving, from: anchor, to: target, layout: layout, in: g)
            XCTAssertEqual(result.count, layout.count)
            assertNoSharedCells(result)
            XCTAssertTrue(result.values.allSatisfy(g.contains))
            for (id, cell) in layout where !moving.contains(id) {
                XCTAssertEqual(result[id], cell, "stationary item moved")
            }
            let targetTakenByStationary = layout.contains { !moving.contains($0.key) && $0.value == target }
            if !targetTakenByStationary {
                XCTAssertEqual(result[grabbed], target, "grabbed item did not land on the drop cell")
            }
        }
    }

    // MARK: - applyingRenames

    func testApplyingRenamesRekeys() {
        let layout = ["a": c(0, 0), "c": c(1, 1)]
        XCTAssertEqual(LayoutEngine.applyingRenames(["a": "b"], to: layout), ["b": c(0, 0), "c": c(1, 1)])
    }

    func testApplyingRenamesIgnoresUnknownOldNames() {
        let layout = ["a": c(0, 0)]
        XCTAssertEqual(LayoutEngine.applyingRenames(["zzz": "y"], to: layout), layout)
    }

    func testApplyingRenamesEmptyIsIdentity() {
        let layout = ["a": c(0, 0)]
        XCTAssertEqual(LayoutEngine.applyingRenames([:], to: layout), layout)
    }

    func testApplyingRenamesSwapIsOrderIndependent() {
        let layout = ["a": c(0, 0), "b": c(1, 0)]
        XCTAssertEqual(LayoutEngine.applyingRenames(["a": "b", "b": "a"], to: layout), ["a": c(1, 0), "b": c(0, 0)])
    }

    func testApplyingRenamesChainIsOrderIndependent() {
        let layout = ["a": c(0, 0), "b": c(1, 0)]
        XCTAssertEqual(LayoutEngine.applyingRenames(["a": "b", "b": "c"], to: layout), ["b": c(0, 0), "c": c(1, 0)])
    }
}

/// Deterministic SplitMix64 so randomized tests are reproducible.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
