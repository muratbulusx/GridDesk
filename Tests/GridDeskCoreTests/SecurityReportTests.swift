import XCTest
@testable import GridDeskCore

final class SecurityReportTests: XCTestCase {
    func testFirewall() {
        XCTAssertEqual(SecurityReport.firewallIsOn("Firewall is disabled. (State = 0)\n"), false)
        XCTAssertEqual(SecurityReport.firewallIsOn("Firewall is enabled. (State = 1)\n"), true)
        XCTAssertEqual(SecurityReport.firewallIsOn("Firewall is blocking all non-essential incoming connections. (State = 2)\n"), true)
        XCTAssertNil(SecurityReport.firewallIsOn(""))
    }

    func testStealthMode() {
        XCTAssertEqual(SecurityReport.stealthIsOn("Firewall stealth mode is off\n"), false)
        XCTAssertEqual(SecurityReport.stealthIsOn("Firewall stealth mode is on\n"), true)
        XCTAssertNil(SecurityReport.stealthIsOn("Error"))
    }

    func testGatekeeper() {
        XCTAssertEqual(SecurityReport.gatekeeperIsOn("assessments enabled\n"), true)
        XCTAssertEqual(SecurityReport.gatekeeperIsOn("assessments disabled\n"), false)
        XCTAssertNil(SecurityReport.gatekeeperIsOn(""))
    }

    func testIntegrityProtection() {
        XCTAssertEqual(SecurityReport.integrityProtectionIsOn("System Integrity Protection status: enabled.\n"), true)
        XCTAssertEqual(SecurityReport.integrityProtectionIsOn("System Integrity Protection status: disabled.\n"), false)
        XCTAssertNil(SecurityReport.integrityProtectionIsOn("System Integrity Protection status: unknown (Custom Configuration).\n"))
    }

    func testDiskEncryption() {
        XCTAssertEqual(SecurityReport.diskEncryptionIsOn("FileVault is On.\n"), true)
        XCTAssertEqual(SecurityReport.diskEncryptionIsOn("FileVault is Off.\nEncryption in progress: Percent completed = 12\n"), false)
        XCTAssertNil(SecurityReport.diskEncryptionIsOn("Error: something else"))
    }

    func testMalwareListDate() {
        XCTAssertEqual(SecurityReport.malwareListDate("Version: 5380 Installed: 2026-12-19 13:35:08 +0000\n"), Date(timeIntervalSince1970: 1_797_687_308))
        XCTAssertNil(SecurityReport.malwareListDate("Version: 5380"))
    }
}
