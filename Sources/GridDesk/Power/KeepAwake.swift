import AppKit
import GridDeskCore
import IOKit.ps
import IOKit.pwr_mgt
import Observation

/// Keeps the Mac from falling asleep, for a while or until it is switched off; if wanted, also with the lid closed.
@MainActor
@Observable
final class KeepAwake {
    static let shared = KeepAwake()

    struct Session: Equatable {
        let started: Date
        /// nil = until it is switched off.
        let end: Date?
    }

    enum LidState: Equatable { case off, preparing, on }

    private(set) var session: Session?
    private(set) var lid = LidState.off
    /// Why the last session ended by itself, or what went wrong.
    private(set) var notice: String?

    var isOn: Bool { session != nil }

    /// Also keep the screen from turning off.
    var keepsDisplayOn = UserDefaults.standard.object(forKey: "awakeDisplay") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(keepsDisplayOn, forKey: "awakeDisplay")
            if isOn { holdAssertions() }
        }
    }

    /// Stay awake with the lid closed as well, whenever a session is running.
    var worksWithLidClosed = UserDefaults.standard.bool(forKey: "awakeLid") {
        didSet {
            UserDefaults.standard.set(worksWithLidClosed, forKey: "awakeLid")
            syncLid()
        }
    }

    /// Battery level at which a session ends by itself; the Mac would otherwise run until it is empty.
    var batteryFloor = UserDefaults.standard.object(forKey: "awakeBatteryFloor") as? Int ?? 15 {
        didSet { UserDefaults.standard.set(batteryFloor, forKey: "awakeBatteryFloor") }
    }

    private var assertions: [IOPMAssertionID] = []
    private var endTimer: Timer?
    private var batteryTimer: Timer?
    private var watchdog: Int32?
    private var lidWork: Task<Void, Never>?
    private static let ownsLidKey = "awakeOwnsLidSleep"

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    /// After a crash or a power cut the lid setting may still be the way a session left it.
    func recover() {
        guard UserDefaults.standard.bool(forKey: Self.ownsLidKey) else { return }
        Task.detached {
            let restored = LidSleep.set(blocked: false)
            await MainActor.run { if restored { UserDefaults.standard.set(false, forKey: Self.ownsLidKey) } }
        }
    }

    // MARK: - Sessions

    func start(minutes: Int?) { start(until: minutes.map { Date().addingTimeInterval(TimeInterval($0) * 60) }) }

    func start(until end: Date?) {
        notice = nil
        if batteryIsTooLow { return endedByBattery() }
        session = Session(started: Date(), end: end)
        guard holdAssertions() else {
            session = nil
            notice = L("awake.failed", "macOS refused to stay awake.")
            return
        }
        endTimer?.invalidate()
        endTimer = nil
        if let end {
            let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
            RunLoop.main.add(timer, forMode: .common)
            endTimer = timer
        }
        batteryTimer?.invalidate()
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        syncLid()
    }

    func stop() {
        notice = nil
        end()
    }

    private func end() {
        session = nil
        endTimer?.invalidate()
        batteryTimer?.invalidate()
        endTimer = nil
        batteryTimer = nil
        releaseAssertions()
        syncLid()
    }

    /// Ends the session when its time is over or the battery is low.
    private func check() {
        guard let session else { return }
        if let end = session.end, end <= Date() { self.end() } else if batteryIsTooLow { endedByBattery() }
    }

    private func endedByBattery() {
        end()
        notice = String(format: L("awake.battery", "Off, because the battery is down to %d%%."), batteryFloor)
    }

    /// The app is quitting: put everything back before the process ends.
    func shutDown() {
        guard isOn || watchdog != nil else { return }
        session = nil
        releaseAssertions()
        guard watchdog != nil else { return }
        if LidSleep.set(blocked: false) { giveUpLid() }
    }

    // MARK: - Idle sleep

    @discardableResult
    private func holdAssertions() -> Bool {
        let old = assertions
        assertions = []
        let types = [kIOPMAssertPreventUserIdleSystemSleep] + (keepsDisplayOn ? [kIOPMAssertPreventUserIdleDisplaySleep] : [])
        for type in types {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "GridDesk: Keep Awake" as CFString, &id) == kIOReturnSuccess {
                assertions.append(id)
            }
        }
        old.forEach { IOPMAssertionRelease($0) }
        return assertions.count == types.count
    }

    private func releaseAssertions() {
        assertions.forEach { IOPMAssertionRelease($0) }
        assertions = []
    }

    // MARK: - Closed lid

    /// Brings the lid setting in line with what is wanted now. One change at a time, in order: switching quickly
    /// on and off must not leave it the wrong way round.
    private func syncLid() {
        let previous = lidWork
        lidWork = Task {
            await previous?.value
            let wanted = isOn && worksWithLidClosed
            if wanted, lid == .off { await blockLidSleep() } else if !wanted, lid == .on { await restoreLidSleep() }
        }
    }

    private func blockLidSleep() async {
        lid = .preparing
        let result = await Task.detached { () -> LidSleep.Outcome in
            // Someone else, such as another tool, may have switched it off already. Then it isn't ours to restore.
            if LidSleep.isBlocked { return .alreadyBlocked }
            if LidSleep.set(blocked: true) { return .blocked }
            guard LidSleep.askForPermission() else { return .refused }
            return LidSleep.set(blocked: true) ? .blocked : .failed
        }.value
        switch result {
        case .blocked:
            UserDefaults.standard.set(true, forKey: Self.ownsLidKey)
            // Even if GridDesk is killed, a closed Mac in a bag must be able to sleep again.
            watchdog = Watchdog.spawn("if read -r _; then exit 0; fi\n/usr/bin/sudo -n \(LidSleep.command(blocked: false))")
            lid = .on
        case .alreadyBlocked: lid = .on
        case .refused, .failed:
            lid = .off
            worksWithLidClosed = false
            if result == .failed { notice = L("awake.lidFailed", "macOS didn't accept the closed-lid setting.") }
        }
    }

    private func restoreLidSleep() async {
        lid = .off
        guard UserDefaults.standard.bool(forKey: Self.ownsLidKey) else { return }
        if await Task.detached(operation: { LidSleep.set(blocked: false) }).value {
            giveUpLid()
            // macOS looks at the lid only when it moves. If it was closed before the time was over, sleep now.
            if LidSleep.isLidClosed { _ = Sampler.output("/usr/bin/pmset", ["sleepnow"]) }
        }
        else { notice = L("awake.lidStuck", "The Mac still doesn't sleep with the lid closed. Restart it to put this right.") }
    }

    private func giveUpLid() {
        UserDefaults.standard.set(false, forKey: Self.ownsLidKey)
        if let watchdog { Watchdog.dismiss(watchdog) }
        watchdog = nil
    }

    // MARK: - Battery

    private var batteryIsTooLow: Bool {
        let battery = Battery.read()
        return KeepAwakeRules.batteryTooLow(percent: battery?.percent, onBattery: battery?.isDraining ?? false, floor: batteryFloor)
    }
}

