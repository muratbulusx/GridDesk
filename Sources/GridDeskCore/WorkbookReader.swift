import Foundation

/// Reads the cell values of an Excel workbook (.xlsx, .xlsm) without Excel.
public struct WorkbookReader {
    public struct Sheet: Equatable, Sendable {
        public let name: String
        public let rows: [[String]]
    }

    private let file: URL
    private let locale: Locale

    public init(_ file: URL, locale: Locale = .current) {
        self.file = file
        self.locale = locale
    }

    /// Sheets the user can see, in their order. Hidden ones are left out.
    public var sheetNames: [String] { (try? visibleSheets().map(\.name)) ?? [] }

    /// Every visible sheet that has something in it.
    public func sheets() throws -> [Sheet] {
        let list = try visibleSheets()
        let shared = (try? part("xl/sharedStrings.xml")).map { SharedStrings.parse($0) } ?? []
        let dateStyles = (try? part("xl/styles.xml")).map { Styles.parse($0) } ?? []
        let base1904 = try part("xl/workbook.xml").range(of: Data("date1904=\"1\"".utf8)) != nil
        return try list.compactMap { sheet in
            let cells = Cells(shared: shared, dateStyles: dateStyles, base1904: base1904, locale: locale)
            cells.run(try part(sheet.path))
            var rows = cells.rows
            while rows.last?.allSatisfy(\.isEmpty) == true { rows.removeLast() }
            return rows.isEmpty ? nil : Sheet(name: sheet.name, rows: rows)
        }
    }

    // MARK: - Package

    private func visibleSheets() throws -> [(name: String, path: String)] {
        let relations = Relations()
        relations.run(try part("xl/_rels/workbook.xml.rels"))
        let book = Book()
        book.run(try part("xl/workbook.xml"))
        return book.sheets.compactMap { sheet in
            guard let target = relations.targets[sheet.relation], target.contains("worksheets/") else { return nil }
            return (sheet.name, target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target)
        }
    }

