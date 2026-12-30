import AppKit
import GridDeskCore
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Turns files into other formats, everything on this Mac. All functions are synchronous; call them off the main thread.
enum Converter {
    static var tools: ConversionTools {
        var tools: ConversionTools = []
        if OfficeApp.word.isInstalled { tools.insert(.word) }
        if OfficeApp.excel.isInstalled { tools.insert(.excel) }
        if OfficeApp.powerPoint.isInstalled { tools.insert(.powerPoint) }
        if Tool.find("ffmpeg") != nil { tools.insert(.ffmpeg) }
        if Tool.find("cwebp") != nil { tools.insert(.webp) }
        return tools
    }

    /// Whether the result is a folder: one picture per page, or one CSV per sheet.
    static func makesFolder(_ source: URL, to target: ConversionTarget) -> Bool {
        switch (FileKind(fileName: source.lastPathComponent), target) {
        case (.presentation, .jpg), (.presentation, .png): return true
        case (.pdf, .jpg), (.pdf, .png): return (PDFDocument(url: source)?.pageCount ?? 1) > 1
        case (.spreadsheet, .csv): return WorkbookReader(source).sheetNames.count > 1
        default: return false
        }
    }

    /// Converts `sources` (several only for `.mergedPDF`) into `destination`, which appears only once it is complete.
    static func convert(_ sources: [URL], to target: ConversionTarget, at destination: URL, progress: JobProgress) throws {
        guard let source = sources.first else { return }
        for url in sources where !FileOps.exists(url) { throw FileOpError.missing }
        let fm = FileManager.default
        // On the same disk as the destination, so that moving the result there is instant.
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
        defer { try? fm.removeItem(at: work) }
        let job = Job(source: source, target: target, folder: work, progress: progress,
                      baseName: (destination.pathExtension.lowercased() == target.fileExtension ? destination.deletingPathExtension() : destination).lastPathComponent)
        let result: URL
        if target == .mergedPDF {
            result = try job.mergePDF(sources)
        } else {
            switch FileKind(fileName: source.lastPathComponent) {
            case .image: result = try job.image()
            case .pdf: result = try job.pdf(source)
            case .document: result = try job.document()
            case .spreadsheet: result = try job.spreadsheet()
            case .presentation: result = try job.presentation()
            case .text: result = try job.text()
            case .video, .audio: result = try job.media()
            case nil: throw ConversionError.unreadable
            }
        }
        guard !FileOps.exists(destination) else { throw FileOpError.nameTaken }
        try fm.moveItem(at: result, to: destination)
        sources.forEach(progress.finish)
    }

    /// One conversion. Every step writes into `folder` and returns the finished file or folder.
    private struct Job {
        let source: URL
        let target: ConversionTarget
        let folder: URL
        let progress: JobProgress
        /// Name of the result without extension; the pages in a result folder start with it.
        let baseName: String

        private var output: URL { folder.appendingPathComponent("result." + target.fileExtension) }

        // MARK: - Pictures

        func image() throws -> URL {
            if target == .pdf { return try mergePDF([source]) }
            try write(try loadImage(source, flatten: target == .jpg), to: output)
            return output
        }

