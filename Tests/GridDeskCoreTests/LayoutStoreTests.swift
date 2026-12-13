import XCTest
@testable import GridDeskCore

final class LayoutStoreTests: XCTestCase {
    private var dir: URL!
    private var fileURL: URL { dir.appendingPathComponent("nested", isDirectory: true).appendingPathComponent("layout.json") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GridDeskCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testMissingFileStartsEmpty() {
        let store = LayoutStore(url: fileURL)
        XCTAssertTrue(store.isEmpty)
        XCTAssertEqual(store.layout(for: "main"), [:])
        XCTAssertEqual(store.data, LayoutStore.FileFormat())
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testRoundTripSaveLoad() {
        let store = LayoutStore(url: fileURL)
        let main = ["a.txt": Cell(col: 0, row: 0), "Folder": Cell(col: 2, row: 5)]
        let side = ["b.png": Cell(col: 1, row: 1)]
        store.setLayout(main, for: "display-main")
        store.setLayout(side, for: "display-side")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "save must create intermediate directories")

        let reloaded = LayoutStore(url: fileURL)
        XCTAssertFalse(reloaded.isEmpty)
        XCTAssertEqual(reloaded.layout(for: "display-main"), main)
        XCTAssertEqual(reloaded.layout(for: "display-side"), side)
        XCTAssertEqual(reloaded.layout(for: "unknown"), [:])
        XCTAssertEqual(reloaded.data, store.data)
        XCTAssertEqual(reloaded.data.version, 1)
    }

    func testSetLayoutOverwritesPreviousLayout() {
        let store = LayoutStore(url: fileURL)
        store.setLayout(["a": Cell(col: 0, row: 0)], for: "d")
        store.setLayout(["b": Cell(col: 3, row: 3)], for: "d")
        XCTAssertEqual(LayoutStore(url: fileURL).layout(for: "d"), ["b": Cell(col: 3, row: 3)])
    }

    func testSetLayoutNoOpWhenUnchanged() throws {
        let store = LayoutStore(url: fileURL)
        let layout = ["a": Cell(col: 1, row: 2)]
        store.setLayout(layout, for: "d")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        // Remove the file; an unchanged setLayout must not write it again.
        try FileManager.default.removeItem(at: fileURL)
        store.setLayout(layout, for: "d")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // A real change writes again.
        store.setLayout(["a": Cell(col: 0, row: 0)], for: "d")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testCorruptedJSONLoadsEmpty() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ this is not json".utf8).write(to: fileURL)
        let store = LayoutStore(url: fileURL)
        XCTAssertTrue(store.isEmpty)
        XCTAssertEqual(store.layout(for: "d"), [:])

        // Valid JSON with the wrong shape is also treated as empty.
        try Data(#"{"displays": {"d": {"a": "oops"}}}"#.utf8).write(to: fileURL)
        XCTAssertTrue(LayoutStore(url: fileURL).isEmpty)

        // The store recovers: saving replaces the corrupt file with valid data.
        store.setLayout(["a": Cell(col: 0, row: 0)], for: "d")
        XCTAssertEqual(LayoutStore(url: fileURL).layout(for: "d"), ["a": Cell(col: 0, row: 0)])
    }

    func testRemoveAll() {
        let store = LayoutStore(url: fileURL)
        store.setLayout(["a": Cell(col: 0, row: 0)], for: "d1")
        store.setLayout(["b": Cell(col: 1, row: 0)], for: "d2")
        store.removeAll()
        XCTAssertTrue(store.isEmpty)
        XCTAssertEqual(store.layout(for: "d1"), [:])

        let reloaded = LayoutStore(url: fileURL)
        XCTAssertTrue(reloaded.isEmpty)
        XCTAssertEqual(reloaded.data, LayoutStore.FileFormat())
    }

    func testDefaultURLLocation() {
        let url = LayoutStore.defaultURL()
        XCTAssertEqual(url.lastPathComponent, "layout.json")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "GridDesk")
        XCTAssertTrue(url.path.contains("Application Support"))
    }
}
