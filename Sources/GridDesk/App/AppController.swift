import AppKit
import GridDeskCore

/// Owns the desktop model and window, keeps the layout in sync with the Desktop folder and performs file operations.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, GridDeskActions {
    /// Demo mode (`GRIDDESK_DEMO_DIR=/some/folder`): shows that folder instead of the Desktop, off screen,
    /// without touching Finder. Used to make README screenshots and for development.
    static let demoDirectory: URL? = ProcessInfo.processInfo.environment["GRIDDESK_DEMO_DIR"].map { URL(fileURLWithPath: $0) }
    private var isDemo: Bool { Self.demoDirectory != nil }

    let desktopURL = AppController.demoDirectory ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]

    private var watcher: DesktopWatcher!
    private let store = LayoutStore(url: AppController.demoDirectory.map { $0.appendingPathComponent(".griddesk-layout.json") }
        ?? LayoutStore.defaultURL())
    private var statusMenu: StatusMenuController?
    private var panel: DesktopPanel?
    private var desktopView: DesktopView?

    private var items: [DesktopItem] = []
    /// Cells the user chose (persisted). Items outside the current grid keep their preferred cell here.
    private var preferred: [String: Cell] = [:]
    /// Cells actually used on screen.
    private var effective: [String: Cell] = [:]
    /// Files we are about to create (drops, new folder, paste) and where they should appear.
    private var pendingPlacements: [String: (cell: Cell, expires: Date)] = [:]
    private var pendingRename: String?
    private var stageManagerTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    private static let displayKey = "main"

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = MainMenu.build()
        installSignalHandlers()

        watcher = DesktopWatcher(directory: desktopURL)
        watcher.onChange = { [weak self] items, renames in self?.desktopChanged(items: items, renames: renames) }

        // First run: keep the user's current Finder arrangement (read while Finder icons are still visible).
        if !isDemo && store.layout(for: Self.displayKey).isEmpty && !FinderDesktopController.finderIconsHidden {
            importFinderLayout()
        }

        // Only take over the desktop if we can actually read it (Files & Folders permission).
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: desktopURL.path)
        } catch {
            NSLog("GridDesk: cannot read Desktop: \(error)")
            let alert = NSAlert()
            alert.messageText = L("alert.noAccess.title", "GridDesk can't read your Desktop folder")
            alert.informativeText = L("alert.noAccess.text", "Allow access in System Settings → Privacy & Security → Files and Folders, then open GridDesk again. Finder's desktop icons were left untouched.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        if isDemo {
            createWindow()
            watcher.start()
            return
        }

        FinderDesktopController.startWatchdog()
        FinderDesktopController.hideFinderIcons()
        Settings.shared.hasCompletedFirstRun = true

        createWindow()
        statusMenu = StatusMenuController(actions: self)
        watcher.start()

        let nc = NotificationCenter.default
        nc.addObserver(forName: .gridDeskSettingsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        stageManagerTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStageManagerVisibility() }
        }
        updateStageManagerVisibility()
    }

    func applicationWillTerminate(_ notification: Notification) {
        watcher?.stop()
        if !isDemo { FinderDesktopController.restoreFinderIcons() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateNow }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            let demo = isDemo
            source.setEventHandler {
                if !demo { FinderDesktopController.restoreFinderIcons() }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
        // `kill -USR1 <pid>` writes a picture of the desktop layer (over the wallpaper) and the item
        // frames to ~/Library/Application Support/GridDesk/ — handy for bug reports.
        signal(SIGUSR1, SIG_IGN)
        let usr1 = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        usr1.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.writeDiagnostics() } }
        usr1.resume()
        signalSources.append(usr1)
    }

    private func writeDiagnostics() {
        guard let view = desktopView, let screen = mainScreen else { return }
        let dir = isDemo ? desktopURL : LayoutStore.defaultURL().deletingLastPathComponent()
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.32, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        if isDemo {
            NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.16, blue: 0.32, alpha: 1),
                                NSColor(calibratedRed: 0.30, green: 0.22, blue: 0.48, alpha: 1),
                                NSColor(calibratedRed: 0.75, green: 0.42, blue: 0.45, alpha: 1)])?
                .draw(in: NSRect(origin: .zero, size: size), angle: -60)
        } else if let url = NSWorkspace.shared.desktopImageURL(for: screen), let wall = NSImage(contentsOf: url) {
            wall.draw(in: NSRect(origin: .zero, size: size))
        }
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("debug-snapshot.png"))
        var lines = ["grid: \(view.grid)", "selection: \(view.selection.sorted())"]
        for (name, cell) in effective.sorted(by: { Cell.columnMajorLess($0.value, $1.value) }) {
            lines.append("\(cell.col),\(cell.row)\t\(view.grid.frame(for: cell))\t\(name)")
        }
        try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("debug-layout.txt"), atomically: true, encoding: .utf8)
    }

    // MARK: - Window & grid

    private var mainScreen: NSScreen? {
        NSScreen.screens.first // the screen with the menu bar
    }

    private func createWindow() {
        guard let screen = mainScreen else { return }
        let panel = DesktopPanel(screen: screen)
        let view = DesktopView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.autoresizingMask = [.width, .height]
        view.controller = self
        panel.contentView = view
        if !isDemo { panel.orderFrontRegardless() }
        self.panel = panel
        self.desktopView = view
    }

    /// Grid inside the usable area (below the menu bar, above the Dock), in the view's flipped coordinates.
    private func currentGrid() -> GridMetrics {
        guard let screen = mainScreen else {
            return GridMetrics(cellWidth: 100, cellHeight: 130, origin: .zero, columns: 1, rows: 1)
        }
        let frame = screen.frame
        let visible = screen.visibleFrame
        let area = CGRect(x: visible.minX - frame.minX,
                          y: frame.maxY - visible.maxY,
                          width: visible.width,
                          height: visible.height)
        let s = Settings.shared
        let base = GridMetrics(area: area, cellWidth: s.cellWidth, cellHeight: s.cellHeight, margin: s.gridMargin)
        // Spread the columns over the full width so the right-most column sits at the screen edge.
        let width = floor((area.width - 2 * s.gridMargin) / CGFloat(base.columns))
        return GridMetrics(cellWidth: max(s.cellWidth, width), cellHeight: base.cellHeight,
                           origin: base.origin, columns: base.columns, rows: base.rows)
    }

    private func screensChanged() {
        guard let screen = mainScreen, let panel else { return }
        panel.setFrame(screen.frame, display: true)
        relayout()
    }

    private func settingsChanged() {
        desktopView?.refreshAllItemViews()
        if Settings.shared.autoArrange {
            arrange(by: Settings.shared.sortKey)
        } else {
            relayout()
        }
    }

    /// Stage Manager can hide desktop items ("Show items: on desktop" off); mirror Finder's behaviour.
    private func updateStageManagerVisibility() {
        let domain = "com.apple.WindowManager" as CFString
        CFPreferencesAppSynchronize(domain)
        let enabled = (CFPreferencesCopyAppValue("GloballyEnabled" as CFString, domain) as? NSNumber)?.boolValue ?? false
        let hide = (CFPreferencesCopyAppValue("HideDesktop" as CFString, domain) as? NSNumber)?.boolValue ?? false
        let shouldHide = enabled && hide
        guard let panel else { return }
        if shouldHide && panel.isVisible { panel.orderOut(nil) }
        if !shouldHide && !panel.isVisible { panel.orderFrontRegardless() }
    }

    // MARK: - Model updates

    private func desktopChanged(items newItems: [DesktopItem], renames: [String: String]) {
        items = newItems
        if !renames.isEmpty {
            preferred = LayoutEngine.applyingRenames(renames, to: preferred)
        } else if preferred.isEmpty {
            preferred = store.layout(for: Self.displayKey)
        }
        relayout()
        if let name = pendingRename, items.contains(where: { $0.name == name }) {
            pendingRename = nil
            desktopView?.beginRename(name: name)
        }
    }

    private func relayout() {
        if preferred.isEmpty { preferred = store.layout(for: Self.displayKey) }
        let grid = currentGrid()
        let names = Set(items.map(\.name))
        let now = Date()
        pendingPlacements = pendingPlacements.filter { $0.value.expires > now }

        if Settings.shared.autoArrange {
            let sorted = Settings.shared.sortKey.sorted(items).map(\.name)
            effective = LayoutEngine.arranged(ids: sorted, in: grid)
            preferred = effective
        } else {
            var saved = preferred.filter { names.contains($0.key) }
            for (name, p) in pendingPlacements where names.contains(name) && saved[name] == nil {
                saved[name] = p.cell
            }
            // New items are placed in Finder's name order so a batch lands predictably.
            let order = items.map(\.name)
            effective = LayoutEngine.place(ids: order, saved: saved, in: grid)
            for name in order where saved[name] == nil || pendingPlacements[name] != nil {
                saved[name] = effective[name]
                pendingPlacements[name] = nil
            }
            // Items pushed by a collision get their new spot remembered; out-of-grid ones keep their preference.
            for (name, cell) in saved where grid.contains(cell) && effective[name] != cell {
                saved[name] = effective[name]
            }
            preferred = saved
        }
        store.setLayout(preferred, for: Self.displayKey)
        desktopView?.update(items: items, layout: effective, grid: grid)
    }

    // MARK: - First run import

    private func importFinderLayout() {
        guard let positions = FinderDesktopController.finderIconPositions(), !positions.isEmpty,
              let screen = mainScreen else { return }
        let grid = currentGrid()
        let width = screen.frame.width
        // Finder anchors its grid at the right edge; keep left-side icons counted from the left,
        // right-side icons from the right, and rows by rank, so the arrangement survives the new grid.
        func ranks(_ values: [CGFloat]) -> [CGFloat: Int] {
            var groups: [CGFloat] = []
            for v in values.sorted() where groups.last.map({ v - $0 > 12 }) ?? true { groups.append(v) }
            var map: [CGFloat: Int] = [:]
            for v in values { map[v] = groups.lastIndex(where: { v - $0 >= -0.5 }) ?? 0 }
            return map
        }
        let rowRank = ranks(positions.values.map(\.y))
        let leftXs = positions.values.map(\.x).filter { $0 < width / 2 }
        let rightXs = positions.values.map(\.x).filter { $0 >= width / 2 }
        let leftRank = ranks(leftXs)
        let rightRank = ranks(rightXs.map { width - $0 })
        var cells: [String: Cell] = [:]
        for (name, p) in positions {
            let row = min(rowRank[p.y] ?? 0, grid.rows - 1)
            let col: Int
            if p.x < width / 2 {
                // Keep the gap between left-side groups proportional to cell width.
                let rank = leftRank[p.x] ?? 0
                let byDistance = Int(((p.x - grid.origin.x) / grid.cellWidth).rounded(.down))
                col = max(rank, min(byDistance, grid.columns - 1))
            } else {
                col = max(0, grid.columns - 1 - (rightRank[width - p.x] ?? 0))
            }
            cells[name] = Cell(col: col, row: row)
        }
        let placed = LayoutEngine.place(ids: cells.keys.sorted(), saved: cells, in: grid)
        store.setLayout(placed, for: Self.displayKey)
        preferred = placed
    }

    // MARK: - GridDeskActions

    func cleanUp() {
        // Remove gaps, keeping the current column-major order.
        let ordered = items.map(\.name).sorted { a, b in
            guard let ca = effective[a], let cb = effective[b] else { return a < b }
            return Cell.columnMajorLess(ca, cb)
        }
        preferred = LayoutEngine.arranged(ids: ordered, in: currentGrid())
        relayout()
    }

    func arrange(by key: SortKey) {
        preferred = LayoutEngine.arranged(ids: key.sorted(items).map(\.name), in: currentGrid())
        relayout()
    }

    func revealDesktopFolder() {
        NSWorkspace.shared.open(desktopURL)
    }

    func quitRestoringFinder() {
        NSApp.terminate(nil)
    }

    func openWallpaperSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Operations requested by the desktop view

    func moveItems(_ names: [String], from anchor: Cell, to target: Cell) {
        if Settings.shared.autoArrange { Settings.shared.autoArrange = false } // manual placement wins
        let grid = currentGrid()
        let moved = LayoutEngine.move(ids: names, from: anchor, to: target, layout: effective, in: grid)
        for name in names { preferred[name] = moved[name] }
        // Keep everything else where it is on screen.
        for (name, cell) in effective where !names.contains(name) { preferred[name] = cell }
        relayout()
    }

    func open(_ urls: [URL]) {
        for url in urls { NSWorkspace.shared.open(url) }
    }

    func open(_ urls: [URL], withApplication app: URL) {
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func trash(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.recycle(urls) { _, error in
            if let error { NSLog("GridDesk: trash failed: \(error)") }
        }
    }

    func rename(_ item: DesktopItem, to newName: String) {
        var finalName = newName
        // When the extension is hidden the user edits the display name; keep the real extension.
        if item.displayName != item.name, !item.url.pathExtension.isEmpty,
           (newName as NSString).pathExtension.isEmpty {
            finalName = newName + "." + item.url.pathExtension
        }
        guard FileOps.isValidFileName(finalName) else { NSSound.beep(); return }
        let dest = item.url.deletingLastPathComponent().appendingPathComponent(finalName)
        if FileManager.default.fileExists(atPath: dest.path), dest.path.lowercased() != item.url.path.lowercased() {
            NSSound.beep()
            return
        }
        do {
            try FileManager.default.moveItem(at: item.url, to: dest)
            desktopView?.selectWhenAppearing = [finalName]
            if let cell = preferred.removeValue(forKey: item.name) { preferred[finalName] = cell }
            store.setLayout(preferred, for: Self.displayKey)
        } catch {
            NSLog("GridDesk: rename failed: \(error)")
            NSSound.beep()
        }
    }

    func copyToPasteboard(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    func pasteFiles(at cell: Cell?) {
        guard let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return }
        importFiles(urls, copy: true, at: cell ?? LayoutEngine.firstFree(occupied: Set(effective.values), in: currentGrid()) ?? Cell(col: 0, row: 0))
    }

    func newFolder(at cell: Cell?) {
        let grid = currentGrid()
        let occupied = Set(effective.values)
        let target = cell.flatMap { LayoutEngine.nearestFree(to: $0, occupied: occupied, in: grid) }
            ?? LayoutEngine.firstFree(occupied: occupied, in: grid)
        let url = FileOps.uniqueURL(for: L("newFolder.name", "untitled folder"), in: desktopURL)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            if let target { pendingPlacements[url.lastPathComponent] = (target, Date().addingTimeInterval(15)) }
            pendingRename = url.lastPathComponent
            watcher.reload()
        } catch {
            NSLog("GridDesk: new folder failed: \(error)")
            NSSound.beep()
        }
    }

    /// Files dropped or pasted onto the desktop.
    func importFiles(_ urls: [URL], copy: Bool, at cell: Cell) {
        let grid = currentGrid()
        var occupied = Set(effective.values)
        var plan: [(URL, URL, Cell?)] = []
        for url in urls {
            let alreadyHere = url.deletingLastPathComponent().standardizedFileURL == desktopURL.standardizedFileURL
            if alreadyHere && !copy { continue }
            let dest = FileOps.uniqueURL(for: url.lastPathComponent, in: desktopURL)
            let target = LayoutEngine.nearestFree(to: cell, occupied: occupied, in: grid)
            if let target { occupied.insert(target) }
            plan.append((url, dest, target))
        }
        desktopView?.selectWhenAppearing = Set(plan.map { $0.1.lastPathComponent })
        for (_, dest, target) in plan {
            if let target { pendingPlacements[dest.lastPathComponent] = (target, Date().addingTimeInterval(30)) }
        }
        let ops = plan.map { ($0.0, $0.1) }
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            for (src, dest) in ops {
                do {
                    if copy { try fm.copyItem(at: src, to: dest) } else { try fm.moveItem(at: src, to: dest) }
                } catch {
                    NSLog("GridDesk: import failed for \(src.path): \(error)")
                }
            }
        }
    }

    // MARK: - Finder-style item commands

    /// Reserves the free cell nearest to `source` for a file that is about to be created.
    private func reserveCell(near source: URL, for newName: String) {
        let grid = currentGrid()
        let occupied = Set(effective.values).union(pendingPlacements.values.map(\.cell))
        let start = effective[source.lastPathComponent] ?? Cell(col: 0, row: 0)
        if let cell = LayoutEngine.nearestFree(to: start, occupied: occupied, in: grid) {
            pendingPlacements[newName] = (cell, Date().addingTimeInterval(60))
        }
    }

    func showInfo(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let list = urls.map { "POSIX file \"" + $0.path.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let source = "tell application \"Finder\"\nactivate\n" + list.map { "open information window of ((\($0)) as alias)" }.joined(separator: "\n") + "\nend tell"
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let error { NSLog("GridDesk: Get Info failed: \(error)") }
        }
    }

    func duplicate(_ urls: [URL]) {
        var jobs: [(URL, URL)] = []
        for url in urls {
            let ns = url.lastPathComponent as NSString
            let ext = ns.pathExtension
            let base = String(format: L("duplicate.name", "%@ copy"), ext.isEmpty ? ns as String : ns.deletingPathExtension)
            let dest = FileOps.uniqueURL(for: ext.isEmpty ? base : base + "." + ext, in: url.deletingLastPathComponent())
            reserveCell(near: url, for: dest.lastPathComponent)
            jobs.append((url, dest))
        }
        desktopView?.selectWhenAppearing = Set(jobs.map { $0.1.lastPathComponent })
        DispatchQueue.global(qos: .userInitiated).async {
            for (src, dest) in jobs {
                do { try FileManager.default.copyItem(at: src, to: dest) } catch { NSLog("GridDesk: duplicate failed: \(error)") }
            }
        }
    }

    func makeAlias(_ urls: [URL]) {
        var made: Set<String> = []
        for url in urls {
            let name = String(format: L("alias.name", "%@ alias"), url.lastPathComponent)
            let dest = FileOps.uniqueURL(for: name, in: url.deletingLastPathComponent())
            do {
                let data = try url.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
                reserveCell(near: url, for: dest.lastPathComponent)
                try URL.writeBookmarkData(data, to: dest)
                made.insert(dest.lastPathComponent)
            } catch {
                NSLog("GridDesk: make alias failed: \(error)")
                NSSound.beep()
            }
        }
        desktopView?.selectWhenAppearing = made
    }

    func compress(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let dir = first.deletingLastPathComponent()
        let zipName = urls.count == 1 ? first.lastPathComponent + ".zip" : L("compress.archiveName", "Archive") + ".zip"
        let dest = FileOps.uniqueURL(for: zipName, in: dir)
        reserveCell(near: first, for: dest.lastPathComponent)
        desktopView?.selectWhenAppearing = [dest.lastPathComponent]
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            if urls.count == 1 {
                p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, dest.path]
            } else {
                p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                p.currentDirectoryURL = dir
                p.arguments = ["-q", "-r", "-y", dest.path] + urls.map(\.lastPathComponent)
            }
            do { try p.run(); p.waitUntilExit() } catch { NSLog("GridDesk: compress failed: \(error)") }
        }
    }

    func setLabel(_ label: Int, for urls: [URL]) {
        for url in urls {
            var u = url
            var values = URLResourceValues()
            values.labelNumber = label
            do { try u.setResourceValues(values) } catch { NSLog("GridDesk: set label failed: \(error)") }
        }
        watcher.reload()
    }

    /// Files dropped onto a folder icon.
    func transfer(_ urls: [URL], into folder: URL, copy: Bool) {
        let sources = urls.filter { $0.standardizedFileURL != folder.standardizedFileURL }
        DispatchQueue.global(qos: .userInitiated).async {
            for url in sources {
                do { try FileOps.transfer(url, into: folder, copy: copy) } catch {
                    NSLog("GridDesk: transfer failed for \(url.path): \(error)")
                }
            }
        }
    }
}
