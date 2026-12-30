import Foundation

/// Reads what macOS's own tools say about its protections. Every value is nil if the answer can't be understood:
/// showing "off" for something that is on would be worse than showing nothing.
public enum SecurityReport {
    /// `socketfilterfw --getglobalstate`: 0 is off, 1 is on, 2 blocks everything.
    public static func firewallIsOn(_ output: String) -> Bool? {
        guard let state = output.firstMatch(of: #/State = (\d)/#) else { return nil }
        return state.1 != "0"
    }

    /// `socketfilterfw --getstealthmode`
    public static func stealthIsOn(_ output: String) -> Bool? { word(in: output, after: "stealth mode is ", on: "on", off: "off") }

    /// `spctl --status`
    public static func gatekeeperIsOn(_ output: String) -> Bool? { word(in: output, after: "assessments ", on: "enabled", off: "disabled") }

    /// `csrutil status`. A partly switched off protection says "unknown (Custom Configuration)".
    public static func integrityProtectionIsOn(_ output: String) -> Bool? {
        word(in: output, after: "System Integrity Protection status: ", on: "enabled", off: "disabled")
    }

    /// `fdesetup status`
    public static func diskEncryptionIsOn(_ output: String) -> Bool? { word(in: output, after: "FileVault is ", on: "On", off: "Off") }

    /// `xprotect version`: "Version: 5380 Installed: 2026-12-19 13:35:08 +0000"
    public static func malwareListDate(_ output: String) -> Date? {
        guard let match = output.firstMatch(of: #/Installed: (\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} [+-]\d{4})/#) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return format.date(from: String(match.1))
    }

    private static func word(in output: String, after start: String, on: String, off: String) -> Bool? {
        guard let range = output.range(of: start) else { return nil }
        let word = output[range.upperBound...].prefix { $0.isLetter }
        return word == on ? true : word == off ? false : nil
    }
}
