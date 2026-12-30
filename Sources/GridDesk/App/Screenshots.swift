#if DEBUG
import AppKit
import GridDeskCore

/// Takes the pictures for the README: `GRIDDESK_DEMO_DIR=<folder> GridDesk --screenshots <output folder> <file to convert> <silent sound file>`.
///
/// The real app runs with the sample folder as its desktop, and only its own windows are captured, as macOS draws
/// them. Nothing else on the screen can get into a picture. The sample desktop, the panel and the menu appear only
/// while nobody is using the Mac and disappear with the first touch. See scripts/screenshots.sh.
@MainActor
enum Screenshots {
    private typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
    private static let output = URL(fileURLWithPath: CommandLine.arguments[2])
    private static var backdrop: NSWindow!
    private static var desktop: NSWindow!
    /// Seconds without any input before something may show up on the screen.
    private static let away = 60.0

    static func start(_ controller: AppController) {
        Task { @MainActor in
            await run(controller)
            NSApp.terminate(nil)
        }
    }

    private static func run(_ controller: AppController) async {
        let screen = NSScreen.screens[0]
        backdrop = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
        backdrop.contentView = Wallpaper(frame: NSRect(origin: .zero, size: screen.frame.size))
        guard let window = controller.demoWindow else { return }
        desktop = window
        // Also when an app is full screen.
        for window in [backdrop!, desktop!] { window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary] }
        lookActive()
        MacSecurity.shared.showSample()
        setlinebuf(stdout)

        // Graphs need something to show: real measurements for two minutes and a real speed test.
        let preparation = ProcessInfo.processInfo.environment["PREPARATION"].flatMap(Double.init) ?? 120
        SystemMonitor.shared.isWatched = true
        await pause(preparation)
        await ourTurn()
        if preparation > 0 {
            await userIsAway(for: 25)
            NetworkMonitor.shared.isWatched = true
            await pause(8)
            NetworkMonitor.shared.testSpeed()
            while NetworkMonitor.shared.speedTest == .running { await pause(1) }
            await pause(4)
            NetworkMonitor.shared.isWatched = false // as when the panel is closed
        }
        await userIsAway(for: away)
        RunLoop.main.add(Timer(timeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { if idle < 1 { hideDesktop() } } }, forMode: .common)
        // The list of apps with sound needs one that makes some.
        let player = await startPlayer()
        defer { player?.forceTerminate() }

