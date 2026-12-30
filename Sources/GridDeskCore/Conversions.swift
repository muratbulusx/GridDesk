import Foundation

/// What a file is as far as converting goes. It decides what the Convert menu offers, so a video never
/// offers Word and a photo never offers MP3.
public enum FileKind: String, CaseIterable, Sendable {
    case image, pdf, document, spreadsheet, presentation, text, video, audio

    public init?(fileName: String) {
        guard let kind = Self.byExtension[Conversions.canonicalExtension(of: fileName)] else { return nil }
        self = kind
    }

    private static let byExtension: [String: FileKind] = {
        let lists: [FileKind: String] = [
            .image: "png jpg heic tiff gif bmp webp avif ico icns psd jp2 svg dng cr2 cr3 nef arw raf orf rw2",
            .pdf: "pdf",
            .document: "docx doc docm dotx rtf rtfd odt",
            .spreadsheet: "xlsx xls xlsm xlsb ods csv tsv",
            .presentation: "pptx ppt pptm ppsx pps odp",
            .text: "txt md html",
            .video: "mp4 mov mkv webm avi wmv flv mpg 3gp mts",
            .audio: "mp3 m4a wav flac aiff aac ogg opus wma caf amr",
        ]
        var map: [String: FileKind] = [:]
        for (kind, extensions) in lists {
            for ext in extensions.split(separator: " ") { map[String(ext)] = kind }
        }
        return map
    }()
}

/// The formats a file can be turned into, in the order the menu lists them.
public enum ConversionTarget: String, CaseIterable, Sendable {
    case pdf, mergedPDF, docx, xlsx, pptx, csv, txt
    case jpg, png, heic, webp, tiff
    case mp4, mov, gif
    case mp3, m4a, wav, flac

    public var fileExtension: String { self == .mergedPDF ? "pdf" : rawValue }
    public var isImage: Bool { [.jpg, .png, .heic, .webp, .tiff].contains(self) }
}

/// Programs on this Mac that can do conversions macOS can't do by itself.
public struct ConversionTools: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let word = ConversionTools(rawValue: 1 << 0)
    public static let excel = ConversionTools(rawValue: 1 << 1)
    public static let powerPoint = ConversionTools(rawValue: 1 << 2)
    public static let ffmpeg = ConversionTools(rawValue: 1 << 3)
    public static let webp = ConversionTools(rawValue: 1 << 4)
}

public enum Conversions {
    /// Lower-case extension with the usual spellings folded together ("JPEG" → "jpg").
    public static func canonicalExtension(of fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return aliases[ext] ?? ext
    }

    private static let aliases = [
        "jpeg": "jpg", "jpe": "jpg", "jfif": "jpg", "heif": "heic", "tif": "tiff", "htm": "html", "markdown": "md",
        "text": "txt", "log": "txt", "m4v": "mp4", "qt": "mov", "mpeg": "mpg", "m2ts": "mts", "aif": "aiff",
        "aifc": "aiff", "oga": "ogg", "m4b": "m4a", "j2k": "jp2",
    ]

    /// Containers macOS can read without ffmpeg.
    private static let nativeMedia: Set<String> = ["mp4", "mov", "3gp", "mp3", "m4a", "wav", "flac", "aiff", "aac", "caf"]

    /// What every one of these files can be turned into. A file that already has the format doesn't block it for
    /// the others (it is skipped), but at least one file has to change.
    public static func targets(forNames names: [String], tools: ConversionTools) -> [ConversionTarget] {
        guard !names.isEmpty else { return [] }
        var common = Set(ConversionTarget.allCases)
        var useful = Set<ConversionTarget>()
        var kinds = Set<FileKind>()
        for name in names {
            guard let kind = FileKind(fileName: name) else { return [] }
            kinds.insert(kind)
            let ext = canonicalExtension(of: name)
            let possible = targets(forExtension: ext, kind: kind, tools: tools)
            useful.formUnion(possible)
            common.formIntersection(possible.union(ConversionTarget(rawValue: ext).map { [$0] } ?? []))
        }
        var result = common.intersection(useful)
        if names.count > 1, kinds.isSubset(of: [.image, .pdf]) { result.insert(.mergedPDF) }
        return ConversionTarget.allCases.filter(result.contains)
    }

    /// Whether converting this file to `target` would do anything.
    public static func needsConversion(_ name: String, to target: ConversionTarget) -> Bool {
        target == .mergedPDF || canonicalExtension(of: name) != target.rawValue
    }

    private static func targets(forExtension ext: String, kind: FileKind, tools: ConversionTools) -> Set<ConversionTarget> {
        var result: Set<ConversionTarget>
        switch kind {
        case .image:
            result = [.pdf, .jpg, .png, .heic, .tiff]
            if tools.contains(.webp) { result.insert(.webp) }
        case .pdf:
            result = [.docx, .txt, .jpg, .png]
        case .document:
            result = [.pdf, .docx, .txt]
        case .spreadsheet:
            // Reading .xlsx and writing .xlsx from a CSV needs no Excel; everything else does.
            if tools.contains(.excel) { result = [.pdf, .xlsx, .csv] }
            else if ["xlsx", "xlsm"].contains(ext) { result = [.csv] }
            else { result = ["csv", "tsv"].contains(ext) ? [.xlsx] : [] }
        case .presentation:
            result = tools.contains(.powerPoint) ? [.pdf, .pptx, .jpg, .png] : []
        case .text:
            result = ext == "html" ? [.pdf, .docx, .txt] : [.pdf, .docx]
        case .video:
            if tools.contains(.ffmpeg) { result = [.mp4, .mov, .gif, .mp3, .m4a, .wav] }
            else { result = nativeMedia.contains(ext) ? [.mp4, .mov, .m4a] : [] }
        case .audio:
            if tools.contains(.ffmpeg) { result = [.mp3, .m4a, .wav, .flac] }
            else { result = nativeMedia.contains(ext) ? [.m4a, .wav, .flac] : [] }
        }
        if let same = ConversionTarget(rawValue: ext) { result.remove(same) }
        return result
    }

    /// Name of the converted file ("Rapor.docx" → "Rapor.pdf"), or of the folder that will hold its pages.
    public static func outputName(for name: String, target: ConversionTarget, asFolder: Bool) -> String {
        let base = (name as NSString).deletingPathExtension
        return asFolder ? base : base + "." + target.fileExtension
    }

    /// "Rapor 07.png" of a 120-page document → zero-padded so the pages sort correctly everywhere.
    public static func pageName(base: String, page: Int, of count: Int, target: ConversionTarget) -> String {
        let digits = String(count).count
        return "\(base) " + String(format: "%0\(digits)d", page) + "." + target.fileExtension
    }
}