        /// The picture upright and complete. JPEG has no transparency, so there it goes onto white instead of black.
        private func loadImage(_ url: URL, flatten: Bool) throws -> (image: CGImage, properties: [CFString: Any]) {
            if Conversions.canonicalExtension(of: url.lastPathComponent) == "svg" {
                guard let vector = NSImage(contentsOf: url), vector.size.width > 0, vector.size.height > 0 else { throw ConversionError.unreadable }
                let scale = min(8, max(1, 2048 / max(vector.size.width, vector.size.height)))
                let size = CGSize(width: ceil(vector.size.width * scale), height: ceil(vector.size.height * scale))
                return (try draw(size: size, opaque: flatten) { context in
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                    vector.draw(in: CGRect(origin: .zero, size: size))
                    NSGraphicsContext.restoreGraphicsState()
                }, [:])
            }
            guard let file = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(file) > 0 else { throw ConversionError.unreadable }
            let index = CGImageSourceGetPrimaryImageIndex(file)
            var properties = CGImageSourceCopyPropertiesAtIndex(file, index, nil) as? [CFString: Any] ?? [:]
            let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0, height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
            let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
            var image: CGImage?
            if orientation == 1 {
                image = CGImageSourceCreateImageAtIndex(file, index, nil)
            } else {
                image = CGImageSourceCreateThumbnailAtIndex(file, index, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                ] as CFDictionary)
            }
            guard var image else { throw ConversionError.unreadable }
            // The pixels are upright now; keeping the old value would turn them again.
            properties[kCGImagePropertyOrientation] = 1
            for key in [kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary] {
                if var part = properties[key] as? [CFString: Any] {
                    part[kCGImagePropertyTIFFOrientation] = 1
                    properties[key] = key == kCGImagePropertyTIFFDictionary ? part : properties[key]
                }
            }
            if flatten, ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) {
                let size = CGSize(width: image.width, height: image.height)
                image = try draw(size: size, opaque: true) { $0.draw(image, in: CGRect(origin: .zero, size: size)) }
            }
            return (image, properties)
        }

        private func draw(size: CGSize, opaque: Bool, _ body: (CGContext) -> Void) throws -> CGImage {
            guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue) else { throw ConversionError.unreadable }
            if opaque {
                context.setFillColor(.white)
                context.fill(CGRect(origin: .zero, size: size))
            }
            context.interpolationQuality = .high
            body(context)
            guard let image = context.makeImage() else { throw ConversionError.unreadable }
            return image
        }

        private func write(_ picture: (image: CGImage, properties: [CFString: Any]), to url: URL) throws {
            if target == .webp {
                let png = folder.appendingPathComponent("webp.png")
                try write(picture, as: .png, to: png)
                guard let tool = Tool.find("cwebp") else { throw ConversionError.unreadable }
                let (status, text) = try Tool.run(tool, ["-quiet", "-q", "88", "-metadata", "icc", png.path, "-o", url.path])
                guard status == 0 else { throw ConversionError.message(text) }
                return
            }
            let types: [ConversionTarget: UTType] = [.jpg: .jpeg, .png: .png, .heic: .heic, .tiff: .tiff]
            try write(picture, as: types[target] ?? .png, to: url)
        }

        private func write(_ picture: (image: CGImage, properties: [CFString: Any]), as type: UTType, to url: URL) throws {
            guard let file = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { throw ConversionError.unreadable }
            // Date, camera and place are kept; the format's own settings of the old file are not.
            let kept = [kCGImagePropertyOrientation, kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary,
                        kCGImagePropertyIPTCDictionary, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight]
            var properties = picture.properties.filter { kept.contains($0.key) }
            properties[kCGImageDestinationLossyCompressionQuality] = 0.92
            CGImageDestinationAddImage(file, picture.image, properties as CFDictionary)
            guard CGImageDestinationFinalize(file) else { throw ConversionError.unreadable }
        }

        // MARK: - PDF

        private func open(_ url: URL) throws -> PDFDocument {
            guard let document = PDFDocument(url: url) else { throw ConversionError.unreadable }
            guard !document.isLocked else { throw ConversionError.locked }
            guard document.pageCount > 0 else { throw ConversionError.unreadable }
            return document
        }

        func mergePDF(_ sources: [URL]) throws -> URL {
            let result = PDFDocument()
            var opened: [PDFDocument] = [] // pages need their document until the result is written
            for url in sources {
                try autoreleasepool {
                    if FileKind(fileName: url.lastPathComponent) == .pdf {
                        let document = try open(url)
                        opened.append(document)
                        for i in 0..<document.pageCount {
                            if let page = document.page(at: i)?.copy() as? PDFPage { result.insert(page, at: result.pageCount) }
                        }
                    } else {
                        let image = try loadImage(url, flatten: true).image
                        // The long side as long as an A4 sheet, whatever the resolution of the picture.
                        let scale = 842 / CGFloat(max(image.width, image.height))
                        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                        guard let page = PDFPage(image: NSImage(cgImage: image, size: size), options: [
                            .mediaBox: CGRect(origin: .zero, size: size), .compressionQuality: 0.9, .upscaleIfSmaller: true,
                        ]) else { throw ConversionError.unreadable }
                        result.insert(page, at: result.pageCount)
                    }
                    progress.finish(url)
                }
            }
            guard result.write(to: output) else { throw ConversionError.unreadable }
            return output
        }

        func pdf(_ file: URL) throws -> URL {
            let document = try open(file)
            switch target {
            case .jpg, .png: return try pictures(of: document)
            case .txt:
                let text = try pages(of: document).map(\.string).joined(separator: "\n\n")
                try Data(text.utf8).write(to: output)
                return output
            default:
                let text = NSMutableAttributedString()
                for (i, page) in try pages(of: document).enumerated() {
                    if i > 0 { text.append(NSAttributedString(string: "\u{0C}")) } // page break
                    text.append(page)
                }
                return try writeWord(text)
            }
        }

        private func pictures(of document: PDFDocument) throws -> URL {
            let count = document.pageCount
            let single = count == 1 && FileKind(fileName: source.lastPathComponent) == .pdf
            let pagesFolder = folder.appendingPathComponent("pages", isDirectory: true)
            if !single { try FileManager.default.createDirectory(at: pagesFolder, withIntermediateDirectories: false) }
            for i in 0..<count {
                try autoreleasepool {
                    guard let page = document.page(at: i) else { return }
                    let url = single ? output : pagesFolder.appendingPathComponent(Conversions.pageName(base: baseName, page: i + 1, of: count, target: target))
                    try write((try render(page), [:]), to: url)
                }
                progress.report(Double(i + 1) / Double(count), of: source)
            }
            return single ? output : pagesFolder
        }

        /// The page as printed at 200 dpi, on white.
        private func render(_ page: PDFPage) throws -> CGImage {
            let box = page.bounds(for: .cropBox)
            let turned = page.rotation % 180 != 0
            let points = turned ? CGSize(width: box.height, height: box.width) : box.size
            // Posters and plans can be metres wide; 10 000 pixels are enough for anything.
            let scale = min(200.0 / 72, 10_000 / max(points.width, points.height, 1))
            let size = CGSize(width: max(1, (points.width * scale).rounded()), height: max(1, (points.height * scale).rounded()))
            return try draw(size: size, opaque: true) { context in
                context.scaleBy(x: size.width / points.width, y: size.height / points.height)
                page.draw(with: .cropBox, to: context)
            }
        }

        /// The text of every page with its fonts; scanned pages are read with text recognition.
        private func pages(of document: PDFDocument) throws -> [NSAttributedString] {
            var result: [NSAttributedString] = []
            for i in 0..<document.pageCount {
                try autoreleasepool {
                    guard let page = document.page(at: i) else { return }
                    let text = NSMutableAttributedString(attributedString: page.attributedString ?? NSAttributedString())
                    if text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        text.setAttributedString(NSAttributedString(string: try recognizeText(in: try render(page)), attributes: [.font: DocumentFont.body]))
                    }
                    DocumentFont.replaceSystemFonts(in: text)
                    for (range, replacement) in TextFlow.softBreaks(in: text.string).reversed() { text.replaceCharacters(in: range, with: replacement) }
                    result.append(text)
                }
                progress.report(Double(i + 1) / Double(document.pageCount), of: source)
            }
            guard result.contains(where: { !$0.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw ConversionError.message(L("convert.error.noText", "There is no text in this PDF."))
            }
            return result
        }

        private func recognizeText(in image: CGImage) throws -> String {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let supported = (try? request.supportedRecognitionLanguages()) ?? []
            let wanted = (Locale.preferredLanguages + ["en-US"]).compactMap { language in
                supported.first { $0 == language } ?? supported.first { $0.prefix(2) == language.prefix(2) }
            }
            if !wanted.isEmpty { request.recognitionLanguages = NSOrderedSet(array: wanted).array as? [String] ?? wanted }
            try VNImageRequestHandler(cgImage: image).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }

        // MARK: - Documents

        func document() throws -> URL {
            if target == .txt {
                try Data(try attributedText().string.utf8).write(to: output)
                return output
            }
            if OfficeApp.word.isInstalled { return try OfficeApp.word.save(source, as: target == .pdf ? .pdf : .native, in: folder) }
            return target == .pdf ? try print(try attributedText()) : try writeWord(try attributedText())
        }

        func presentation() throws -> URL {
            if target == .pptx { return try OfficeApp.powerPoint.save(source, as: .native, in: folder) }
            let slides = try OfficeApp.powerPoint.save(source, as: .pdf, in: folder)
            return target == .pdf ? slides : try pictures(of: try open(slides))
        }

        func text() throws -> URL {
            let text = try attributedText()
            switch target {
            case .pdf: return try print(text)
            case .txt:
                try Data(text.string.utf8).write(to: output)
                return output
            default: return try writeWord(text)
            }
        }

        private func attributedText() throws -> NSAttributedString {
            let ext = Conversions.canonicalExtension(of: source.lastPathComponent)
            switch ext {
            case "txt", "md":
                let text = DelimitedText.decode(try Data(contentsOf: source))
                return ext == "md" ? Markdown.render(text) : NSAttributedString(string: text, attributes: [.font: DocumentFont.body])
            case "rtfd":
                return try NSAttributedString(url: source, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
            default:
                // In a separate process: reading HTML in this one needs the main thread and could load pictures from the web.
                let rtf = folder.appendingPathComponent("text.rtf")
                let encoding = ext == "html" ? ["-inputencoding", "UTF-8"] : []
                let (status, _) = try Tool.run("/usr/bin/textutil", ["-convert", "rtf", "-noload"] + encoding + ["-output", rtf.path, source.path])
                guard status == 0, let text = try? NSAttributedString(url: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
                else { throw ConversionError.unreadable }
                return text
            }
        }

        private func writeWord(_ text: NSAttributedString) throws -> URL {
            let paper = CGSize(width: 595, height: 842)
            let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [
                .documentType: NSAttributedString.DocumentType.officeOpenXML, .paperSize: paper,
                .leftMargin: 57, .rightMargin: 57, .topMargin: 57, .bottomMargin: 57,
            ])
            try data.write(to: output)
            return output
        }

        /// Lays the text out on A4 pages.
        private func print(_ text: NSAttributedString) throws -> URL {
            let destination = output
            let done = DispatchQueue.main.sync { () -> Bool in
                MainActor.assumeIsolated {
                    let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: destination])
                    info.paperSize = CGSize(width: 595, height: 842)
                    (info.leftMargin, info.rightMargin, info.topMargin, info.bottomMargin) = (57, 57, 57, 57)
                    info.horizontalPagination = .fit
                    info.verticalPagination = .automatic
                    info.isVerticallyCentered = false
                    let view = NSTextView(frame: CGRect(x: 0, y: 0, width: 595 - 114, height: 10))
                    view.appearance = NSAppearance(named: .aqua) // black on white in dark mode too
                    view.textContainerInset = .zero
                    view.textContainer?.lineFragmentPadding = 0
                    view.textStorage?.setAttributedString(text)
                    view.sizeToFit()
                    let operation = NSPrintOperation(view: view, printInfo: info)
                    operation.showsPrintPanel = false
                    operation.showsProgressPanel = false
                    return operation.run()
                }
            }
            guard done, FileOps.exists(destination) else { throw ConversionError.unreadable }
            return destination
        }

        // MARK: - Tables

        func spreadsheet() throws -> URL {
            guard !OfficeApp.isLocked(source) else { throw ConversionError.locked }
            let ext = Conversions.canonicalExtension(of: source.lastPathComponent)
            let isText = ["csv", "tsv"].contains(ext)
            if isText {
                let text = DelimitedText.decode(try Data(contentsOf: source))
                let rows = DelimitedText.parse(text, delimiter: ext == "tsv" ? "\t" : nil)
                guard !rows.isEmpty else { throw ConversionError.message(L("convert.error.empty", "The file is empty.")) }
                let book = folder.appendingPathComponent("table.xlsx")
                try Workbook.write(rows, sheetName: baseName, to: book)
                return target == .pdf ? try OfficeApp.excel.save(book, as: .pdf, in: folder) : book
            }
            guard target == .csv else { return try OfficeApp.excel.save(source, as: target == .pdf ? .pdf : .native, in: folder) }
            let book = ["xlsx", "xlsm"].contains(ext) ? source : try OfficeApp.excel.save(source, as: .native, in: folder)
            guard let sheets = try? WorkbookReader(book).sheets() else { throw ConversionError.unreadable }
            guard !sheets.isEmpty else { throw ConversionError.message(L("convert.error.empty", "The file is empty.")) }
            // What Excel uses for the user's region: a comma can't separate columns where it is the decimal mark.
            let delimiter: Character = Locale.current.decimalSeparator == "," ? ";" : ","
            guard Converter.makesFolder(source, to: .csv) else {
                try DelimitedText.csv(sheets[0].rows, delimiter: delimiter).write(to: output)
                return output
            }
            let files = folder.appendingPathComponent("sheets", isDirectory: true)
            try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
            for sheet in sheets {
                let name = FileOps.uniqueURL(for: sheet.name.replacingOccurrences(of: "/", with: "-") + ".csv", in: files)
                try DelimitedText.csv(sheet.rows, delimiter: delimiter).write(to: name)
            }
            return files
        }

        // MARK: - Video and sound

        func media() throws -> URL {
            guard let ffmpeg = Tool.find("ffmpeg") else { return try nativeMedia() }
            let probe = try Tool.run(ffmpeg, ["-hide_banner", "-i", source.path]).output // exits with an error: no output file
            let duration = Self.seconds(in: probe)
            func codec(_ kind: String) -> String? {
                probe.range(of: "\(kind): [a-z0-9_]+", options: .regularExpression).map { String(probe[$0].dropFirst(kind.count + 2)) }
            }
            let picture = codec("Video"), sound = codec("Audio")
            guard picture != nil || sound != nil else { throw ConversionError.unreadable }
            if [.mp3, .m4a, .wav, .flac].contains(target), sound == nil {
                throw ConversionError.message(L("convert.error.noSound", "This video has no sound."))
            }

            var options: [String]
            switch target {
            case .mp4, .mov:
                options = ["-map", "0:V:0", "-map", "0:a?", "-sn"]
                let plays = probe.range(of: "Video: (h264|hevc)[^\n]*420p", options: .regularExpression) != nil // not every variant does
                if plays {
                    // Already what players expect: only the container changes. Takes seconds and loses nothing.
                    options += ["-c:v", "copy"] + (picture == "hevc" ? ["-tag:v", "hvc1"] : [])
                } else {
                    options += ["-c:v", "h264_videotoolbox", "-q:v", "65", "-pix_fmt", "yuv420p", "-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2"]
                }
                options += ["aac", "mp3", "alac"].contains(sound ?? "") ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "192k"]
                options += ["-movflags", "+faststart"]
            case .gif:
                options = ["-filter_complex", "[0:V:0]fps=12,scale='min(640,iw)':-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse"]
            case .mp3: options = ["-vn", "-c:a", "libmp3lame", "-q:a", "2"]
            case .m4a: options = ["-vn"] + (sound == "aac" ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "192k"])
            case .flac: options = ["-vn", "-c:a", "flac"]
            default: options = ["-vn", "-c:a", "pcm_s16le"]
            }
            let progress = self.progress, source = self.source
            let arguments = ["-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-progress", "pipe:1", "-i", source.path] + options + [output.path]
            let (status, text) = try Tool.run(ffmpeg, arguments) { chunk in
                guard let duration, duration > 0, let line = chunk.split(separator: "\n").last(where: { $0.hasPrefix("out_time_us=") }),
                      let time = Double(line.dropFirst("out_time_us=".count)) else { return }
                progress.report(time / 1_000_000 / duration, of: source)
            }
            guard status == 0 else {
                NSLog("GridDesk: ffmpeg failed: %@", text)
                throw ConversionError.message(String(format: L("convert.error.media", "The file couldn't be converted: %@"), text.split(separator: "\n").last.map(String.init) ?? "\(status)"))
            }
            return output
        }

        /// "Duration: 00:01:23.45" → 83.45
        private static func seconds(in text: String) -> Double? {
            guard let range = text.range(of: "Duration: [0-9]+:[0-9]+:[0-9.]+", options: .regularExpression) else { return nil }
            return text[range].dropFirst("Duration: ".count).split(separator: ":").compactMap { Double($0) }.reduce(0) { $0 * 60 + $1 }
        }

        /// What macOS can do by itself, for Macs without ffmpeg.
        private func nativeMedia() throws -> URL {
            if FileKind(fileName: source.lastPathComponent) == .audio {
                let formats: [ConversionTarget: [String]] = [.m4a: ["-f", "m4af", "-d", "aac", "-b", "192000"], .wav: ["-f", "WAVE", "-d", "LEI16"], .flac: ["-f", "flac", "-d", "flac"]]
                let (status, _) = try Tool.run("/usr/bin/afconvert", (formats[target] ?? []) + [source.path, output.path])
                guard status == 0 else { throw ConversionError.unreadable }
                return output
            }
            let presets: [ConversionTarget: String] = [.mp4: "PresetHighestQuality", .mov: "PresetPassthrough", .m4a: "PresetAppleM4A"]
            let (status, _) = try Tool.run("/usr/bin/avconvert", ["--source", source.path, "--output", output.path, "--preset", presets[target] ?? "", "--replace"])
            guard status == 0, FileOps.exists(output) else { throw ConversionError.unreadable }
            return output
        }
    }
}