        NSApp.appearance = NSAppearance(named: .aqua)
        // The menu first: it doesn't open right after a panel.
        await showDesktop()
        await contextMenu(controller)
        controller.demoView?.select(names: [])

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: nil)
        await pause(1)
        for tab in PanelTab.allCases {
            await showDesktop()
            UserDefaults.standard.set(tab.rawValue, forKey: "panelTab")
            if tab == .awake { KeepAwake.shared.start(minutes: 120) }
            await showPanel(controller, tab, under: item.button!)
            if tab == .awake { KeepAwake.shared.stop() }
        }
    }

    /// Both languages prepare at the same time, but only one may show something.
    private static func ourTurn() async {
        let lock = open(output.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lock").path, O_CREAT | O_RDWR, 0o644)
        while flock(lock, LOCK_EX | LOCK_NB) != 0 { await pause(1) }
    }

    /// QuickTime Player, hidden, with a file of silence. Not if it is open already: it may hold someone's work.
    private static func startPlayer() async -> NSRunningApplication? {
        let id = "com.apple.QuickTimePlayerX"
        guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let options = NSWorkspace.OpenConfiguration()
        (options.activates, options.hides, options.addsToRecentItems) = (false, true, false)
        options.arguments = ["-MGPlayMovieOnOpen", "YES", "-ApplePersistenceIgnoreState", "YES"]
        let player = try? await NSWorkspace.shared.open([URL(fileURLWithPath: CommandLine.arguments[4])], withApplicationAt: app, configuration: options)
        await pause(3)
        return player
    }

    private static func showDesktop() async {
        await userIsAway(for: away)
        guard !desktop.isVisible else { return }
        backdrop.orderFrontRegardless()
        desktop.orderFrontRegardless()
        await pause(1)
    }

    private static func hideDesktop() {
        desktop.orderOut(nil)
        backdrop.orderOut(nil)
    }

    private static func showPanel(_ controller: AppController, _ tab: PanelTab, under button: NSStatusBarButton) async {
        for _ in 1...3 {
            let panel = PanelController(actions: controller)
            panel.toggle(under: button)
            await pause(tab == .network ? 3 : 1.2)
            // The very first one closes again at once.
            guard let window = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }) else { continue }
            save(tab.rawValue)
            print(tab.rawValue, "at", window.frame)
            panel.toggle(under: button)
            return await pause(0.3)
        }
    }

    /// Seconds since anybody touched keyboard, mouse or trackpad.
    private static var idle: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }

    private static func userIsAway(for seconds: Double) async {
        while idle < seconds { await pause(1) }
    }

    /// macOS makes an app active when its icon is clicked, not when it opens a panel on its own. Without this, all
    /// switches would be gray.
    private static func lookActive() {
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        for name in ["hasKeyAppearance", "hasMainAppearance", "_hasKeyAppearance", "_hasMainAppearance", "_hasActiveAppearance"] {
            guard let method = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(name)) else { continue }
            method_setImplementation(method, imp_implementationWithBlock(yes))
        }
    }

    /// Opens the menu of a file as a right-click does, moves to Convert To with the arrow keys and closes it again.
    private static func contextMenu(_ controller: AppController) async {
        guard let view = controller.demoView, let (menu, point) = view.demoMenu(for: CommandLine.arguments[3]) else { return print("no menu") }
        let title = L("ctx.convert", "Convert To")
        let position = menu.items.filter { !$0.isSeparatorItem && $0.isEnabled }.firstIndex { $0.title == title } ?? 0
        print("menu:", menu.items.map(\.title), position)
        func key(_ code: UInt16, _ character: Int) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let text = String(UnicodeScalar(character)!)
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.function, .numericPad], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) { NSApp.postEvent(event, atStart: false) }
            }
        }
        func later(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
            RunLoop.main.add(Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated(body) }, forMode: .common)
        }
        for i in 0...position { later(0.5 + Double(i) * 0.06, { key(125, NSDownArrowFunctionKey) }) }
        later(1.8) { key(124, NSRightArrowFunctionKey) }
        later(2.6) { save("menu") }
        later(3.0) { menu.cancelTracking() }
        NSApp.activate(ignoringOtherApps: true)
        menu.popUp(positioning: nil, at: NSPoint(x: point.x, y: NSScreen.screens[0].frame.height - point.y), in: nil)
        await pause(0.4)
    }

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    // MARK: - Windows

    /// Saves everything this app shows, front to back, except the menu bar icon.
    private static func save(_ name: String) {
        guard desktop.isVisible else { return print("somebody is back:", name) }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let mine = list.filter { info in
            let height = (info[kCGWindowBounds as String] as? [String: Any])?["Height"] as? Double ?? 0
            return info[kCGWindowOwnerPID as String] as? pid_t == getpid() && height > 45
        }
        // macOS lets every app capture its own windows. Swift no longer offers the function by name.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return print("no capture function") }
        var ids = mine.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        let area = CGRect(origin: .zero, size: NSScreen.screens[0].frame.size)
        guard let image = unsafeBitCast(symbol, to: Capture.self)(area, CFArrayCreate(nil, &ids, ids.count, nil)!, CGWindowImageOption.bestResolution.rawValue)?.takeRetainedValue() else { return print("no picture:", name) }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent(name + ".png"))
        print(name, image.width, image.height, "windows", ids.count)
    }

    private final class Wallpaper: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.16, blue: 0.32, alpha: 1), NSColor(calibratedRed: 0.30, green: 0.22, blue: 0.48, alpha: 1),
                                NSColor(calibratedRed: 0.75, green: 0.42, blue: 0.45, alpha: 1)])?.draw(in: bounds, angle: -60)
        }
    }
}
#endif
