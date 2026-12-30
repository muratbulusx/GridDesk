import XCTest
@testable import GridDeskCore

final class FileOpsTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("GridDeskTests-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try fm.removeItem(at: dir) }

    private func folder(_ path: String) throws -> URL {
        let url = dir.appendingPathComponent(path)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func file(_ path: String, _ text: String = "x") throws -> URL {
        let url = dir.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    // MARK: Names

    func testFolderNamesWithDotsAreNotSplit() throws {
        _ = try folder("proje_v1.2")
        XCTAssertEqual(FileOps.uniqueURL(for: "proje_v1.2", in: dir, isFolder: true).lastPathComponent, "proje_v1.2 2")
        try file("rapor.pdf")
        XCTAssertEqual(FileOps.uniqueURL(for: "rapor.pdf", in: dir).lastPathComponent, "rapor 2.pdf")
    }

    func testUniqueNameSkipsReservedNamesIgnoringCaseAndComposition() {
        let taken: Set = [FileOps.nameKey("Ölçüm.txt"), FileOps.nameKey("ölçüm 2.txt")]
        let decomposed = "ÖLÇÜM.txt".decomposedStringWithCanonicalMapping
        XCTAssertEqual(FileOps.nameKey(FileOps.uniqueURL(for: decomposed, in: dir, taken: taken).lastPathComponent),
                       FileOps.nameKey("ölçüm 3.txt"))
    }

    func testBrokenSymlinkCountsAsTaken() throws {
        try fm.createSymbolicLink(at: dir.appendingPathComponent("link"), withDestinationURL: dir.appendingPathComponent("gone"))
        XCTAssertEqual(FileOps.uniqueURL(for: "link", in: dir).lastPathComponent, "link 2")
    }

    func testTypedNames() {
        XCTAssertEqual(FileOps.diskName(typed: "12/03 toplantı"), "12:03 toplantı")
        XCTAssertEqual(FileOps.shownName("12:03 toplantı"), "12/03 toplantı")
        for bad in ["", ".gizli", "a:b"] { XCTAssertNil(FileOps.diskName(typed: bad), bad) }
    }

    // MARK: Copy and move

    func testCopyNeverOverwrites() throws {
        let source = try file("a/x.txt", "new")
        let existing = try file("x.txt", "old")
        let made = try FileOps.copy(source, to: existing)
        XCTAssertEqual(made.lastPathComponent, "x 2.txt")
        XCTAssertEqual(try text(existing), "old")
        XCTAssertEqual(try text(made), "new")
    }

    func testMoveNeverOverwrites() throws {
        let source = try file("a/x.txt", "new")
        let existing = try file("x.txt", "old")
        let made = try FileOps.move(source, to: existing)
        XCTAssertEqual(made.lastPathComponent, "x 2.txt")
        XCTAssertEqual(try text(existing), "old")
        XCTAssertFalse(FileOps.exists(source))
    }

    func testFolderCannotGoIntoItself() throws {
        let parent = try folder("parent")
        let child = try folder("parent/child")
        try file("parent/a.txt")
        for copy in [true, false] {
            XCTAssertThrowsError(try FileOps.transfer(parent, into: child, copy: copy)) {
                XCTAssertEqual($0 as? FileOpError, .intoItself)
            }
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: child.path), [])
        // Through a symlink too.
        let link = dir.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: child)
        XCTAssertThrowsError(try FileOps.transfer(parent, into: link, copy: true))
        // A sibling with the same prefix is fine.
        let sibling = try folder("parent2")
        XCTAssertNoThrow(try FileOps.transfer(parent, into: sibling, copy: true))
    }

    func testFailedCopyLeavesNothingBehind() throws {
        let source = try folder("src")
        try file("src/a.txt")
        let locked = try file("src/z.txt")
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }
        let dest = dir.appendingPathComponent("copy")
        XCTAssertThrowsError(try FileOps.copy(source, to: dest))
        XCTAssertFalse(FileOps.exists(dest))
        XCTAssertTrue(FileOps.exists(locked))
    }

    func testMovingToTheSameFolderDoesNothing() throws {
        let a = try file("a.txt")
        XCTAssertNil(try FileOps.transfer(a, into: URL(fileURLWithPath: dir.path + "/"), copy: false))
        XCTAssertTrue(FileOps.exists(a))
    }

    func testOneBadFileDoesNotStopTheBatch() throws {
        let good = try file("in/good.txt"), missing = dir.appendingPathComponent("in/missing.txt")
        var result = FileJobResult()
        for url in [missing, good] { result.attempt(url) { try FileOps.transfer(url, into: dir, copy: true) } }
        XCTAssertEqual(result.failures.map(\.name), ["missing.txt"])
        XCTAssertEqual(result.changes.count, 1)
    }

    // MARK: Undo

    func testMovesCanBeUndoneAndRedone() throws {
        let a = try file("a.txt"), target = try folder("t")
        let change = try XCTUnwrap(try FileOps.transfer(a, into: target, copy: false))
        let undone = FileOps.revert([change])
        XCTAssertTrue(FileOps.exists(a))
        XCTAssertTrue(undone.failures.isEmpty)
        let redone = FileOps.revert(undone.changes)
        XCTAssertFalse(FileOps.exists(a))
        XCTAssertTrue(FileOps.exists(target.appendingPathComponent("a.txt")))
        XCTAssertEqual(redone.changes, [change])
    }

    func testUndoNeverOverwrites() throws {
        let a = try file("a.txt", "moved"), target = try folder("t")
        let change = try XCTUnwrap(try FileOps.transfer(a, into: target, copy: false))
        try file("a.txt", "someone else's")
        let result = FileOps.revert([change])
        XCTAssertEqual(result.failures.first?.error as? FileOpError, .nameTaken)
        XCTAssertEqual(try text(a), "someone else's")
    }

    func testCaseOnlyRenameCanBeUndone() throws {
        let lower = try file("rapor.txt"), upper = dir.appendingPathComponent("RAPOR.txt")
        try fm.moveItem(at: lower, to: upper)
        XCTAssertTrue(FileOps.revert([.moved(from: lower, to: upper)]).failures.isEmpty)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), ["rapor.txt"])
    }

    // MARK: Archives

    func testCompressKeepsTurkishNamesAndDashes() throws {
        try file("çelik/ışık.txt", "merhaba")
        try file("-r.txt")
        let made = try FileOps.compress([dir.appendingPathComponent("çelik"), dir.appendingPathComponent("-r.txt")],
                                        to: dir.appendingPathComponent("Arşiv.zip"))
        XCTAssertEqual(made.lastPathComponent, "Arşiv.zip")
        let raw = try Data(contentsOf: made)
        // Foundation may store names decomposed ("s" + cedilla); either form is valid UTF-8.
        let forms = ["ışık.txt".precomposedStringWithCanonicalMapping, "ışık.txt".decomposedStringWithCanonicalMapping]
        XCTAssertTrue(forms.contains { raw.range(of: Data($0.utf8)) != nil })
        XCTAssertNotEqual(raw[7] & 0x08, 0, "names must be flagged as UTF-8")
        let out = try folder("out")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", made.path, out.path]
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(try text(out.appendingPathComponent("çelik/ışık.txt")), "merhaba")
        XCTAssertTrue(FileOps.exists(out.appendingPathComponent("-r.txt")))
    }

    func testCompressReportsFailure() {
        XCTAssertThrowsError(try FileOps.compress([dir.appendingPathComponent("yok")], to: dir.appendingPathComponent("a.zip")))
        XCTAssertFalse(FileOps.exists(dir.appendingPathComponent("a.zip")))
    }

    // MARK: Progress

    func testProgressCountsFinishedAndCurrentBytes() throws {
        let a = try file("a", String(repeating: "a", count: 300)), b = try file("b/c", String(repeating: "b", count: 100))
        let progress = JobProgress()
        XCTAssertNil(progress.fraction)
        progress.setSizes([a, dir.appendingPathComponent("b")])
        XCTAssertEqual(progress.fraction, 0)
        progress.update(150)
        XCTAssertEqual(try XCTUnwrap(progress.fraction), 0.375, accuracy: 0.001)
        progress.finish(a)
        XCTAssertEqual(try XCTUnwrap(progress.fraction), 0.75, accuracy: 0.001)
        progress.update(5000)
        XCTAssertEqual(progress.fraction, 1)
        XCTAssertTrue(FileOps.exists(b))
    }

    func testZipProgressLine() {
        XCTAssertEqual(FileOps.bytesRead(in: "In: 2 files, 55312517 bytes; Out: 55312517 bytes, compression 0%"), 55_312_517)
        XCTAssertNil(FileOps.bytesRead(in: "Current: src/a (1/2 bytes)"))
        XCTAssertNil(FileOps.bytesRead(in: "bsdtar: x: Cannot stat"))
    }

    /// Big enough to take a few seconds, so the percentage has to move.
    func testCompressReportsProgress() throws {
        let big = dir.appendingPathComponent("big")
        XCTAssertTrue(fm.createFile(atPath: big.path, contents: nil))
        let handle = try FileHandle(forWritingTo: big)
        var chunk = Data(count: 1 << 20)
        chunk.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
        for _ in 0..<200 { try handle.write(contentsOf: chunk) }
        try handle.close()
        let progress = JobProgress()
        progress.setSizes([big])
        let seen = Seen()
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + 0.1, repeating: 0.1)
        timer.setEventHandler { seen.add(progress.fraction ?? -1) }
        timer.resume()
        _ = try FileOps.compress([big], to: dir.appendingPathComponent("big.zip"), progress: progress)
        timer.cancel()
        XCTAssertTrue(seen.values.contains { $0 > 0.05 && $0 < 0.99 }, "\(seen.values)")
        XCTAssertEqual(seen.values, seen.values.sorted())
    }

    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [Double] = []
        var values: [Double] { lock.withLock { list } }
        func add(_ v: Double) { lock.withLock { list.append(v) } }
    }

    // MARK: Tags

    private let colours = ["Yok", "Gri", "Yeşil", "Mor", "Mavi", "Sarı", "Kırmızı", "Turuncu"]

    func testChangingAColourReplacesTheOldTag() throws {
        let url = try file("a.txt")
        let start = FileTags.State(label: 6, entries: ["Önemli", "Kırmızı\n6"])
        try FileTags.write(start, to: url)
        XCTAssertEqual(FileTags.read(url), start)

        try FileTags.write(FileTags.applying(label: 2, to: FileTags.read(url), colourNames: colours), to: url)
        XCTAssertEqual(FileTags.read(url), .init(label: 2, entries: ["Önemli", "Yeşil\n2"]))

        try FileTags.write(FileTags.applying(label: 0, to: FileTags.read(url), colourNames: colours), to: url)
        XCTAssertEqual(FileTags.read(url), .init(label: 0, entries: ["Önemli"]))
    }

    func testRemovingTheLastTagRemovesTheAttribute() throws {
        let url = try folder("f")
        try FileTags.write(.init(label: 7, entries: ["Turuncu\n7"]), to: url)
        try FileTags.write(FileTags.applying(label: 0, to: FileTags.read(url), colourNames: colours), to: url)
        XCTAssertEqual(FileTags.read(url), .init(label: 0, entries: []))
    }

    func testOwnColouredTagsSurviveAColourChange() {
        let s = FileTags.applying(label: 4, to: .init(label: 6, entries: ["Müşteri\n6", "Red\n6"]), colourNames: colours)
        XCTAssertEqual(s.entries, ["Müşteri\n6", "Mavi\n4"])
        XCTAssertEqual(FileTags.applying(label: 0, to: s, colourNames: colours).entries, [])
    }
}