    private func part(_ path: String) throws -> Data {
        let unzip = Process(), output = Pipe()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-p", file.path, path.replacingOccurrences(of: "[", with: "\\[")]
        unzip.standardOutput = output
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0, !data.isEmpty else { throw FileOpError.toolFailed("unzip \(unzip.terminationStatus): \(path)") }
        return data
    }

    // MARK: - XML

    private class Reader: NSObject, XMLParserDelegate {
        var text = ""
        func run(_ data: Data) {
            let parser = XMLParser(data: data)
            parser.delegate = self
            parser.parse()
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func start(_ name: String, _ a: [String: String]) {}
        func end(_ name: String) {}
        private static func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            start(Self.local(name), attributes)
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { end(Self.local(name)) }
    }

    private final class Relations: Reader {
        var targets: [String: String] = [:]
        override func start(_ name: String, _ a: [String: String]) {
            if name == "Relationship", let id = a["Id"], let target = a["Target"] { targets[id] = target }
        }
    }

    private final class Book: Reader {
        var sheets: [(name: String, relation: String)] = []
        override func start(_ name: String, _ a: [String: String]) {
            guard name == "sheet", a["state"] == nil || a["state"] == "visible", let title = a["name"],
                  let relation = a.first(where: { $0.key.hasSuffix(":id") })?.value else { return }
            sheets.append((title, relation))
        }
    }

    private final class SharedStrings: Reader {
        private var strings: [String] = [], current = "", inPhonetic = false
        static func parse(_ data: Data) -> [String] {
            let reader = SharedStrings()
            reader.run(data)
            return reader.strings
        }
        override func start(_ name: String, _ a: [String: String]) {
            if name == "si" { current = "" } else if name == "rPh" { inPhonetic = true }
            if name == "t" { text = "" }
        }
        override func end(_ name: String) {
            if name == "t", !inPhonetic { current += text }
            if name == "rPh" { inPhonetic = false }
            if name == "si" { strings.append(current) }
        }
    }

    enum DateStyle { case none, date, time, dateTime }

    /// What a number format shows: `d`, `m`, `y` make a date, `h`, `s` a time. Text in quotes and [colours] don't count.
    static func dateStyle(format: String) -> DateStyle {
        var plain = format.lowercased()
        for pattern in ["\"[^\"]*\"", "\\\\.", "\\[(?!h+\\]|m+\\]|s+\\])[^\\]]*\\]", "general"] {
            plain = plain.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        let time = plain.contains("h") || plain.contains("s")
        let date = plain.contains("d") || plain.contains("y") || (plain.contains("m") && !time)
        return date && time ? .dateTime : date ? .date : time ? .time : .none
    }

    private final class Styles: Reader {
        private var custom: [Int: String] = [:], styles: [DateStyle] = [], inCells = false
        static func parse(_ data: Data) -> [DateStyle] {
            let reader = Styles()
            reader.run(data)
            return reader.styles
        }
        override func start(_ name: String, _ a: [String: String]) {
            if name == "numFmt", let id = a["numFmtId"].flatMap(Int.init) { custom[id] = a["formatCode"] ?? "" }
            if name == "cellXfs" { inCells = true }
            guard name == "xf", inCells else { return }
            let id = a["numFmtId"].flatMap(Int.init) ?? 0
            if let format = custom[id] { styles.append(WorkbookReader.dateStyle(format: format)) }
            else {
                switch id {
                case 14...17, 27...31, 36, 50...58: styles.append(.date)
                case 18...21, 32...35, 45...47: styles.append(.time)
                case 22: styles.append(.dateTime)
                default: styles.append(.none)
                }
            }
        }
        override func end(_ name: String) { if name == "cellXfs" { inCells = false } }
    }

    private final class Cells: Reader {
        private(set) var rows: [[String]] = []
        private let shared: [String], dateStyles: [DateStyle], base1904: Bool
        private let decimal: String
        private let formatters: [DateFormatter]
        private var row: [String] = [], column = 0, type = "", style = 0, value = "", inPhonetic = false

        init(shared: [String], dateStyles: [DateStyle], base1904: Bool, locale: Locale) {
            self.shared = shared
            self.dateStyles = dateStyles
            self.base1904 = base1904
            decimal = locale.decimalSeparator ?? "."
            formatters = ["yMMdd", "Hms", "yMMddHms"].map { template in
                let f = DateFormatter()
                f.locale = locale
                f.timeZone = TimeZone(identifier: "UTC")
                f.calendar = Calendar(identifier: .gregorian)
                f.setLocalizedDateFormatFromTemplate(template)
                return f
            }
        }

        override func start(_ name: String, _ a: [String: String]) {
            switch name {
            case "row":
                row = []
                column = 0
                // Rows without cells are not in the file.
                if let r = a["r"].flatMap(Int.init), r <= 1_048_576 { while rows.count < r - 1 { rows.append([]) } }
            case "c":
                if let ref = a["r"] { column = Self.index(ref) }
                type = a["t"] ?? "n"
                style = a["s"].flatMap(Int.init) ?? 0
                value = ""
            case "v", "t": text = ""
            case "rPh": inPhonetic = true
            default: break
            }
        }

        override func end(_ name: String) {
            switch name {
            case "v": value = text
            case "t": if !inPhonetic { value += text }
            case "rPh": inPhonetic = false
            case "c":
                while row.count < min(column, 16_384) { row.append("") }
                row.append(shown)
                column += 1
            case "row":
                while row.last?.isEmpty == true { row.removeLast() }
                rows.append(row)
            default: break
            }
        }

        private var shown: String {
            switch type {
            case "s": return Int(value).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? ""
            case "b": return value == "1" ? "TRUE" : "FALSE"
            case "n":
                guard let number = Double(value) else { return value }
                let kind = dateStyles.indices.contains(style) ? dateStyles[style] : .none
                if kind != .none, number >= 0, number < 2_958_466 { return date(number, kind) }
                // 15 digits is what Excel itself keeps: 0.30000000000000004 → 0.3
                return String(format: "%.15g", number).replacingOccurrences(of: ".", with: decimal)
            default: return value // formula text, error, inline string, ISO date
            }
        }

        private func date(_ number: Double, _ kind: DateStyle) -> String {
            // Day 0 is 30 Dec 1899 (Excel believes in a 29 Feb 1900), or 1 Jan 1904 in old Mac files.
            let epoch = base1904 ? -2_082_844_800.0 : -2_209_161_600.0
            let moment = Date(timeIntervalSince1970: epoch + (number * 86_400).rounded())
            return formatters[kind == .date ? 0 : kind == .time ? 1 : 2].string(from: moment)
        }

        /// "C7" → 2
        private static func index(_ ref: String) -> Int {
            ref.unicodeScalars.prefix { $0.value >= 65 && $0.value <= 90 }.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
        }
    }
}
