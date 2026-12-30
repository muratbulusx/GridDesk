import XCTest
@testable import GridDeskCore

final class MetersTests: XCTestCase {
    func testNextOccurrenceIsTodayOrTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 16, minute: 45))!
        func parts(_ d: Date) -> [Int] { let c = calendar.dateComponents([.month, .day, .hour, .minute], from: d); return [c.month!, c.day!, c.hour!, c.minute!] }
        XCTAssertEqual(parts(KeepAwakeRules.nextOccurrence(hour: 23, minute: 30, after: now, calendar: calendar)), [12, 30, 23, 30])
        XCTAssertEqual(parts(KeepAwakeRules.nextOccurrence(hour: 8, minute: 0, after: now, calendar: calendar)), [12, 31, 8, 0])
        XCTAssertEqual(parts(KeepAwakeRules.nextOccurrence(hour: 16, minute: 45, after: now, calendar: calendar)), [12, 31, 16, 45])
    }

    func testBatteryRule() {
        XCTAssertTrue(KeepAwakeRules.batteryTooLow(percent: 10, onBattery: true, floor: 10))
        XCTAssertFalse(KeepAwakeRules.batteryTooLow(percent: 11, onBattery: true, floor: 10))
        XCTAssertFalse(KeepAwakeRules.batteryTooLow(percent: 3, onBattery: false, floor: 10))
        XCTAssertFalse(KeepAwakeRules.batteryTooLow(percent: nil, onBattery: true, floor: 10)) // no battery
    }

    func testCountdownAndPmset() {
        XCTAssertEqual(KeepAwakeRules.countdown(7509), "2:05:09")
        XCTAssertEqual(KeepAwakeRules.countdown(249), "4:09")
        XCTAssertEqual(KeepAwakeRules.countdown(-5), "0:00")
        XCTAssertTrue(KeepAwakeRules.sleepIsDisabled(pmset: "System-wide power settings:\n SleepDisabled\t\t1\n sleep 1"))
        XCTAssertFalse(KeepAwakeRules.sleepIsDisabled(pmset: " SleepDisabled\t\t0\n sleep 1"))
    }

    func testCPULoadSurvivesCounterOverflow() {
        XCTAssertEqual(Meters.cpuLoad(from: (0, 0, 0, 0), to: (20, 5, 75, 0)), 0.25)
        XCTAssertEqual(Meters.cpuLoad(from: (.max - 9, 0, .max - 9, 0), to: (10, 0, 10, 0)), 0.5)
        XCTAssertEqual(Meters.cpuLoad(from: (1, 1, 1, 1), to: (1, 1, 1, 1)), 0)
    }

    func testSpeeds() {
        let tr = Locale(identifier: "tr_TR")
        XCTAssertEqual(Meters.speed(22_000_000, locale: tr), "22 MB/s")
        XCTAssertEqual(Meters.speed(2_440_000, locale: tr), "2,4 MB/s")
        XCTAssertEqual(Meters.speed(60_200, locale: tr), "60 KB/s")
        XCTAssertEqual(Meters.speed(999_800, locale: tr), "1,0 MB/s")
        XCTAssertEqual(Meters.speed(0, locale: tr), "0 B/s")
        XCTAssertEqual(Meters.rate(from: 1000, to: 3000, seconds: 2), 1000)
        XCTAssertEqual(Meters.rate(from: 3000, to: 1000, seconds: 2), 0)
    }

    func testHelpersCountAsTheirApp() {
        let chrome = "/Applications/Google Chrome.app"
        let ranked = Meters.ranked([
            (chrome + "/Contents/MacOS/Google Chrome", 5), ("/usr/sbin/coreaudiod", 7), ("/bin/idle", 0),
            (chrome + "/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper", 4),
        ], limit: 5)
        XCTAssertEqual(ranked.map(\.path), [chrome, "/usr/sbin/coreaudiod"])
        XCTAssertEqual(ranked.map(\.value), [9, 7])
    }

    func testNettopUsesTheSecondBlock() {
        let csv = ",bytes_in,bytes_out,\nChrome H.12,9000,100,\na.b.77,5,5,\n,bytes_in,bytes_out,\nChrome H.12,250,10,\na.b.77,0,3,\n"
        let result = Meters.nettopDeltas(csv)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[12]?.received, 250)
        XCTAssertEqual(result[77]?.sent, 3)
    }

    func testHistoryKeepsTheNewest() {
        var history = History(capacity: 3)
        for v in [1, 2, .nan, 4] { history.add(v) }
        XCTAssertEqual(history.values, [2, 0, 4])
    }
}
