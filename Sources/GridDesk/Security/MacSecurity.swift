import AppKit
import GridDeskCore
import Observation

/// The protections built into macOS: shows how they stand and switches the ones an app may switch.
@MainActor
@Observable
final class MacSecurity {
    static let shared = MacSecurity()

    /// nil = not known (yet).
    struct State: Equatable, Sendable {
        var firewall: Bool?
        var stealth: Bool?
        var screenSharing: Bool?
        var gatekeeper: Bool?
        var diskEncryption: Bool?
        var integrityProtection: Bool?
        var malwareListDate: Date?
    }

    enum Switch: Sendable { case firewall, stealth, screenSharing }

    /// Pages of System Settings, for what only macOS itself may change.
    enum Page: String {
        case sharing = "com.apple.Sharing-Settings.extension"
        case privacy = "com.apple.settings.PrivacySecurity.extension?Security"
        case diskEncryption = "com.apple.settings.PrivacySecurity.extension?FileVault"
    }

    private(set) var state = State()
    /// The switch that is waiting for the password window.
    private(set) var changing: Switch?
    /// What went wrong with the last change.
    private(set) var problem: String?

    private init() {}

    func refresh() {
        #if DEBUG
        if showsSample { return }
        #endif
        Task { state = await Self.read() }
    }

    #if DEBUG
    private var showsSample = false

    /// For the README: how a well protected Mac looks, instead of the settings of the Mac the pictures are taken on.
    func showSample() {
        showsSample = true
        state = State(firewall: true, stealth: true, screenSharing: false, gatekeeper: true, diskEncryption: true, integrityProtection: true, malwareListDate: Date())
    }
    #endif

    func set(_ item: Switch, on: Bool) {
        guard changing == nil else { return }
        problem = nil
        // Switched on by a command, Screen Sharing may show a picture that can't be controlled. macOS's own switch has no such limit.
        if item == .screenSharing, on { return open(.sharing) }
        changing = item
        let command = Self.command(item, on: on), prompt = Self.prompt(item, on: on)
        Task {
            let outcome = await Task.detached { Administrator.run(command, prompt: prompt) }.value
            // macOS may need a moment until its tools report the new state.
            for attempt in 0..<6 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(500)) }
                state = await Self.read()
                if outcome == .cancelled || isOn(item) == on { break }
            }
            changing = nil
            if outcome != .cancelled, isOn(item) != on { problem = L("security.failed", "macOS didn't accept the change. Try it in System Settings.") }
        }
    }

    func isOn(_ item: Switch) -> Bool? {
        switch item {
        case .firewall: return state.firewall
        case .stealth: return state.stealth
        case .screenSharing: return state.screenSharing
        }
    }

    func open(_ page: Page) {
        if let url = URL(string: "x-apple.systempreferences:" + page.rawValue) { NSWorkspace.shared.open(url) }
    }

    // MARK: - macOS's tools

    private nonisolated static let firewallTool = "/usr/libexec/ApplicationFirewall/socketfilterfw"
    private nonisolated static let screenSharingService = "system/com.apple.screensharing"

    private nonisolated static func command(_ item: Switch, on: Bool) -> String {
        switch item {
        case .firewall: return "\(firewallTool) --setglobalstate \(on ? "on" : "off")"
        case .stealth: return "\(firewallTool) --setstealthmode \(on ? "on" : "off")"
        // "disable" keeps it off after a restart, "bootout" stops it now.
        case .screenSharing: return "/bin/launchctl disable \(screenSharingService) && /bin/launchctl bootout \(screenSharingService)"
        }
    }

    private static func prompt(_ item: Switch, on: Bool) -> String {
        switch item {
        case .firewall: return on ? L("security.ask.firewallOn", "GridDesk wants to turn the firewall on.") : L("security.ask.firewallOff", "GridDesk wants to turn the firewall off.")
        case .stealth: return on ? L("security.ask.stealthOn", "GridDesk wants to turn stealth mode on.") : L("security.ask.stealthOff", "GridDesk wants to turn stealth mode off.")
        case .screenSharing: return L("security.ask.sharingOff", "GridDesk wants to turn Screen Sharing off.")
        }
    }

    private nonisolated static func read() async -> State {
        await Task.detached {
            func answer(_ tool: String, _ arguments: String...) -> String { Sampler.output(tool, arguments) ?? "" }
            var state = State()
            state.firewall = SecurityReport.firewallIsOn(answer(firewallTool, "--getglobalstate"))
            state.stealth = SecurityReport.stealthIsOn(answer(firewallTool, "--getstealthmode"))
            // The service is only loaded while Screen Sharing (or Remote Management, which includes it) is on.
            if let (status, _) = try? Tool.run("/bin/launchctl", ["print", screenSharingService]) { state.screenSharing = status == 0 }
            state.gatekeeper = SecurityReport.gatekeeperIsOn(answer("/usr/sbin/spctl", "--status"))
            state.diskEncryption = SecurityReport.diskEncryptionIsOn(answer("/usr/bin/fdesetup", "status"))
            state.integrityProtection = SecurityReport.integrityProtectionIsOn(answer("/usr/bin/csrutil", "status"))
            state.malwareListDate = SecurityReport.malwareListDate(answer("/usr/bin/xprotect", "version"))
            return state
        }.value
    }
}
