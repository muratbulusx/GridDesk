import Foundation

/// Reads and writes delimited text (CSV, TSV).
public enum DelimitedText {
    /// Decodes a text file whose encoding nobody wrote down: byte order marks first, then UTF-8, then the
    /// Windows code page of `locale` (Turkish letters in old CSV files are Windows-1254).
    public static func decode(_ data: Data, locale: Locale = .current) -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16) ?? ""
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        let turkish = ["tr", "az"].contains(locale.language.languageCode?.identifier ?? "")
        let encoding: String.Encoding = turkish ? .windowsCP1254 : .windowsCP1252
        return String(data: data, encoding: encoding) ?? String(decoding: data, as: UTF8.self)
    }

    /// The character that separates columns: the one the first lines agree on, outside quotes.
    public static func detectDelimiter(_ text: String) -> Character {
        var counts: [Character: [Int]] = [:]
        let candidates: [Character] = [";", ",", "\t", "|"]
        var quoted = false, line: [Character: Int] = [:], lines = 0
        func endLine() {
            for c in candidates { counts[c, default: []].append(line[c] ?? 0) }
            line = [:]
            lines += 1
        }
        var fieldStart = true // a quote further on is just a character: 5" pipe
        for c in text {
            defer { fieldStart = c.isNewline || candidates.contains(c) }
            if c == "\"", quoted || fieldStart { quoted.toggle() }
            else if !quoted, c.isNewline { endLine(); if lines == 20 { break } }
            else if !quoted, candidates.contains(c) { line[c, default: 0] += 1 }
        }
        if !line.isEmpty { endLine() }
        // Best: present in every line, equally often. Commas inside "12,5" vary from line to line.
        func score(_ c: Character) -> (Int, Int) {
            let n = counts[c] ?? []
            let filled = n.filter { $0 > 0 }
            guard let first = filled.first else { return (0, 0) }
            let steady = filled.allSatisfy { $0 == first } ? 1 : 0
            return (filled.count * 2 + steady * n.count, first)
        }
        return candidates.max { score($0) < score($1) }.flatMap { score($0).0 > 0 ? $0 : nil } ?? ","
    }

    public static func parse(_ text: String, delimiter: Character? = nil) -> [[String]] {
        let separator = delimiter ?? detectDelimiter(text)
        var rows: [[String]] = [], row: [String] = [], field = ""
        var quoted = false, wasQuoted = false
        var characters = text.makeIterator()
        var pending = characters.next()
        func endField() { row.append(field); field = ""; wasQuoted = false }
        func endRow() { endField(); rows.append(row); row = [] }
        while let c = pending {
            pending = characters.next()
            if quoted {
                if c != "\"" { field.append(c) }
                else if pending == "\"" { field.append(c); pending = characters.next() }
                else { quoted = false }
            } else if c == "\"", field.isEmpty, !wasQuoted { quoted = true; wasQuoted = true }
            else if c == separator { endField() }
            else if c.isNewline { endRow() } // "\r\n" is one Character
            else { field.append(c) }
        }
        if !field.isEmpty || !row.isEmpty || wasQuoted { endRow() }
        return rows
    }

    /// CSV with a byte order mark, so that Excel reads the letters correctly.
    public static func csv(_ rows: [[String]], delimiter: Character = ",") -> Data {
        let special: Set<Character> = [delimiter, "\"", "\n", "\r", "\r\n"]
        let lines = rows.map { row in
            row.map { field in
                field.contains(where: special.contains) ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
            }.joined(separator: String(delimiter))
        }
        return Data([0xEF, 0xBB, 0xBF]) + Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }
}

