import XCTest
@testable import GridDeskCore

final class TablesTests: XCTestCase {
    private let turkish = Locale(identifier: "tr_TR"), english = Locale(identifier: "en_US")

    func testDelimiterIsFoundDespiteDecimalCommas() {
        XCTAssertEqual(DelimitedText.detectDelimiter("Ürün;Adet;Fiyat\nÇubuk;3;12,5\nŞişe;7;4,25\n"), ";")
        XCTAssertEqual(DelimitedText.detectDelimiter("name,qty,note\nbolt,3,\"a;b;c\"\n"), ",")
        XCTAssertEqual(DelimitedText.detectDelimiter("a\tb\n1\t2"), "\t")
        XCTAssertEqual(DelimitedText.detectDelimiter("tek sütun\nikinci"), ",")
    }

    func testParsingQuotesAndLineBreaks() {
        XCTAssertEqual(DelimitedText.parse("a,\"b \"\"x\"\", c\",\r\n\"iki\nsatır\",,3"),
                       [["a", "b \"x\", c", ""], ["iki\nsatır", "", "3"]])
        XCTAssertEqual(DelimitedText.parse("5\" boru;x\n"), [["5\" boru", "x"]])
        XCTAssertEqual(DelimitedText.parse(""), [])
    }

    func testWrittenCSVReadsBackTheSame() {
        let rows = [["Ağ", "say;1", "\"tırnak\""], ["", "çok\nsatır", "1,5"]]
        for delimiter: Character in [",", ";"] {
            let text = DelimitedText.decode(DelimitedText.csv(rows, delimiter: delimiter))
            XCTAssertEqual(DelimitedText.parse(text, delimiter: delimiter), rows)
        }
    }

    func testOldTurkishEncodings() {
        let text = "ığüşöçİĞÜŞÖÇ"
        for encoding in [String.Encoding.utf8, .utf16, .windowsCP1254] {
            XCTAssertEqual(DelimitedText.decode(text.data(using: encoding)!, locale: turkish), text)
        }
    }

    func testNumbersFollowTheLocaleAndCodesStayText() {
        XCTAssertEqual(Workbook.number("12,5", locale: turkish), 12.5)
        XCTAssertEqual(Workbook.number("1.234.567,25", locale: turkish), 1_234_567.25)
        XCTAssertEqual(Workbook.number("-3", locale: turkish), -3)
        XCTAssertEqual(Workbook.number("0,5", locale: turkish), 0.5)
        XCTAssertEqual(Workbook.number("12.5", locale: english), 12.5)
        XCTAssertEqual(Workbook.number("1,234", locale: english), 1234)
        for text in ["05321234567", "12.5", "1.2.3", "30.12.2026", "TR12", "", "-", "1234567890123456", "1,2,3", "٣"] {
            XCTAssertNil(Workbook.number(text, locale: turkish), text)
        }
    }

    func testColumnNames() {
        XCTAssertEqual([0, 25, 26, 51, 52, 701, 702].map(Workbook.column), ["A", "Z", "AA", "AZ", "BA", "ZZ", "AAA"])
    }

    func testWorkbookIsAValidPackage() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("griddesk-test-\(UUID().uuidString).xlsx")
        defer { try? FileManager.default.removeItem(at: file) }
        try Workbook.write([["Ürün & <Fiyat>", "007"], ["Şişe", "4,25"]], sheetName: "a/b:çok", to: file, locale: turkish)
        func part(_ name: String) throws -> String {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            p.arguments = ["-p", file.path, name]
            p.standardOutput = pipe
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            _ = try XMLDocument(data: data)
            return String(decoding: data, as: UTF8.self)
        }
        let sheet = try part("xl/worksheets/sheet1.xml")
        XCTAssertTrue(sheet.contains("Ürün &amp; &lt;Fiyat&gt;"))
        XCTAssertTrue(sheet.contains(">007<"))
        XCTAssertTrue(sheet.contains("<c r=\"B2\"><v>4.25</v></c>"))
        XCTAssertTrue(try part("xl/workbook.xml").contains("a b çok"))
        for name in ["\\[Content_Types\\].xml", "_rels/.rels", "xl/_rels/workbook.xml.rels"] { _ = try part(name) }
    }

    func testReadingBackAWorkbook() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("griddesk-test-\(UUID().uuidString).xlsx")
        defer { try? FileManager.default.removeItem(at: file) }
        let rows = [["Ürün", "Adet", "Fiyat"], ["Çubuk", "3", "12,5"], [], ["Şişe", "", "-0,25"], ["007", "05321234567"]]
        try Workbook.write(rows, sheetName: "Liste", to: file, locale: turkish)
        let reader = WorkbookReader(file, locale: turkish)
        XCTAssertEqual(reader.sheetNames, ["Liste"])
        XCTAssertEqual(try reader.sheets(), [.init(name: "Liste", rows: rows)])
        XCTAssertThrowsError(try WorkbookReader(URL(fileURLWithPath: "/etc/hosts")).sheets())
    }

    func testDateFormats() {
        for (format, style) in [("dd/mm/yyyy", WorkbookReader.DateStyle.date), ("[$-41F]d mmmm yyyy;@", .date), ("h:mm:ss", .time),
                                ("[h]:mm", .time), ("dd.mm.yyyy hh:mm", .dateTime), ("0.00", .none), ("General", .none),
                                ("#,##0.00 \"adet\"", .none), ("[Red]-0", .none), ("mmm-yy", .date)] {
            XCTAssertEqual(WorkbookReader.dateStyle(format: format), style, format)
        }
    }
}
