import Foundation

/// Runs a command as administrator. macOS shows its own password window; GridDesk never sees the password.
enum Administrator {
    enum Outcome { case done, cancelled, failed }

    static func run(_ shell: String, prompt: String) -> Outcome {
        let script = "on run argv\ndo shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges\nend run"
        guard let (status, output) = try? Tool.run("/usr/bin/osascript", ["-e", script, shell, prompt]) else { return .failed }
        if status == 0 { return .done }
        return output.contains("(-128)") ? .cancelled : .failed
    }
}
