import XCTest
@testable import GridDeskCore

final class TextFlowTests: XCTestCase {
    private func joined(_ text: String) -> String {
        let result = NSMutableString(string: text)
        for (range, replacement) in TextFlow.softBreaks(in: text).reversed() { result.replaceCharacters(in: range, with: replacement) }
        return result as String
    }

    func testParagraphIsJoinedAndHeadingsStay() {
        XCTAssertEqual(joined("""
        Giriş
        Bu cümle sayfanın sonuna gelince bölünmüş ve alt satır-
        dan devam ediyor, çünkü sayfa genişliği bu kadar uzun
        satırlara izin veriyor.
        Yeni paragraf burada başlar.
        """), """
        Giriş
        Bu cümle sayfanın sonuna gelince bölünmüş ve alt satırdan devam ediyor, çünkü sayfa genişliği bu kadar uzun satırlara izin veriyor.
        Yeni paragraf burada başlar.
        """)
    }

    func testListsAndShortLinesStay() {
        let list = "Alınacak malzemelerin tam listesi aşağıda verilmiştir\n• birinci malzeme uzunca bir açıklama ile birlikte gelir\n• ikinci\n1. üçüncü"
        XCTAssertEqual(joined(list), list)
        XCTAssertEqual(joined("Ad\nSoyad\nTarih"), "Ad\nSoyad\nTarih")
        XCTAssertEqual(joined(""), "")
    }

    func testLinesThatAreWholeSentencesStay() {
        let lines = (1...9).map { "Satır \($0): Pijamalı hasta yağız şoföre çabucak güvendi." }.joined(separator: "\n")
        XCTAssertEqual(joined(lines), lines)
    }
}