/// Fonts for documents we write. The system font can't leave this Mac: elsewhere it would turn into Times.
enum DocumentFont {
    static func of(size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Arial-BoldMT" : "ArialMT", size: size) ?? .systemFont(ofSize: size)
    }
    static let body = of(size: 11)
    static let code = NSFont(name: "Menlo-Regular", size: 10) ?? .userFixedPitchFont(ofSize: 10)!

    static func replaceSystemFonts(in text: NSMutableAttributedString) {
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let font = value as? NSFont, font.fontName.hasPrefix(".") else { return }
            text.addAttribute(.font, value: of(size: font.pointSize, bold: font.fontDescriptor.symbolicTraits.contains(.bold)), range: range)
        }
    }
}

/// Just enough Markdown for notes and README files: headings, lists, code, and bold, italic and links inside lines.
enum Markdown {
    static func render(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let body = DocumentFont.body, code = DocumentFont.code
        var inCode = false
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("```") { inCode.toggle(); continue }
            if inCode {
                result.append(NSAttributedString(string: line + "\n", attributes: [.font: code]))
                continue
            }
            let level = line.prefix { $0 == "#" }.count
            if (1...6).contains(level), line.dropFirst(level).first == " " {
                let font = DocumentFont.of(size: [22, 17, 14, 12, 11, 11][level - 1], bold: true)
                result.append(inline(line.dropFirst(level).trimmingCharacters(in: .whitespaces), font))
            } else if let marker = line.range(of: "^\\s*[-*+] ", options: .regularExpression) {
                result.append(inline(line[marker].prefix { $0 == " " } + "•  " + line[marker.upperBound...], body))
            } else {
                result.append(inline(line, body))
            }
            result.append(NSAttributedString(string: "\n", attributes: [.font: body]))
        }
        return result
    }

    private static func inline(_ line: String, _ font: NSFont) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let parsed = try? AttributedString(markdown: line, options: options) else { return NSAttributedString(string: line, attributes: [.font: font]) }
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            var style = font
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) { style = DocumentFont.code }
            if intent.contains(.stronglyEmphasized) { style = NSFontManager.shared.convert(style, toHaveTrait: .boldFontMask) }
            if intent.contains(.emphasized) { style = NSFontManager.shared.convert(style, toHaveTrait: .italicFontMask) }
            var attributes: [NSAttributedString.Key: Any] = [.font: style]
            if let link = run.link { attributes[.link] = link }
            result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }
        return result
    }
}
