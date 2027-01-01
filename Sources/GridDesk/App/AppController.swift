import AppKit
import GridDeskCore

/// Owns the desktop model and window, keeps the layout in sync with the Desktop folder and performs file operations.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, GridDeskActions {
    /// Demo mode (`GRIDDESK_DEMO_DIR=/some/folder`): shows that folder instead of the Desktop, off screen,
    /// without touching Finder. Used to make README screenshots and for development.
    nonisolated static let demoDirectory: URL? = ProcessInfo.processInfo.environment["GRIDDESK_DEMO_DIR"].map { URL(fileURLWithPath: $0) }
    private var isDemo: Bool { Self.demoDirectory != nil }
    /// Pictures of the demo list only what comes with macOS, not the apps someone happens to use.
    nonisolated static func mayList(_ path: String) -> Bool {
        demoDirectory == nil || path == "/Applications/Safari.app" || ["/System/", "/usr/"].contains(where: path.hasPrefix)
    }

    let desktopURL = AppController.demoDirectory ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]

    private var watcher: DesktopWatcher!
    private let store = LayoutStore(url: AppController.demoDirectory.map { $0.appendingPathComponent(".griddesk-layout.json") }
        ?? LayoutStore.defaultURL())
    private var statusMenu: StatusMenuController?
    private var convertService: ConvertService?
    private var panel: DesktopPanel?
    private var desktopView: DesktopView?

    private var items: [DesktopItem] = []
    /// Cells the user chose (persisted). Items outside the current grid keep their preferred cell here.
    private var preferred: [String: Cell] = [:]
    /// Cells actually used on screen.
    private var effective: [String: Cell] = [:]
    /// Files we are about to create (drops, new folder, paste) and where they should appear.
    /// They don't expire while the job that creates them is running, however long a copy takes.
    private var pendingPlacements: [String: (cell: Cell, expires: Date)] = [:]
    /// Names promised to files that running jobs are still creating (see `FileOps.nameKey`).
    private var reservedNames = Set<String>()
    /// Where recently vanished items were.
    private var memory = CellMemory()
    private var history = DesktopHistory()
    private var pendingRename: String?
    private var stageManagerTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    // Running file jobs
    private struct RunningJob {
        let id = UUID()
        let label: String
        let progress: JobProgress
        let started = Date()
    }
    private var jobs: [RunningJob] = []
    private var progressTimer: Timer?
    private var jobActivity: NSObjectProtocol?
    private var quitWhenJobsFinish = false
    /// When the user started a log-out, restart or shut-down.
    private var sessionEndRequested: Date?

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
            #if DEBUG
            if CommandLine.arguments.dropFirst().first == "--screenshots" { Screenshots.start(self) }
            #endif
            return
        }

        FinderDesktopController.startWatchdog()
        FinderDesktopController.hideFinderIcons()
        Settings.shared.hasCompletedFirstRun = true

        createWindow()
        KeepAwake.shared.recover()
        statusMenu = StatusMenuController(actions: self)
        // Restores the volume of apps the user has turned down before.
        _ = AudioMixer.shared
        _ = MouseWheel.shared
        convertService = ConvertService { [weak self] urls in ConvertMenu.popUp(for: urls) { self?.convert(urls, to: $0) } }
        NSApp.servicesProvider = convertService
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
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sessionEndRequested = Date() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.activeSpaceChanged() }
        }
        stageManagerTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStageManagerVisibility() }
        }
        updateStageManagerVisibility()
    }

    func applicationWillTerminate(_ notification: Notification) {
        watcher?.stop()
        if !isDemo {
            KeepAwake.shared.shutDown()
            AudioMixer.shared.shutDown()
        }
        // Restarting Finder in the middle of a log-out can hold the log-out up; Finder reads the setting at the
        // next login anyway. (The request is ignored after a while in case the user cancelled it.)
        let sessionEnding = sessionEndRequested.map { Date().timeIntervalSince($0) < 120 } ?? false
        if !isDemo { FinderDesktopController.restoreFinderIcons(relaunch: !sessionEnding) }
    }

    /// Quitting in the middle of a copy would leave half a file behind, so ask first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !jobs.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("alert.busy.title", "GridDesk is still working on files")
        alert.informativeText = L("alert.busy.text", "If you quit now, files that are being copied or converted will be incomplete.")
        alert.addButton(withTitle: L("alert.busy.wait", "Quit When Finished"))
        alert.addButton(withTitle: L("alert.busy.quit", "Quit Now"))
        alert.addButton(withTitle: L("alert.cancel", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if jobs.isEmpty { return .terminateNow } // finished while the question was open
            quitWhenJobsFinish = true
            return .terminateLater
        case .alertSecondButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }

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
        if !isDemo { lines += ["volume: \(AudioMixer.shared.diagnostics)", "wheel: \(MouseWheel.shared.diagnostics)"] }
        try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("debug-layout.txt"), atomically: true, encoding: .utf8)
    }

    #if DEBUG
    var demoView: DesktopView? { desktopView }
    var demoWindow: NSWindow? { panel }
    #endif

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

    /// Arriving on a desktop without app windows normally activates Finder, the owner of the desktop window. With
    /// Finder's desktop hidden, macOS activates the next app in line instead and, when that app is full screen,
    /// slides straight back to its Space. Take Finder's place before that happens.
    private func activeSpaceChanged() {
        guard !isDemo, let panel, panel.isVisible, panel.isOnActiveSpace, !NSApp.isActive,
              NSEvent.pressedMouseButtons == 0, !appWindowsOnScreen() else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Whether a regular app (one with a Dock icon) shows a window on the current Space.
    private func appWindowsOnScreen() -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let owners = Set(windows.filter { ($0[kCGWindowLayer] as? Int) == 0 && ($0[kCGWindowAlpha] as? Double ?? 1) > 0 }
            .compactMap { $0[kCGWindowOwnerPID] as? pid_t })
        return owners.contains { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }
    }

    private func settingsChanged() {
        desktopView?.refreshAllItemViews()
        relayout() // sorts by itself when Auto Arrange is on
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
            for (old, new) in renames {
                if let cell = preferred[old] { memory.remember(old, at: cell, renamedTo: new) }
            }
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
            for (name, cell) in preferred where !names.contains(name) { memory.remember(name, at: cell) }
            var saved = preferred.filter { names.contains($0.key) }
            // Files we created go to their reserved cell, returning ones to where they were. Neither may push
            // away an icon that is already there.
            var arriving: [String: Cell] = [:]
            for (name, p) in pendingPlacements where names.contains(name) {
                if saved[name] == nil { arriving[name] = p.cell }
                pendingPlacements[name] = nil
            }
            saved = LayoutEngine.merging(arriving, into: saved, in: grid)
            // New items are placed in Finder's name order so a batch lands predictably.
            let order = items.map(\.name)
            saved = memory.restore(order, into: saved, in: grid)
            effective = LayoutEngine.place(ids: order, saved: saved, in: grid)
            for name in order where saved[name] == nil { saved[name] = effective[name] }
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
        changingLayout(L("ctx.cleanUp", "Clean Up")) {
            // Remove gaps, keeping the current column-major order.
            let ordered = items.map(\.name).sorted { a, b in
                guard let ca = effective[a], let cb = effective[b] else { return a < b }
                return Cell.columnMajorLess(ca, cb)
            }
            preferred = LayoutEngine.arranged(ids: ordered, in: currentGrid())
        }
    }

    func arrange(by key: SortKey) {
        changingLayout(L("ctx.sortBy", "Sort By")) {
            Settings.shared.sortKey = key
            preferred = LayoutEngine.arranged(ids: key.sorted(items).map(\.name), in: currentGrid())
        }
    }

    func toggleAutoArrange() {
        changingLayout(L("ctx.autoArrange", "Auto Arrange")) { Settings.shared.autoArrange.toggle() }
    }

    /// Runs a user command that moves icons, applies it and makes it undoable.
    private func changingLayout(_ title: String, _ change: () -> Void) {
        let before = layoutSnapshot()
        change()
        relayout()
        if layoutSnapshot() != before { history.push(.init(title: title, step: .layout(before))) }
    }

    private func layoutSnapshot() -> DesktopHistory.Layout {
        .init(cells: preferred, autoArrange: Settings.shared.autoArrange, sortKey: Settings.shared.sortKey)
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
        changingLayout(L("undo.moveIcons", "Move Icons")) {
            Settings.shared.autoArrange = false // manual placement wins
            let moved = LayoutEngine.move(ids: names, from: anchor, to: target, layout: effective, in: currentGrid())
            for name in names { preferred[name] = moved[name] }
            // Keep everything else where it is on screen.
            for (name, cell) in effective where !names.contains(name) { preferred[name] = cell }
        }
    }

    func open(_ urls: [URL]) {
        for url in urls { NSWorkspace.shared.open(url) }
    }

    func open(_ urls: [URL], withApplication app: URL) {
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func trash(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.recycle(urls) { trashed, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self else { return }
                    let changes = trashed.map { FileChange.moved(from: $0.key, to: $0.value) }
                    if !changes.isEmpty { self.history.push(.init(title: L("ctx.trash", "Move to Trash"), step: .files(changes))) }
                    if let error {
                        let left = urls.filter { FileOps.exists($0) }
                        self.showFailures(left.map { ($0.lastPathComponent, error) })
                    }
                }
            }
        }
    }

    func rename(_ item: DesktopItem, to typedName: String) {
        guard var finalName = FileOps.diskName(typed: typedName) else {
            showProblem(L("error.badName", "That name can't be used. Names can't start with a dot or contain a colon."), title: typedName)
            return
        }
        // When the extension is hidden the user edits the display name; keep the real extension.
        if item.displayName != FileOps.shownName(item.name), !item.isFolder, !item.url.pathExtension.isEmpty,
           (finalName as NSString).pathExtension.isEmpty {
            finalName += "." + item.url.pathExtension
        }
        let dest = item.url.deletingLastPathComponent().appendingPathComponent(finalName)
        do {
            guard !FileOps.exists(dest) || FileOps.sameFile(item.url, dest) else { throw FileOpError.nameTaken }
            try FileManager.default.moveItem(at: item.url, to: dest)
        } catch {
            showFailures([(finalName, error)])
            return
        }
        desktopView?.selectWhenAppearing(names: [finalName])
        if let cell = preferred.removeValue(forKey: item.name) { preferred[finalName] = cell }
        store.setLayout(preferred, for: Self.displayKey)
        history.push(.init(title: L("ctx.rename", "Rename"), step: .files([.moved(from: item.url, to: dest)])))
    }

    func copyToPasteboard(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    /// - Parameter move: move the files here instead of copying them (⌥⌘V, like Finder).
    func pasteFiles(at cell: Cell?, move: Bool = false) {
        guard let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return }
        importFiles(urls, copy: !move, at: cell ?? LayoutEngine.firstFree(occupied: takenCells, in: currentGrid()) ?? Cell(col: 0, row: 0))
    }

    func newFolder(at cell: Cell?) {
        let grid = currentGrid()
        let occupied = takenCells
        let target = cell.flatMap { LayoutEngine.nearestFree(to: $0, occupied: occupied, in: grid) }
            ?? LayoutEngine.firstFree(occupied: occupied, in: grid)
        let url = FileOps.uniqueURL(for: L("newFolder.name", "untitled folder"), in: desktopURL, isFolder: true, taken: reservedNames)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            if let target { pendingPlacements[url.lastPathComponent] = (target, Date().addingTimeInterval(15)) }
            pendingRename = url.lastPathComponent
            history.push(.init(title: L("ctx.newFolder", "New Folder"), step: .files([.created(url)])))
            watcher.reload()
        } catch {
            showFailures([(url.lastPathComponent, error)])
        }
    }

    /// Files dropped or pasted onto the desktop.
    func importFiles(_ urls: [URL], copy: Bool, at cell: Cell) {
        // Dragged from a Finder window that shows the desktop: just put the icons there.
        let (here, elsewhere) = urls.partitioned { !copy && FileOps.sameLocation($0.deletingLastPathComponent(), desktopURL) }
        if !here.isEmpty {
            placeIcons(here.map(\.lastPathComponent), near: cell)
            desktopView?.select(names: here.map(\.lastPathComponent))
        }
        guard !elsewhere.isEmpty else { return }

        let plan = planArrivals(elsewhere, at: cell)
        startJob(copy ? L("ctx.copy", "Copy") : L("undo.move", "Move"), status: copy ? statusCopying : statusMoving,
                 reading: plan.map(\.source), creating: plan.map(\.dest)) { progress in
            var result = FileJobResult()
            for step in plan {
                result.attempt(step.source) {
                    copy ? .created(try FileOps.copy(step.source, to: step.dest, progress: progress))
                        : .moved(from: step.source, to: try FileOps.move(step.source, to: step.dest, progress: progress))
                }
            }
            return result
        }
    }

    /// Files another app creates on request (pictures from a browser, Photos, mail attachments). Each one is
    /// written to a temporary folder first, then moved to the desktop or `folder` like any other file.
    func receivePromises(_ receivers: [NSFilePromiseReceiver], into folder: URL?, at cell: Cell) {
        for receiver in receivers {
            do {
                let temp = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                       appropriateFor: desktopURL, create: true)
                receiver.receivePromisedFiles(atDestination: temp, options: [:], operationQueue: promiseQueue) { url, error in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { [weak self] in
                            if let error { self?.showFailures([(url.lastPathComponent, error)]); return }
                            self?.adoptPromisedFile(url, into: folder, at: cell)
                        }
                    }
                }
            } catch {
                showFailures([(desktopURL.lastPathComponent, error)])
            }
        }
    }

    private let promiseQueue = OperationQueue()

    private func adoptPromisedFile(_ file: URL, into folder: URL?, at cell: Cell) {
        let dest = folder.map { FileOps.uniqueURL(for: file.lastPathComponent, in: $0) } ?? planArrivals([file], at: cell)[0].dest
        startJob(L("ctx.copy", "Copy"), status: statusCopying, reading: [file], creating: folder == nil ? [dest] : []) { progress in
            var result = FileJobResult()
            result.attempt(file) { .created(try FileOps.move(file, to: dest, progress: progress)) }
            rmdir(file.deletingLastPathComponent().path) // the temporary folder, once it is empty
            return result
        }
    }

    /// Cells in use, including those waiting for files that are still being copied.
    private var takenCells: Set<Cell> { Set(effective.values).union(pendingPlacements.values.map(\.cell)) }

    private func placeIcons(_ names: [String], near cell: Cell) {
        changingLayout(L("undo.moveIcons", "Move Icons")) {
            Settings.shared.autoArrange = false
            let grid = currentGrid()
            preferred = effective.filter { !names.contains($0.key) }
            for name in names where effective[name] != nil {
                preferred[name] = LayoutEngine.nearestFree(to: cell, occupied: Set(preferred.values), in: grid)
            }
        }
    }

    /// Picks a free name and a free cell near `cell` for every file about to arrive on the desktop.
    private func planArrivals(_ sources: [URL], at cell: Cell) -> [(source: URL, dest: URL)] {
        let grid = currentGrid()
        var plan: [(source: URL, dest: URL)] = []
        for source in sources {
            let dest = FileOps.uniqueURL(for: source.lastPathComponent, in: desktopURL,
                                         isFolder: FileOps.isPlainFolder(source), taken: reservedNames)
            reserve(dest, at: LayoutEngine.nearestFree(to: cell, occupied: takenCells, in: grid))
            plan.append((source, dest))
        }
        return plan
    }

    private func reserve(_ dest: URL, at cell: Cell?) {
        reservedNames.insert(FileOps.nameKey(dest.lastPathComponent))
        if let cell { pendingPlacements[dest.lastPathComponent] = (cell, .distantFuture) }
    }

    /// The free cell nearest to the icon of `source`.
    private func cell(near source: URL) -> Cell? {
        LayoutEngine.nearestFree(to: effective[source.lastPathComponent] ?? Cell(col: 0, row: 0), occupied: takenCells, in: currentGrid())
    }

    // MARK: - File jobs

    private var statusCopying: String { L("status.copying", "Copying") }
    private var statusMoving: String { L("status.moving", "Moving") }

    /// Runs `work` in the background, then records it for undo and reports what failed.
    /// - Parameter files: the desktop files it creates; their names and cells stay reserved until it is done.
    /// - Parameter sources: what it reads, to work out the percentage.
    private func startJob(_ title: String, status: String, reading sources: [URL], creating files: [URL],
                          work: @escaping @Sendable (JobProgress) -> FileJobResult) {
        desktopView?.selectWhenAppearing(names: Set(files.map(\.lastPathComponent)))
        let job = jobStarted(status)
        job.progress.expect(sources)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work(job.progress)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self else { return }
                    for file in files {
                        self.reservedNames.remove(FileOps.nameKey(file.lastPathComponent))
                        // The folder watcher may need a moment to notice the last file.
                        self.pendingPlacements[file.lastPathComponent]?.expires = Date().addingTimeInterval(5)
                    }
                    if !result.changes.isEmpty { self.history.push(.init(title: title, step: .files(result.changes))) }
                    self.watcher.reload()
                    self.jobEnded(job)
                    self.showFailures(result.failures.map { ($0.name, $0.error) })
                }
            }
        }
    }

    private func jobStarted(_ label: String) -> RunningJob {
        let job = RunningJob(label: label, progress: JobProgress())
        jobs.append(job)
        if jobActivity == nil {
            // Keeps macOS from napping the app or putting the Mac to sleep in the middle of a copy.
            jobActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Copying files")
        }
        if progressTimer == nil {
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateBusyIndicator() }
            }
            RunLoop.main.add(timer, forMode: .common)
            progressTimer = timer
        }
        return job
    }

    private func jobEnded(_ job: RunningJob) {
        jobs.removeAll { $0.id == job.id }
        updateBusyIndicator()
        guard jobs.isEmpty else { return }
        progressTimer?.invalidate()
        progressTimer = nil
        if let activity = jobActivity { ProcessInfo.processInfo.endActivity(activity) }
        jobActivity = nil
        if quitWhenJobsFinish {
            quitWhenJobsFinish = false
            NSApp.reply(toApplicationShouldTerminate: true)
        }
    }

    /// "Compressing 42%" next to the menu bar icon, for jobs that take a noticeable time.
    private func updateBusyIndicator() {
        let slow = jobs.filter { Date().timeIntervalSince($0.started) > 0.8 }
        guard let job = slow.first else { statusMenu?.setBusy(nil); return }
        var text = job.label
        if let fraction = job.progress.fraction {
            // 100% only once it is really finished.
            text = String(format: L("status.percent", "%1$@ %2$d%%"), job.label, min(99, Int(fraction * 100)))
        } else {
            text += "…"
        }
        if slow.count > 1 { text += " +\(slow.count - 1)" }
        statusMenu?.setBusy(text)
    }

    private func showFailures(_ failures: [(name: String, error: Error)]) {
        guard let first = failures.first else { return }
        for f in failures { NSLog("GridDesk: failed for %@: %@", f.name, "\(f.error)") }
        let title = failures.count == 1
            ? String(format: L("error.one", "“%@” couldn't be processed"), FileOps.shownName(first.name))
            : String(format: L("error.many", "%d items couldn't be processed"), failures.count)
        let lines = failures.prefix(6).map { f in
            failures.count == 1 ? describe(f.error) : "• \(FileOps.shownName(f.name)): \(describe(f.error))"
        }
        showProblem(lines.joined(separator: "\n") + (failures.count > 6 ? "\n…" : ""), title: title)
    }

    private func describe(_ error: Error) -> String {
        guard let e = error as? FileOpError else { return error.localizedDescription }
        switch e {
        case .intoItself: return L("error.intoItself", "A folder can't be copied or moved into itself.")
        case .nameTaken: return L("error.nameTaken", "There is already an item with that name.")
        case .missing: return L("error.missing", "The item is no longer there.")
        case .toolFailed(let text): return text
        }
    }

    private func showProblem(_ text: String, title: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        // Not modal right away: we may be in the middle of a drag or a layout update.
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    // MARK: - Undo

    var undoTitle: String? { history.undoTitle }
    var redoTitle: String? { history.redoTitle }

    func undo() { step(.undo) }
    func redo() { step(.redo) }

    private func step(_ direction: DesktopHistory.Direction) {
        // A file job may still be producing what we would have to undo.
        guard jobs.isEmpty, let entry = history.pop(direction) else { NSSound.beep(); return }
        switch entry.step {
        case .layout(let old):
            let current = layoutSnapshot()
            let names = Set(items.map(\.name))
            let known = old.cells.filter { names.contains($0.key) }
            Settings.shared.sortKey = old.sortKey
            Settings.shared.autoArrange = old.autoArrange
            // Files that appeared since then keep their place unless an old icon wants it back.
            preferred = LayoutEngine.merging(effective, into: known, in: currentGrid())
            relayout()
            history.pushBack(.init(title: entry.title, step: .layout(current)), after: direction)
        case .tags(let old):
            var current: [DesktopHistory.Tags] = []
            var failures: [(name: String, error: Error)] = []
            for t in old {
                let state = FileTags.read(t.url)
                do {
                    try FileTags.write(t.state, to: t.url)
                    current.append(.init(url: t.url, state: state))
                } catch { failures.append((t.url.lastPathComponent, error)) }
            }
            watcher.reload()
            if !current.isEmpty { history.pushBack(.init(title: entry.title, step: .tags(current)), after: direction) }
            showFailures(failures)
        case .files(let changes):
            let job = jobStarted(statusMoving)
            DispatchQueue.global(qos: .userInitiated).async {
                let result = FileOps.revert(changes)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { [weak self] in
                        guard let self else { return }
                        if !result.changes.isEmpty {
                            self.history.pushBack(.init(title: entry.title, step: .files(result.changes)), after: direction)
                        }
                        let back = result.changes.compactMap { change -> String? in
                            guard case .moved(_, let to) = change,
                                  FileOps.sameLocation(to.deletingLastPathComponent(), self.desktopURL) else { return nil }
                            return to.lastPathComponent
                        }
                        self.desktopView?.selectWhenAppearing(names: Set(back))
                        self.watcher.reload()
                        self.jobEnded(job)
                        self.showFailures(result.failures.map { ($0.name, $0.error) })
                    }
                }
            }
        }
    }

    // MARK: - Finder-style item commands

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
        var copies: [(source: URL, dest: URL)] = []
        for url in urls {
            let isFolder = FileOps.isPlainFolder(url)
            let parts = FileOps.splitName(url.lastPathComponent, isFolder: isFolder)
            let name = FileOps.joinName(String(format: L("duplicate.name", "%@ copy"), parts.base), parts.ext)
            let dest = FileOps.uniqueURL(for: name, in: desktopURL, isFolder: isFolder, taken: reservedNames)
            reserve(dest, at: cell(near: url))
            copies.append((url, dest))
        }
        startJob(L("ctx.duplicate", "Duplicate"), status: statusCopying, reading: copies.map(\.source),
                 creating: copies.map(\.dest)) { [copies] progress in
            var result = FileJobResult()
            for copy in copies {
                result.attempt(copy.source) { .created(try FileOps.copy(copy.source, to: copy.dest, progress: progress)) }
            }
            return result
        }
    }

    func makeAlias(_ urls: [URL]) {
        var result = FileJobResult()
        for url in urls {
            result.attempt(url) {
                let name = String(format: L("alias.name", "%@ alias"), url.lastPathComponent)
                let dest = FileOps.uniqueURL(for: name, in: desktopURL, isFolder: true, taken: reservedNames)
                let data = try url.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
                try URL.writeBookmarkData(data, to: dest)
                if let cell = cell(near: url) { pendingPlacements[dest.lastPathComponent] = (cell, Date().addingTimeInterval(15)) }
                return .created(dest)
            }
        }
        let made = result.changes.compactMap { change -> String? in
            if case .created(let url) = change { return url.lastPathComponent }
            return nil
        }
        if !made.isEmpty { history.push(.init(title: L("ctx.makeAlias", "Make Alias"), step: .files(result.changes))) }
        desktopView?.selectWhenAppearing(names: Set(made))
        watcher.reload()
        showFailures(result.failures.map { ($0.name, $0.error) })
    }

    func compress(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let base = urls.count == 1 ? first.lastPathComponent : L("compress.archiveName", "Archive")
        let dest = FileOps.uniqueURL(for: base + ".zip", in: desktopURL, taken: reservedNames)
        reserve(dest, at: cell(near: first))
        startJob(L("ctx.compress", "Compress"), status: L("status.compressing", "Compressing"), reading: urls, creating: [dest]) { progress in
            var result = FileJobResult()
            result.attempt(dest) { .created(try FileOps.compress(urls, to: dest, progress: progress)) }
            return result
        }
    }

    /// Converts files next to where they are. They can be anywhere, not only on the desktop.
    func convert(_ urls: [URL], to target: ConversionTarget) {
        var plan: [(sources: [URL], dest: URL)] = [], taken: [URL: Set<String>] = [:]
        for batch in ConversionPlan.batches(urls, to: target) {
            let first = batch[0], onDesktop = FileOps.sameFile(first.deletingLastPathComponent(), desktopURL)
            let folder = onDesktop ? desktopURL : first.deletingLastPathComponent()
            let asFolder = Converter.makesFolder(first, to: target)
            let name = ConversionPlan.name(for: batch, to: target, asFolder: asFolder)
            let dest = FileOps.uniqueURL(for: name, in: folder, isFolder: asFolder, taken: onDesktop ? reservedNames : taken[folder] ?? [])
            if onDesktop { reserve(dest, at: cell(near: first)) } else { taken[folder, default: []].insert(FileOps.nameKey(dest.lastPathComponent)) }
            plan.append((batch, dest))
        }
        guard !plan.isEmpty else { return }
        let work = plan
        let mine = plan.map(\.dest).filter { FileOps.sameLocation($0.deletingLastPathComponent(), desktopURL) }
        startJob(L("undo.convert", "Convert"), status: L("status.converting", "Converting"), reading: plan.flatMap(\.sources), creating: mine) { progress in
            var result = FileJobResult()
            for (sources, dest) in work {
                result.attempt(sources[0]) {
                    try Converter.convert(sources, to: target, at: dest, progress: progress)
                    return .created(dest)
                }
            }
            OfficeApp.quitUnused()
            return result
        }
    }

    func chooseFilesToConvert() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = L("panel.convert.message", "Choose the files to convert")
        panel.prompt = L("panel.convert.choose", "Choose…")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        ConvertMenu.popUp(for: urls) { [weak self] in self?.convert(urls, to: $0) }
    }

    func setLabel(_ label: Int, for urls: [URL]) {
        var before: [DesktopHistory.Tags] = []
        var failures: [(name: String, error: Error)] = []
        for url in urls {
            let old = FileTags.read(url)
            do {
                try FileTags.write(FileTags.applying(label: label, to: old, colourNames: NSWorkspace.shared.fileLabels), to: url)
                before.append(.init(url: url, state: old))
            } catch { failures.append((url.lastPathComponent, error)) }
        }
        if !before.isEmpty { history.push(.init(title: L("ctx.tags", "Tags"), step: .tags(before))) }
        watcher.reload()
        showFailures(failures)
    }

    /// Files dropped onto a folder icon.
    func transfer(_ urls: [URL], into folder: URL, copy: Bool) {
        let sources = urls.filter { !FileOps.sameLocation($0, folder) }
        startJob(copy ? L("ctx.copy", "Copy") : L("undo.move", "Move"), status: copy ? statusCopying : statusMoving,
                 reading: sources, creating: []) { progress in
            var result = FileJobResult()
            for url in sources {
                result.attempt(url) { try FileOps.transfer(url, into: folder, copy: copy, progress: progress) }
            }
            return result
        }
    }
}

private extension Array {
    func partitioned(_ matches: (Element) -> Bool) -> (matching: [Element], rest: [Element]) {
        (filter(matches), filter { !matches($0) })
    }
}
