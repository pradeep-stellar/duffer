import Foundation

public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case listItem(indent: Int, ordered: Bool, text: String)
    case quote(String)
    case code(String)
    case rule
    case paragraph(String)
    case table(header: [String], rows: [[String]])
}

/// Block-level Markdown splitter; `MarkdownHTML` renders the blocks.
/// shortcut: no setext headings, indented code, list-item continuation lines or nested quotes; upgrade to a real parser if needed.
public enum MarkdownBlocks {
    public static func parse(_ source: String) -> [MarkdownBlock] {
        let lines = source.components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?
        var lastWasQuote = false
        var i = 0

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))); paragraph = [] }
        }

        while i < lines.count {
            let raw = lines[i]
            let line = raw.trimmingCharacters(in: .whitespaces)
            i += 1
            let wasQuote = lastWasQuote
            lastWasQuote = false

            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))); code = nil }
                else { flush(); code = [] }
            } else if code != nil {
                code?.append(raw)
            } else if line.isEmpty {
                flush()
            } else if line.range(of: #"^([-*_])\1{2,}$"#, options: .regularExpression) != nil {
                flush(); blocks.append(.rule)
            } else if let m = line.firstMatch(#"^(#{1,6})\s+(.*?)(\s+#+)?$"#) {
                flush(); blocks.append(.heading(level: m[1].count, text: m[2]))
            } else if let m = raw.firstMatch(#"^(\s*)([-*+]|\d+[.)])\s+(.*)$"#) {
                flush()
                let indent = m[1].reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
                blocks.append(.listItem(indent: indent, ordered: m[2].first!.isNumber, text: m[3]))
            } else if line.hasPrefix(">") {
                flush()
                let text = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                if wasQuote, case .quote(let prev)? = blocks.last {
                    blocks[blocks.count - 1] = .quote(prev + " " + text)
                } else {
                    blocks.append(.quote(text))
                }
                lastWasQuote = true
            } else if line.contains("|"), i < lines.count, isTableSeparator(lines[i]) {
                flush()
                let header = cells(line)
                i += 1
                var rows: [[String]] = []
                while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(cells(lines[i])); i += 1
                }
                blocks.append(.table(header: header, rows: rows))
            } else {
                paragraph.append(line)
            }
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces)
            .range(of: #"^\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?$"#, options: .regularExpression) != nil
    }

    private static func cells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

extension String {
    /// Capture groups of the first match, index 0 being the whole match ("" for unmatched groups).
    func firstMatch(_ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: self).map { String(self[$0]) } ?? "" }
    }
}
