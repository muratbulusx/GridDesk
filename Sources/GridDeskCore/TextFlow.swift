import Foundation

/// Puts text back together that was cut into printed lines, such as the text of a PDF page.
public enum TextFlow {
    /// Ranges (UTF-16, as in NSString) of line breaks inside a paragraph, and what belongs in their place:
    /// a space, or nothing where a word was hyphenated.
    public static func softBreaks(in text: String) -> [(range: NSRange, replacement: String)] {
        let string = text as NSString
        var lines: [NSRange] = [], start = 0
        for i in 0..<string.length where string.character(at: i) == 10 {
            lines.append(NSRange(location: start, length: i - start))
            start = i + 1
        }
        lines.append(NSRange(location: start, length: string.length - start))
        let longest = lines.map(\.length).max() ?? 0
        guard longest > 30 else { return [] } // no running text, e.g. a form or a table

        // In running text most lines end in the middle of a sentence. Where they don't, every line stands alone.
        let filled = lines.map { string.substring(with: $0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let sentences = filled.filter { ".!?:;".contains($0.last!) }.count
        let separateLines = sentences * 2 > filled.count

        var breaks: [(NSRange, String)] = []
        for (line, next) in zip(lines, lines.dropFirst()) {
            let a = string.substring(with: line).trimmingCharacters(in: .whitespaces)
            let b = string.substring(with: next).trimmingCharacters(in: .whitespaces)
            guard let last = a.last, let first = b.first else { continue }
            // A line was only cut if the next word didn't fit any more; otherwise it ended on purpose.
            let word = b.prefix { !$0.isWhitespace }.count
            guard Double(line.length + 1 + word) > Double(longest) * 0.85, !startsItem(b) else { continue }
            let hyphenated = last == "-" && first.isLowercase && a.dropLast().last?.isLetter == true
            if !hyphenated, ".!?:;".contains(last), !first.isLowercase, separateLines || Double(line.length) < Double(longest) * 0.9 { continue }
            let gap = NSRange(location: line.location + line.length, length: 1)
            breaks.append(hyphenated ? (NSRange(location: gap.location - 1, length: 2), "") : (gap, " "))
        }
        return breaks
    }

    /// "•", "-", "1.", "a)" begin a list item, not the rest of a sentence.
    private static func startsItem(_ line: String) -> Bool {
        line.range(of: "^([•▪◦‣·–—*-]\\s|\\(?[0-9]{1,3}[.)]\\s|\\(?[A-Za-zÇĞİÖŞÜçğıöşü][.)]\\s)", options: .regularExpression) != nil
    }
}