/// Writes a plain Excel workbook with one sheet.
public enum Workbook {
    /// A number as written in `locale` ("1.234,5" in Turkish), or nil when it should stay text: anything with
    /// leading zeros (phone numbers, codes) or more digits than Excel can hold.
    public static func number(_ field: String, locale: Locale = .current) -> Double? {
        let text = field.trimmingCharacters(in: .whitespaces)
        let digits = text.filter(\.isNumber)
        guard !digits.isEmpty, digits.count <= 15, text.allSatisfy(\.isASCII) else { return nil }
        let unsigned = text.hasPrefix("-") ? String(text.dropFirst()) : text
        let decimal = locale.decimalSeparator ?? ".", grouping = locale.groupingSeparator ?? ","
        func plain(_ separator: String) -> Double? {
            let parts = unsigned.components(separatedBy: separator)
            guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
            if parts[0].count > 1, parts[0].hasPrefix("0") { return nil }
            return Double(parts.joined(separator: "."))
        }
        var value: Double?
        if unsigned.contains(grouping) {
            let whole = unsigned.components(separatedBy: decimal)[0].components(separatedBy: grouping)
            let grouped = whole.count > 1 && (1...3).contains(whole[0].count) && whole.dropFirst().allSatisfy { $0.count == 3 }
            if grouped, !whole[0].hasPrefix("0") {
                let joined = unsigned.replacingOccurrences(of: grouping, with: "").replacingOccurrences(of: decimal, with: ".")
                value = joined.allSatisfy({ $0.isNumber || $0 == "." }) ? Double(joined) : nil
            }
        } else {
            value = plain(decimal)
        }
        return value.map { text.hasPrefix("-") ? -$0 : $0 }
    }

    /// "A", "Z", "AA"… for 0, 25, 26…
    static func column(_ index: Int) -> String {
        var n = index + 1, name = ""
        while n > 0 {
            name = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + name
            n = (n - 1) / 26
        }
        return name
    }

    private static func escaped(_ text: String) -> String {
        // Control characters are not allowed in XML at all.
        let legal = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" || $0 == "\t" }))
        return legal.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func sheetXML(_ rows: [[String]], locale: Locale) -> String {
        var widths: [Int] = []
        var body = ""
        for (r, row) in rows.enumerated() {
            body += "<row r=\"\(r + 1)\">"
            for (c, field) in row.enumerated() {
                if c == widths.count { widths.append(8) }
                widths[c] = max(widths[c], min(60, field.count + 2))
                guard !field.isEmpty else { continue }
                let ref = column(c) + String(r + 1)
                if let value = number(field, locale: locale) {
                    body += "<c r=\"\(ref)\"><v>\(value)</v></c>"
                } else {
                    body += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escaped(field))</t></is></c>"
                }
            }
            body += "</row>"
        }
        let columns = widths.enumerated().map { "<col min=\"\($0.offset + 1)\" max=\"\($0.offset + 1)\" width=\"\($0.element)\" customWidth=\"1\"/>" }
        let cols = columns.isEmpty ? "" : "<cols>\(columns.joined())</cols>"
        return xmlHeader + "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">\(cols)<sheetData>\(body)</sheetData></worksheet>"
    }

    private static let xmlHeader = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

    public static func write(_ rows: [[String]], sheetName: String, to destination: URL, locale: Locale = .current) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("griddesk-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        // Excel refuses these characters in a sheet name, and names over 31 characters.
        let name = String(sheetName.map { "[]:*?/\\'".contains($0) ? " " : $0 }.prefix(31)).trimmingCharacters(in: .whitespaces)
        let title = escaped(name.isEmpty ? "Sheet1" : name).replacingOccurrences(of: "\"", with: "&quot;")
        let package = "http://schemas.openxmlformats.org/package/2006", office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let main = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        let parts = [
            "[Content_Types].xml": "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"\(main).sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"\(main).worksheet+xml\"/></Types>",
            "_rels/.rels": "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>",
            "xl/workbook.xml": "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"\(office)\"><sheets><sheet name=\"\(title)\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels": "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>",
        ]
        func put(_ path: String, _ xml: String) throws {
            let file = root.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(xml.utf8).write(to: file)
        }
        for (path, xml) in parts { try put(path, xmlHeader + xml) }
        try put("xl/worksheets/sheet1.xml", sheetXML(rows, locale: locale))
        try? fm.removeItem(at: destination)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-q", "-X", "-r", destination.path, "[Content_Types].xml", "_rels", "xl"]
        zip.currentDirectoryURL = root
        zip.standardOutput = FileHandle.nullDevice
        zip.standardError = FileHandle.nullDevice
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw FileOpError.toolFailed("zip \(zip.terminationStatus)") }
    }
}
