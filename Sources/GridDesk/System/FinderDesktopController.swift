import AppKit

/// Hides / restores Finder's own desktop icons (`com.apple.finder CreateDesktop`) and reads their positions.
enum FinderDesktopController {
    private static let finderDomain = "com.apple.finder"
    private static let createDesktopKey = "CreateDesktop"

    /// Guards `startWatchdog()` so the watchdog is spawned once per run.
    private static let watchdogLock = NSLock()
    nonisolated(unsafe) private static var watchdogStarted = false

    // MARK: - State

    /// `true` when `com.apple.finder CreateDesktop` is set to false / 0.
    static var finderIconsHidden: Bool {
        let domain = finderDomain as CFString
        CFPreferencesAppSynchronize(domain)
        guard let value = CFPreferencesCopyAppValue(createDesktopKey as CFString, domain) else { return false }
        return isFalseValue(value)
    }

    /// Interprets a preference value the way Finder does: false / 0 / "0" / "false" / "no" mean "no desktop".
    private static func isFalseValue(_ value: CFPropertyList) -> Bool {
        if let number = value as? NSNumber { return !number.boolValue }
        if let string = value as? String {
            switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "0", "false", "no": return true
            default: return false
            }
        }
        return false
    }

    // MARK: - Hide / restore

    /// Turns Finder's desktop icons off and relaunches Finder. Does nothing if they are already hidden.
    static func hideFinderIcons() {
        guard !finderIconsHidden else { return }
        run("/usr/bin/defaults", ["write", finderDomain, createDesktopKey, "-bool", "false"])
        relaunchFinder()
    }

    /// Turns Finder's desktop icons back on and relaunches Finder. Does nothing if they are not hidden.
    /// - Parameter relaunch: false when the user is logging out: Finder is about to quit anyway.
    static func restoreFinderIcons(relaunch: Bool = true) {
        guard finderIconsHidden else { return }
        let status = run("/usr/bin/defaults", ["delete", finderDomain, createDesktopKey])
        if status != 0 || finderIconsHidden {
            run("/usr/bin/defaults", ["write", finderDomain, createDesktopKey, "-bool", "true"])
        }
        if relaunch { relaunchFinder() }
    }

    private static func relaunchFinder() {
        // Make sure our own cached view of the domain is current before Finder rereads it.
        CFPreferencesAppSynchronize(finderDomain as CFString)
        run("/usr/bin/killall", ["Finder"])
    }

    /// Runs a tool synchronously; returns its exit status (-1 if it could not be launched).
    @discardableResult
    private static func run(_ path: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            NSLog("GridDesk: failed to run %@: %@", path, error.localizedDescription)
            return -1
        }
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            NSLog("GridDesk: %@ %@ exited with status %d", path, arguments.joined(separator: " "), process.terminationStatus)
        }
        return process.terminationStatus
    }

    // MARK: - Watchdog

    /// Starts a `Watchdog` that waits for this process to disappear — including `kill -9` and crashes — and then restores
    /// Finder's desktop icons if `CreateDesktop` is still false. Runs at most once per app run.
    static func startWatchdog() {
        watchdogLock.lock()
        defer { watchdogLock.unlock() }
        guard !watchdogStarted else { return }

        let processName = shellQuote(ProcessInfo.processInfo.processName)
        // If another GridDesk instance is running by the time we die (quick relaunch), it owns the desktop and
        // has its own watchdog, so leave the setting alone.
        let script = """
        read -r _
        /bin/sleep 2
        if /usr/bin/pgrep -U \(getuid()) -x \(processName) >/dev/null 2>&1; then exit 0; fi
        v=$(/usr/bin/defaults read \(finderDomain) \(createDesktopKey) 2>/dev/null)
        case "$v" in
          0|false|FALSE|False|no|NO|No)
            /usr/bin/defaults delete \(finderDomain) \(createDesktopKey) >/dev/null 2>&1 || /usr/bin/defaults write \(finderDomain) \(createDesktopKey) -bool true
            /usr/bin/killall Finder >/dev/null 2>&1
            ;;
        esac
        exit 0
        """

        watchdogStarted = Watchdog.spawn(script) != nil // the handle stays open until this process ends
    }

    private static func shellQuote(_ string: String) -> String {
        "'" + string.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - Icon positions

    /// Names and positions of Finder's desktop icons, keyed by file name, in Finder coordinates (top-left origin of
    /// the main screen, points; the point is the icon's center). Must be called while Finder's icons are visible.
    /// Returns `nil` on any error (e.g. Automation permission for Finder denied).
    static func finderIconPositions() -> [String: CGPoint]? {
        let source = """
        tell application "Finder"
            set itemNames to name of every item of desktop
            set itemPositions to desktop position of every item of desktop
            return {itemNames, itemPositions}
        end tell
        """
        guard let script = NSAppleScript(source: source) else { return nil }
        var errorInfo: NSDictionary?
        let result = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            NSLog("GridDesk: reading Finder icon positions failed: %@", errorInfo)
            return nil
        }
        guard result.numberOfItems == 2,
              let namesDescriptor = result.atIndex(1),
              let positionsDescriptor = result.atIndex(2) else { return nil }

        let names = listItems(namesDescriptor).map { $0.stringValue }
        let positions = listItems(positionsDescriptor).map(point(from:))
        guard names.count == positions.count else { return nil }

        var map: [String: CGPoint] = [:]
        for (name, position) in zip(names, positions) {
            guard let name, let position else { continue }
            map[name] = position
        }
        return map
    }

    /// Elements of an AppleScript list descriptor (1-based), or the descriptor itself if it is not a list.
    private static func listItems(_ descriptor: NSAppleEventDescriptor) -> [NSAppleEventDescriptor] {
        guard descriptor.descriptorType == typeAEList else { return [descriptor] }
        let count = descriptor.numberOfItems
        guard count > 0 else { return [] }
        return (1...count).compactMap { descriptor.atIndex($0) }
    }

    /// `{x, y}` list (or a QuickDraw point record) to `CGPoint`.
    private static func point(from descriptor: NSAppleEventDescriptor) -> CGPoint? {
        if descriptor.descriptorType == typeAEList, descriptor.numberOfItems >= 2,
           let x = descriptor.atIndex(1), let y = descriptor.atIndex(2) {
            return CGPoint(x: CGFloat(number(x)), y: CGFloat(number(y)))
        }
        if let list = descriptor.coerce(toDescriptorType: typeAEList), list.numberOfItems >= 2,
           let x = list.atIndex(1), let y = list.atIndex(2) {
            return CGPoint(x: CGFloat(number(x)), y: CGFloat(number(y)))
        }
        return nil
    }

    private static func number(_ descriptor: NSAppleEventDescriptor) -> Double {
        if let real = descriptor.coerce(toDescriptorType: typeIEEE64BitFloatingPoint) {
            return real.doubleValue
        }
        return Double(descriptor.int32Value)
    }
}
