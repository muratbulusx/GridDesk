import XCTest
@testable import GridDeskCore

final class CellMemoryTests: XCTestCase {
    private let grid = GridMetrics(cellWidth: 100, cellHeight: 100, origin: .zero, columns: 5, rows: 4)
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testItemReturnsToItsCell() {
        var memory = CellMemory()
        memory.remember("a", at: Cell(col: 3, row: 2), now: now)
        XCTAssertEqual(memory.restore(["a", "b"], into: ["b": Cell(col: 0, row: 0)], in: grid, now: now.addingTimeInterval(60)),
                       ["a": Cell(col: 3, row: 2), "b": Cell(col: 0, row: 0)])
        // Used once.
        XCTAssertEqual(memory.restore(["a"], into: [:], in: grid, now: now.addingTimeInterval(61)), [:])
    }

    func testReturningItemDoesNotPushOthersAway() {
        var memory = CellMemory()
        let cell = Cell(col: 3, row: 2)
        memory.remember("a", at: cell, now: now)
        let result = memory.restore(["a", "z"], into: ["z": cell], in: grid, now: now)
        XCTAssertEqual(result["z"], cell)
        XCTAssertEqual(result["a"], Cell(col: 2, row: 2))
    }

    func testOldEntriesExpire() {
        var memory = CellMemory(maxAge: 100)
        memory.remember("a", at: Cell(col: 3, row: 2), now: now)
        XCTAssertEqual(memory.restore(["a"], into: [:], in: grid, now: now.addingTimeInterval(101)), [:])
    }

    /// Word and others save by renaming "a.docx" away and writing a new "a.docx".
    func testSafeSaveKeepsTheDocumentInPlace() {
        var memory = CellMemory()
        let cell = Cell(col: 4, row: 1)
        memory.remember("a.docx", at: cell, renamedTo: "~tmp", now: now)
        let result = memory.restore(["a.docx", "~tmp"], into: ["~tmp": cell], in: grid, now: now.addingTimeInterval(1))
        XCTAssertEqual(result["a.docx"], cell)
        XCTAssertNotEqual(result["~tmp"], cell)
    }

    /// A deliberate rename is no reason to move the renamed item when the old name is used again later.
    func testLaterReuseOfARenamedNameIsANewItem() {
        var memory = CellMemory()
        let cell = Cell(col: 4, row: 1)
        memory.remember("a", at: cell, renamedTo: "b", now: now)
        XCTAssertEqual(memory.restore(["a", "b"], into: ["b": cell], in: grid, now: now.addingTimeInterval(30)), ["b": cell])
    }

    func testMergingKeepsOutOfGridPreference() {
        let far = Cell(col: 12, row: 0)
        XCTAssertEqual(LayoutEngine.merging(["x": far], into: ["a": Cell(col: 0, row: 0)], in: grid)["x"], far)
    }
}