struct Battery: Equatable {
    let percent: Int
    let isDraining: Bool

    /// nil on Macs without a battery.
    static func read() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return Battery(percent: now * 100 / full, isDraining: d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue)
        }
        return nil
    }
}

/// `pmset disablesleep`, the only way to keep a Mac awake with its lid closed and no monitor attached. It needs
/// administrator rights, so the user grants exactly these two commands once; nothing else runs as administrator.
enum LidSleep {
    enum Outcome { case blocked, alreadyBlocked, refused, failed }

    static func command(blocked: Bool) -> String { "/usr/bin/pmset disablesleep \(blocked ? 1 : 0)" }

    /// Closed with no other screen connected. With one, the Mac may be in use although its lid is closed.
    static var isLidClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        guard IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool == true else { return false }
        var screens = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(screens.count), &screens, &count) == .success else { return false }
        return screens.prefix(Int(count)).allSatisfy { CGDisplayIsBuiltin($0) != 0 }
    }

    static var isBlocked: Bool { KeepAwakeRules.sleepIsDisabled(pmset: Sampler.output("/usr/bin/pmset", ["-g"]) ?? "") }

    /// Works without a password once permission was given. Checks that the setting really changed.
    static func set(blocked: Bool) -> Bool {
        let words = command(blocked: blocked).split(separator: " ").map(String.init)
        guard let (status, _) = try? Tool.run("/usr/bin/sudo", ["-n"] + words), status == 0 else { return false }
        return isBlocked == blocked
    }

    /// Shows macOS's password window and adds a rule for the two commands. `visudo` checks it before it is used:
    /// a broken file in that folder would lock everyone out of sudo.
    static func askForPermission() -> Bool {
        let rule = "#\(getuid()) ALL=(root) NOPASSWD: \(command(blocked: true)), \(command(blocked: false))"
        let shell = "f=$(/usr/bin/mktemp) && echo '\(rule)' > $f && /usr/sbin/visudo -cqf $f && /usr/bin/install -d -m 0755 -o root -g wheel /etc/sudoers.d"
            + " && /usr/bin/install -m 0440 -o root -g wheel $f /etc/sudoers.d/griddesk-lid; r=$?; /bin/rm -f $f; exit $r"
        let prompt = L("awake.permission", "GridDesk needs your permission once to keep the Mac awake with the lid closed.")
        let script = "on run argv\ndo shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges\nend run"
        return (try? Tool.run("/usr/bin/osascript", ["-e", script, shell, prompt]))?.status == 0
    }
}
