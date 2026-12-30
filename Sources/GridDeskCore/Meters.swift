import Foundation

/// Rules and arithmetic behind the panel, kept apart from the system calls so they can be tested.
public enum KeepAwakeRules {
    /// The next time the clock shows `hour:minute`, today or tomorrow.
    public static func nextOccurrence(hour: Int, minute: Int, after now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime) ?? now
    }

    /// Whether to let the Mac sleep again to save what is left in the battery.
    public static func batteryTooLow(percent: Int?, onBattery: Bool, floor: Int) -> Bool {
        guard onBattery, let percent else { return false }
        return percent <= floor
    }

    /// "2:05:09", "4:09", for the time left.
    public static func countdown(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// `SleepDisabled 1` in the output of `pmset -g`.
    public static func sleepIsDisabled(pmset output: String) -> Bool {
        output.split(separator: "\n").contains { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            return words.count >= 2 && words[0] == "SleepDisabled" && words[1] == "1"
        }
    }
}

/// The last values of something that changes, oldest first.
public struct History: Equatable, Sendable {
    public private(set) var values: [Double] = []
    public let capacity: Int
    public init(capacity: Int = 60) { self.capacity = capacity }
    public mutating func add(_ value: Double) {
        values.append(value.isFinite ? value : 0)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
}

public enum Meters {
    /// Share of time a processor worked between two readings of its tick counters. The counters are 32 bits wide
    /// and start over, so the differences are taken modulo 2³².
    public static func cpuLoad(from old: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32),
                               to new: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)) -> Double {
        let busy = Double(new.user &- old.user) + Double(new.system &- old.system) + Double(new.nice &- old.nice)
        let total = busy + Double(new.idle &- old.idle)
        return total > 0 ? busy / total : 0
    }

    /// Bytes per second between two counters; 0 when the counter went back (the interface was reset).
    public static func rate(from old: UInt64, to new: UInt64, seconds: TimeInterval) -> Double {
        seconds > 0 && new >= old ? Double(new - old) / seconds : 0
    }

    /// "980 B/s", "60 KB/s", "2,4 MB/s", "22 MB/s"
    public static func speed(_ bytesPerSecond: Double, locale: Locale = .current) -> String { amount(bytesPerSecond, locale: locale) + "/s" }

    /// "42 MB", decimal units like Finder.
    public static func amount(_ bytes: Double, locale: Locale = .current) -> String {
        var value = max(0, bytes), unit = 0
        let units = ["B", "KB", "MB", "GB", "TB"]
        while value >= 999.5, unit < units.count - 1 { value /= 1000; unit += 1 }
        return String(format: unit >= 2 && value < 9.95 ? "%.1f" : "%.0f", locale: locale, value) + " " + units[unit]
    }

    /// The app a program belongs to: the outermost bundle in its path, so that every helper of Chrome counts as Chrome.
    public static func appPath(ofExecutable path: String) -> String? {
        var result = ""
        for part in path.split(separator: "/") {
            result += "/" + part
            if part.hasSuffix(".app") { return result }
        }
        return nil
    }

    /// Adds up the values of one app's processes, biggest first.
    public static func ranked(_ loads: [(path: String, value: Double)], limit: Int) -> [(path: String, value: Double)] {
        var sums: [String: Double] = [:]
        for load in loads where load.value > 0 {
            let app = appPath(ofExecutable: load.path) ?? load.path
            sums[app, default: 0] += load.value
        }
        // In small steps: older compilers give up on one long expression.
        let apps: [(path: String, value: Double)] = sums.map { (path: $0.key, value: $0.value) }
        let sorted = apps.sorted { (a: (path: String, value: Double), b: (path: String, value: Double)) -> Bool in
            if a.value != b.value { return a.value > b.value }
            return a.path < b.path
        }
        return Array(sorted.prefix(limit))
    }

    /// The last block of `nettop -L 2 -d` (the first holds totals since the start): process id → bytes in and out.
    public static func nettopDeltas(_ csv: String) -> [Int32: (received: Double, sent: Double)] {
        var result: [Int32: (received: Double, sent: Double)] = [:]
        for line in csv.split(separator: "\n") {
            if line.contains("bytes_in") { result = [:]; continue } // a header starts every block
            // "Google Chrome H.1234,5678,910,"
            var fields = line.split(separator: ",").map(String.init)
            guard fields.count >= 3, let sent = Double(fields.removeLast()), let received = Double(fields.removeLast()) else { continue }
            let name = fields.joined(separator: ",")
            guard let dot = name.lastIndex(of: "."), let pid = Int32(name[name.index(after: dot)...]) else { continue }
            result[pid] = (received, sent)
        }
        return result
    }
}
