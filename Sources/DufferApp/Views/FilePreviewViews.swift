import AppKit
import CoreText
import DufferCore
import SwiftUI

/// Plain text with syntax colours, or a hex dump when the bytes are not UTF-8 text.
struct TextFilePreviewView: View {
    let url: URL
    let family: SyntaxHighlighter.Family?
    @State private var content: LoadedText?

    enum LoadedText: Sendable {
        case text(String)
        case hex(String)
        case message(String)
    }

    var body: some View {
        Group {
            switch content {
            case .text(let text)?:
                SourceTextView(text: text, family: family)
            case .hex(let dump)?:
                ScrollView([.vertical, .horizontal]) {
                    Text(dump)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .textSelection(.enabled)
                }
            case .message(let text)?:
                Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            case nil:
                EmptyView()
            }
        }
        .task(id: url) {
            content = nil
            content = Self.load(url)
        }
    }

    static func load(_ url: URL) -> LoadedText {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .message("(Unable to read file)") }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 16_384)) ?? Data()
        if !data.contains(0) {
            // The 16 KB cut can split a UTF-8 character; drop up to 3 trailing bytes and retry.
            for trim in 0...min(3, data.count) {
                if let text = String(data: data.dropLast(trim), encoding: .utf8) { return .text(text) }
            }
        }
        return .hex(HexDump.format(data))
    }
}

private struct SourceTextView: NSViewRepresentable {
    let text: String
    let family: SyntaxHighlighter.Family?

    final class Coordinator {
        var shown: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.drawsBackground = false
            view.textContainerInset = NSSize(width: 8, height: 8)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, context.coordinator.shown != text else { return }
        context.coordinator.shown = text
        view.textStorage?.setAttributedString(Self.highlighted(text, family: family))
    }

    private static func highlighted(_ text: String, family: SyntaxHighlighter.Family?) -> NSAttributedString {
        let base = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.labelColor
        ])
        guard let family else { return base }
        for token in SyntaxHighlighter.tokens(in: text, family: family) {
            switch token.kind {
            case .keyword:
                base.addAttributes([.foregroundColor: NSColor.systemPurple,
                                    .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)], range: token.range)
            case .string: base.addAttribute(.foregroundColor, value: NSColor.systemRed, range: token.range)
            case .comment: base.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: token.range)
            case .number: base.addAttribute(.foregroundColor, value: NSColor.systemBlue, range: token.range)
            case .tag: base.addAttribute(.foregroundColor, value: NSColor.systemTeal, range: token.range)
            }
        }
        return base
    }
}

/// CSV and TSV as a grid: first 200 rows and 30 columns.
struct DelimitedPreviewView: View {
    let url: URL
    let delimiter: Character
    @State private var rows: [[String]] = []

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell)
                                .font(.system(size: 11, weight: index == 0 ? .semibold : .regular))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .task(id: url) {
            rows = Self.load(url, delimiter: delimiter)
        }
    }

    static func load(_ url: URL, delimiter: Character) -> [[String]] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let text = String(decoding: (try? handle.read(upToCount: 262_144)) ?? Data(), as: UTF8.self)
        let parsed = Array(DelimitedText.parse(text, delimiter: delimiter).prefix(200))
        let width = min(30, parsed.map(\.count).max() ?? 0)
        return parsed.map { row in
            (0..<width).map { $0 < row.count ? row[$0] : "" }
        }
    }
}

/// Font files: family and style names, with sample glyphs at two sizes.
struct FontPreviewView: View {
    let url: URL
    @State private var faces: [FontFace] = []

    struct FontFace: Identifiable {
        let id = UUID()
        let name: String
        let font: NSFont

        func font(size: CGFloat) -> Font {
            Font(NSFont(descriptor: font.fontDescriptor, size: size) ?? font)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(faces) { face in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(face.name).font(.caption).foregroundStyle(.secondary)
                        Text("Aa Bb Cc Dd Ee 0123456789").font(face.font(size: 28))
                        Text("The quick brown fox jumps over the lazy dog").font(face.font(size: 14))
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .task(id: url) {
            faces = Self.load(url)
        }
    }

    static func load(_ url: URL) -> [FontFace] {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else { return [] }
        return descriptors.prefix(20).compactMap { descriptor in
            guard let font = NSFont(descriptor: descriptor, size: 28) else { return nil }
            let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String ?? ""
            let style = CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) as? String ?? ""
            let name = [family, style].filter { !$0.isEmpty }.joined(separator: " — ")
            return FontFace(name: name, font: font)
        }
    }
}

/// Table of contents for ZIP and TAR archives: first 1000 entries.
struct ArchiveListingView: View {
    let url: URL
    @State private var entries: [ArchiveService.ArchiveEntry] = []

    private static let sizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(entries.count) entries")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(entries.prefix(1000).enumerated()), id: \.offset) { _, entry in
                        HStack(spacing: 6) {
                            Image(systemName: entry.isDirectory ? "folder" : "doc")
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                            Text(entry.path)
                                .font(.system(size: 11, design: .monospaced))
                            if !entry.isDirectory {
                                Text(Self.sizeFormatter.string(fromByteCount: entry.size))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
        }
        .padding(8)
        .task(id: url) {
            entries = (try? await ArchiveService().entries(in: url)) ?? []
        }
    }
}
