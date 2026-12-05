import Foundation

/// Splits CSV/TSV text into rows of fields. Handles quoted fields, doubled quotes and CRLF.
public enum DelimitedText {
    public static func parse(_ text: String, delimiter: Character = ",") -> [[String]] {
        let chars = Array(text)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else {
                    field.append(c)
                }
            } else if c == "\"" {
                inQuotes = true
            } else if c == delimiter {
                row.append(field); field = ""
            } else if c.isNewline {
                row.append(field); rows.append(row); row = []; field = ""
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}

/// Classic `hexdump -C`-style view of the first bytes of a file.
public enum HexDump {
    public static func format(_ data: Data, limit: Int = 1024) -> String {
        let bytes = Array(data.prefix(limit))
        var lines: [String] = []
        for start in stride(from: 0, to: bytes.count, by: 16) {
            let chunk = bytes[start..<min(start + 16, bytes.count)]
            let hex = chunk.map { String(format: "%02X", $0) }.joined(separator: " ")
            let ascii = chunk.map { (0x20...0x7E).contains($0) ? Character(UnicodeScalar($0)) : "." }
            lines.append(String(format: "%08X  ", start) + hex.padding(toLength: 47, withPad: " ", startingAt: 0) + " " + String(ascii))
        }
        return lines.joined(separator: "\n")
    }
}
