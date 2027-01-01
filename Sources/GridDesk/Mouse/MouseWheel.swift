import AppKit
import GridDeskCore
import Observation

/// Lets the wheel of a mouse scroll like in Windows while the trackpad stays as it is. See `WheelDirection`.
@MainActor
@Observable
final class MouseWheel {
    static let shared = MouseWheel()

    var scrollsLikeWindows = UserDefaults.standard.bool(forKey: "wheelLikeWindows") {
        didSet {
            UserDefaults.standard.set(scrollsLikeWindows, forKey: "wheelLikeWindows")
            if scrollsLikeWindows && !ControlPermission.isGiven { ControlPermission.ask() }
            refresh()
        }
    }

    /// Switched on, but macOS doesn't let GridDesk change the events yet.
    private(set) var needsPermission = false

    /// With natural scrolling switched off in System Settings, the wheel already turns like in Windows.
    var isNaturalScrollingOn: Bool { WheelTap.naturalScrolling }

    @ObservationIgnored private var tap: WheelTap?
    @ObservationIgnored private var timer: Timer?

    private init() { refresh() }

    /// Starts or stops as needed. macOS doesn't say when the permission is given or taken away, so this looks every
    /// two seconds for as long as the switch is on.
    func refresh() {
        let isAllowed = scrollsLikeWindows && ControlPermission.isGiven
        if !isAllowed {
            tap?.stop()
            tap = nil
        } else if tap == nil {
            tap = WheelTap()
        } else {
            tap?.keepRunning()
        }
        let isMissing = scrollsLikeWindows && tap == nil
        if needsPermission != isMissing { needsPermission = isMissing }

        if !scrollsLikeWindows {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
            timer?.tolerance = 1
        }
    }

    var permissionHint: String {
        ControlPermission.isForSingleAppsToo
            ? L("wheel.permission.override", "macOS wants a permission for this. In System Settings, click + below the list, add GridDesk and choose Override System Protections; Choose Apps isn't enough. GridDesk only receives scrolling with it.")
            : L("wheel.permission", "To turn the wheel around, macOS wants you to allow GridDesk under Accessibility.")
    }

    func openSettings() {
        ControlPermission.ask() // puts GridDesk under Recently Requested in the + menu
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }

    var diagnostics: String { "on \(scrollsLikeWindows), running \(tap?.isRunning ?? false), allowed \(ControlPermission.isGiven), natural scrolling \(isNaturalScrollingOn)" }
}

/// The permission to change events on their way to the apps.
private enum ControlPermission {
    /// Since macOS 27.3 it can also be given for single apps. That isn't enough here: a tap then receives nothing.
    private static let forAllApps: [String: Any] = {
        guard let key = constant("kAXTrustedCheckOptionTargetBundleIdentifier"), let all = constant("kAXTrustedCheckTargetAllApplications") else { return [:] }
        return [key: all]
    }()

    /// Looked up by name, because older versions of macOS and Xcode don't have them.
    private static func constant(_ name: String) -> String? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { $0.load(as: CFString.self) as String }
    }

    static var isForSingleAppsToo: Bool { !forAllApps.isEmpty }
    static var isGiven: Bool { AXIsProcessTrustedWithOptions(forAllApps as CFDictionary) }

    /// macOS asks in a window of its own.
    static func ask() { _ = AXIsProcessTrustedWithOptions(forAllApps.merging(["AXTrustedCheckOptionPrompt": true]) { $1 } as CFDictionary) }
}

/// Sees every scroll event before the apps do. It has a thread of its own: while GridDesk is busy, all scrolling on the
/// Mac would have to wait otherwise.
private final class WheelTap {
    private let port: CFMachPort
    private var runLoop: CFRunLoop?

    /// Read for every event, because it can be changed in System Settings at any time; macOS keeps it in memory.
    static var naturalScrolling: Bool { UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true }

    /// nil without the permission.
    init?() {
        let correct: CGEventTapCallBack = { _, type, event, _ in
            if type == .scrollWheel { WheelDirection.correct(event, naturalScrolling: WheelTap.naturalScrolling) }
            return Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue, callback: correct, userInfo: nil),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return nil }
        self.port = port
        let isReady = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            self?.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            isReady.signal()
            CFRunLoopRun()
        }
        thread.name = "GridDesk mouse wheel"
        thread.qualityOfService = .userInteractive
        thread.start()
        isReady.wait()
    }

    var isRunning: Bool { CGEvent.tapIsEnabled(tap: port) }

    /// macOS switches a tap off when it once answers too slowly, for example right after waking up.
    func keepRunning() {
        if !isRunning { CGEvent.tapEnable(tap: port, enable: true) }
    }

    func stop() {
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let runLoop { CFRunLoopStop(runLoop) }
    }
}
