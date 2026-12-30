import AppKit
import GridDeskCore

// "GridDesk --convert pdf Rapor.docx [more files]" converts next to the files, without the desktop.
if CommandLine.arguments.dropFirst().first == "--convert" { CommandLineConversion.run(Array(CommandLine.arguments.dropFirst(2))) }

// Only one GridDesk at a time.
let bundleID = Bundle.main.bundleIdentifier ?? "io.github.muratbulusx.GridDesk"
let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
if !others.isEmpty && ProcessInfo.processInfo.environment["GRIDDESK_DEMO_DIR"] == nil {
    others.first?.activate()
    exit(0)
}

let app = NSApplication.shared
// NSApplication.delegate is weak; keep the controller alive for the whole run.
let controller = MainActor.assumeIsolated { AppController() }
app.delegate = controller
app.run()
