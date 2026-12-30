import XCTest
@testable import GridDeskCore

final class ConversionsTests: XCTestCase {
    private let everything: ConversionTools = [.word, .excel, .powerPoint, .ffmpeg, .webp]

    private func targets(_ names: String..., tools: ConversionTools? = nil) -> [ConversionTarget] {
        Conversions.targets(forNames: names, tools: tools ?? everything)
    }

    func testVideoOffersNoDocumentFormats() {
        XCTAssertEqual(targets("tatil.mov"), [.mp4, .gif, .mp3, .m4a, .wav])
        XCTAssertTrue(Set(targets("a.mkv")).isDisjoint(with: [.pdf, .docx, .xlsx, .txt, .jpg]))
    }

    func testOfficeFiles() {
        XCTAssertEqual(targets("Rapor.docx"), [.pdf, .txt])
        XCTAssertEqual(targets("Eski.doc"), [.pdf, .docx, .txt])
        XCTAssertEqual(targets("Notlar.xlsx"), [.pdf, .csv])
        XCTAssertEqual(targets("veri.csv"), [.pdf, .xlsx])
        XCTAssertEqual(targets("Sunum.pptx"), [.pdf, .jpg, .png])
    }

    func testPicturesAndPDF() {
        XCTAssertEqual(targets("foto.JPEG"), [.pdf, .png, .heic, .webp, .tiff])
        XCTAssertEqual(targets("ekran.png"), [.pdf, .jpg, .heic, .webp, .tiff])
        XCTAssertEqual(targets("belge.pdf"), [.docx, .txt, .jpg, .png])
    }

    func testMissingToolsHideWhatNeedsThem() {
        XCTAssertEqual(targets("Notlar.xlsx", tools: []), [.csv])
        XCTAssertEqual(targets("Notlar.xls", tools: []), [])
        XCTAssertEqual(targets("veri.csv", tools: []), [.xlsx])
        XCTAssertEqual(targets("Sunum.pptx", tools: []), [])
        XCTAssertEqual(targets("Rapor.docx", tools: []), [.pdf, .txt])
        XCTAssertFalse(targets("foto.jpg", tools: []).contains(.webp))
        XCTAssertEqual(targets("film.mkv", tools: []), [])
        XCTAssertEqual(targets("film.mov", tools: []), [.mp4, .m4a])
        XCTAssertEqual(targets("ses.ogg", tools: []), [])
    }

    func testSeveralFilesOfferWhatTheyShare() {
        // The PNG is already a PNG; it is skipped, the JPG still becomes one.
        XCTAssertTrue(targets("a.png", "b.jpg").contains(.png))
        XCTAssertFalse(targets("a.png", "b.png").contains(.png))
        XCTAssertEqual(targets("a.docx", "b.xlsx"), [.pdf])
        XCTAssertEqual(targets("a.docx", "b.mp4"), [])
        XCTAssertEqual(targets("a.docx", "b.unknown"), [])
        XCTAssertEqual(targets(), [])
    }

    func testMergingIntoOnePDF() {
        XCTAssertTrue(targets("a.png", "b.jpg").contains(.mergedPDF))
        XCTAssertTrue(targets("a.pdf", "b.pdf").contains(.mergedPDF))
        XCTAssertTrue(targets("a.pdf", "b.heic").contains(.mergedPDF))
        XCTAssertFalse(targets("a.pdf").contains(.mergedPDF))
        XCTAssertFalse(targets("a.pdf", "b.docx").contains(.mergedPDF))
        XCTAssertEqual(ConversionTarget.mergedPDF.fileExtension, "pdf")
    }

    func testUnknownFilesAndNamesWithoutExtension() {
        XCTAssertEqual(targets("arşiv.zip"), [])
        XCTAssertEqual(targets("README"), [])
        XCTAssertNil(FileKind(fileName: ".pdf"))
    }

    func testAlreadyConvertedFilesAreSkipped() {
        XCTAssertFalse(Conversions.needsConversion("a.JPEG", to: .jpg))
        XCTAssertTrue(Conversions.needsConversion("a.png", to: .jpg))
        XCTAssertTrue(Conversions.needsConversion("a.pdf", to: .mergedPDF))
    }

    func testNames() {
        XCTAssertEqual(Conversions.outputName(for: "Yıllık Rapor v0.2.docx", target: .pdf, asFolder: false), "Yıllık Rapor v0.2.pdf")
        XCTAssertEqual(Conversions.outputName(for: "Sunum.pptx", target: .png, asFolder: true), "Sunum")
        XCTAssertEqual(Conversions.pageName(base: "Sunum", page: 7, of: 120, target: .png), "Sunum 007.png")
        XCTAssertEqual(Conversions.pageName(base: "Sunum", page: 7, of: 9, target: .jpg), "Sunum 7.jpg")
    }
}
