import Foundation

/// Renders Markdown to a self-contained HTML page. Raw HTML in the source is escaped, only
/// http/https/mailto links and http/https images are emitted, and the page CSP forbids scripts.
public enum MarkdownHTML {
    public static func page(_ source: String) -> String {
        """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: http:; style-src 'unsafe-inline'">
        <style>\(css)</style></head><body>\(body(source))</body></html>
        """
    }

    public static func body(_ source: String) -> String {
        var out = ""
        var openLists: [(indent: Int, tag: String)] = []

        func closeLists(downTo indent: Int = -1) {
            while let last = openLists.last, last.indent > indent {
                out += "</\(last.tag)>"; openLists.removeLast()
            }
        }

        for block in MarkdownBlocks.parse(source) {
            if case .listItem(let indent, let ordered, let text) = block {
                let tag = ordered ? "ol" : "ul"
                closeLists(downTo: indent)
                if let last = openLists.last, last.indent == indent, last.tag != tag { closeLists(downTo: indent - 1) }
                if openLists.last?.indent != indent {
                    out += "<\(tag)>"; openLists.append((indent, tag))
                }
                out += "<li>\(task(text))</li>"
                continue
            }
            closeLists()
            switch block {
            case .heading(let level, let text): out += "<h\(level)>\(inline(text))</h\(level)>"
            case .quote(let text): out += "<blockquote>\(inline(text))</blockquote>"
            case .code(let text): out += "<pre><code>\(escape(text))</code></pre>"
            case .rule: out += "<hr>"
            case .paragraph(let text): out += "<p>\(inline(text))</p>"
            case .table(let header, let rows):
                out += "<table><thead><tr>" + header.map { "<th>\(inline($0))</th>" }.joined() + "</tr></thead><tbody>"
                out += rows.map { "<tr>" + $0.map { "<td>\(inline($0))</td>" }.joined() + "</tr>" }.joined()
                out += "</tbody></table>"
            case .listItem: break
            }
        }
        closeLists()
        return out
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func task(_ text: String) -> String {
        if text.hasPrefix("[ ] ") { return "☐ " + inline(String(text.dropFirst(4))) }
        if text.lowercased().hasPrefix("[x] ") { return "☑ " + inline(String(text.dropFirst(4))) }
        return inline(text)
    }

    static func inline(_ s: String) -> String {
        var codes: [String] = []
        var t = replace(#"`([^`]+)`"#, in: s) { g in codes.append(escape(g[1])); return "\u{1}\(codes.count - 1)\u{1}" }
        t = escape(t)
        t = replace(#"!\[([^\]]*)\]\(([^)\s]+)(?:\s+&quot;.*?&quot;)?\)"#, in: t) { g in
            isSafe(g[2], schemes: ["http", "https"]) ? "<img alt=\"\(g[1])\" src=\"\(g[2])\">" : g[1]
        }
        t = replace(#"\[([^\]]+)\]\(([^)\s]+)(?:\s+&quot;.*?&quot;)?\)"#, in: t) { g in
            isSafe(g[2], schemes: ["http", "https", "mailto"]) ? "<a href=\"\(g[2])\">\(g[1])</a>" : g[1]
        }
        t = replace(#"\*\*(.+?)\*\*|__(.+?)__"#, in: t) { "<strong>\($0[1] + $0[2])</strong>" }
        t = replace(#"\*(.+?)\*|(?<!\w)_(.+?)_(?!\w)"#, in: t) { "<em>\($0[1] + $0[2])</em>" }
        t = replace(#"~~(.+?)~~"#, in: t) { "<del>\($0[1])</del>" }
        return replace("\u{1}(\\d+)\u{1}", in: t) { "<code>\(codes[Int($0[1])!])</code>" }
    }

    private static func isSafe(_ url: String, schemes: Set<String>) -> Bool {
        let decoded = url.replacingOccurrences(of: "&amp;", with: "&")
        guard let scheme = URL(string: decoded)?.scheme?.lowercased() else { return false }
        return schemes.contains(scheme)
    }

    private static func replace(_ pattern: String, in s: String, _ f: ([String]) -> String) -> String {
        let re = try! NSRegularExpression(pattern: pattern)
        var out = s
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            let groups = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
            out.replaceSubrange(Range(m.range, in: out)!, with: f(groups))
        }
        return out
    }

    private static let css = """
    body{font:13px -apple-system,Helvetica,sans-serif;line-height:1.5;margin:10px 12px;word-wrap:break-word}
    h1,h2{border-bottom:1px solid rgba(128,128,128,.3);padding-bottom:.2em}
    h1{font-size:1.7em}h2{font-size:1.4em}h3{font-size:1.2em}h4,h5,h6{font-size:1em}
    code{font:12px Menlo,monospace;background:rgba(128,128,128,.18);border-radius:3px;padding:1px 4px}
    pre{background:rgba(128,128,128,.14);border-radius:6px;padding:8px;overflow-x:auto}
    pre code{background:none;padding:0}
    blockquote{margin:8px 0;padding:0 10px;border-left:3px solid rgba(128,128,128,.5);color:gray}
    table{border-collapse:collapse}th,td{border:1px solid rgba(128,128,128,.4);padding:4px 8px}
    img{max-width:100%}hr{border:0;border-top:1px solid rgba(128,128,128,.4)}
    a{color:#0a84ff}
    """
}
