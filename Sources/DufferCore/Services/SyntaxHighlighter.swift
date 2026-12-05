import Foundation

/// Regex-based colouring for previews: strings, comments, numbers, keywords and tags. Not a parser.
/// shortcut: no multi-line strings or heredocs; colours are approximate outside the listed extensions.
public enum SyntaxHighlighter {
    public enum Family: Sendable { case clike, hash, json, markup }
    public enum Kind: Sendable { case keyword, string, comment, number, tag }
    public struct Token: Equatable, Sendable {
        public let range: NSRange
        public let kind: Kind
    }

    public static func family(forExtension ext: String) -> Family? {
        switch ext.lowercased() {
        case "swift", "c", "h", "cc", "cpp", "cxx", "hpp", "m", "mm", "java", "js", "jsx", "mjs",
             "ts", "tsx", "go", "rs", "kt", "cs", "css", "scss", "php", "dart", "zig":
            return .clike
        case "py", "rb", "sh", "zsh", "bash", "fish", "pl", "r", "yaml", "yml", "toml", "ini", "conf", "cfg", "env", "mk":
            return .hash
        case "json": return .json
        case "xml", "plist", "xsd": return .markup
        default: return nil
        }
    }

    private static let word = #"\b[A-Za-z_]\w*\b"#
    private static let string = #""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'"#
    private static let number = #"\b(?:0[xX][0-9A-Fa-f_]+|\d[\d_]*(?:\.\d+)?)\b"#

    private static let clikeKeywords: Set<String> = [
        "let", "var", "const", "func", "function", "fn", "class", "struct", "enum", "protocol", "interface", "type",
        "import", "from", "package", "use", "mod", "pub", "impl", "return", "if", "else", "for", "while", "do",
        "switch", "case", "default", "break", "continue", "guard", "try", "catch", "throw", "throws", "async", "await",
        "public", "private", "internal", "static", "final", "override", "new", "extends", "implements", "self",
        "this", "super", "true", "false", "nil", "null", "none", "undefined", "void", "int", "string", "bool"
    ]
    private static let hashKeywords: Set<String> = [
        "def", "class", "import", "from", "return", "if", "elif", "else", "for", "while", "in", "try", "except",
        "finally", "with", "as", "lambda", "pass", "yield", "raise", "None", "True", "False", "and", "or", "not",
        "async", "await", "self", "end", "do", "then", "fi", "export", "local", "true", "false", "null"
    ]
    private static let jsonKeywords: Set<String> = ["true", "false", "null"]

    public static func tokens(in text: String, family: Family) -> [Token] {
        // A nil kind marks identifier rules, which only count when they are keywords.
        let rules: [(Kind?, String)]
        let keywords: Set<String>
        switch family {
        case .clike:
            rules = [(.comment, #"//[^\n]*|/\*[\s\S]*?\*/"#), (.string, string + #"|`[^`\n]*`"#), (.number, number), (nil, word)]
            keywords = clikeKeywords
        case .hash:
            rules = [(.comment, #"#[^\n]*"#), (.string, string), (.number, number), (nil, word)]
            keywords = hashKeywords
        case .json:
            rules = [(.string, #""(?:\\.|[^"\\\n])*""#), (.number, #"-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#), (nil, word)]
            keywords = jsonKeywords
        case .markup:
            rules = [(.comment, #"<!--[\s\S]*?-->"#), (.tag, #"</?[A-Za-z][^>]*>"#)]
            keywords = []
        }

        let regex = try! NSRegularExpression(pattern: rules.map { "(\($0.1))" }.joined(separator: "|"))
        let ns = text as NSString
        var out: [Token] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            // Capture group i+1 belongs to rule i; the first group that matched decides the kind.
            for (i, rule) in rules.enumerated() where match.range(at: i + 1).location != NSNotFound {
                let range = match.range(at: i + 1)
                if let kind = rule.0 {
                    out.append(Token(range: range, kind: kind))
                } else if keywords.contains(ns.substring(with: range)) {
                    out.append(Token(range: range, kind: .keyword))
                }
                break
            }
        }
        return out
    }
}
