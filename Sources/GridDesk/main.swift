import AppKit

// Only one GridDesk at a time.
let bundleID = Bundle.main.bundleIdentifier ?? "io.github.muratbulusx.GridDesk"
let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
if !others.isEmpty && Bundle.main.bundleIdentifier != nil && ProcessInfo.processInfo.environment["GRIDDESK_DEMO_DIR"] == nil {
    others.first?.activate()
    exit(0)
}

let app = NSApplication.shared
// NSApplication.delegate is weak; keep the controller alive for the whole run.
let controller = MainActor.assumeIsolated { AppController() }
app.delegate = controller
app.run()
