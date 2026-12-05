import AVKit
import DufferCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct PreviewPaneView: View {
    let item: FileItem?
    @State private var extraRows: [(label: String, value: String)] = []

    private static let byteFormatter: ByteCountFormatter = {
        let bf = ByteCountFormatter()
        bf.countStyle = .file
        return bf
    }()

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        return df
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Preview")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            if let item {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        previewContent(for: item)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 180, maxHeight: 320)
                            .background(Color(nsColor: .textBackgroundColor))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                            )

                        Text(item.name)
                            .font(.system(size: 13, weight: .semibold))
                            .textSelection(.enabled)

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            metadataRow("Kind", item.localizedTypeDescription)
                            if let size = item.size {
                                metadataRow("Size", Self.byteFormatter.string(fromByteCount: size))
                            }
                            if let modified = item.dateModified {
                                metadataRow("Modified", Self.dateFormatter.string(from: modified))
                            }
                            if let created = item.dateCreated {
                                metadataRow("Created", Self.dateFormatter.string(from: created))
                            }
                            metadataRow("Permissions", item.formattedPermissions)
                            metadataRow("Path", item.url.path)
                            ForEach(Array(extraRows.enumerated()), id: \.offset) { _, row in
                                metadataRow(row.label, row.value)
                            }
                        }
                    }
                    .padding(12)
                }
            } else {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 32))
                        .foregroundStyle(.tertiary)
                    Text("Select a file to preview")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 240, idealWidth: 280, maxWidth: 380)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: item?.url) {
            extraRows = []
            if let item { extraRows = await PreviewMetadata.rows(for: item) }
        }
    }

    /// Picks the most specific viewer for the file; anything without one goes to Quick Look.
    @ViewBuilder
    private func previewContent(for item: FileItem) -> some View {
        let ext = item.fileExtension.lowercased()
        let type = item.contentType
        if item.isFolderContainer {
            VStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                    .resizable()
                    .frame(width: 72, height: 72)
                Text("Folder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if ["html", "htm", "xhtml", "svg"].contains(ext) {
            WebPagePreviewView(url: item.url)
        } else if let type, type.conforms(to: .image) {
            if let nsImage = NSImage(contentsOf: item.url) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(8)
            } else {
                fallbackIcon(for: item)
            }
        } else if let type, type.conforms(to: .pdf) {
            PDFKitPreviewView(url: item.url)
        } else if let type, (type.conforms(to: .movie) || type.conforms(to: .audio)) {
            AVPlayerPreviewView(url: item.url)
        } else if ArchiveService.isPreviewableArchive(item.url) {
            ArchiveListingView(url: item.url)
        } else if ["md", "markdown"].contains(ext) {
            MarkdownPreviewView(url: item.url)
        } else if let type, type.conforms(to: .font) || ["ttf", "otf", "ttc"].contains(ext) {
            FontPreviewView(url: item.url)
        } else if ["csv", "tsv"].contains(ext) {
            DelimitedPreviewView(url: item.url, delimiter: ext == "tsv" ? "\t" : ",")
        } else if isLikelyTextFile(item) {
            TextFilePreviewView(url: item.url, family: SyntaxHighlighter.family(forExtension: ext))
        } else if type == nil || type?.identifier.hasPrefix("dyn.") == true || type == .data {
            // Unknown type: TextFilePreviewView shows UTF-8 text as text and anything else as hex.
            TextFilePreviewView(url: item.url, family: nil)
        } else {
            QuickLookPreviewView(url: item.url)
        }
    }

    private func fallbackIcon(for item: FileItem) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 80, height: 80)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func isLikelyTextFile(_ item: FileItem) -> Bool {
        if let utType = item.contentType,
           (utType.conforms(to: .text) || utType.conforms(to: .sourceCode) || utType.conforms(to: .json) || utType.conforms(to: .xml) || utType.conforms(to: .yaml)) {
            return true
        }
        let textExts: Set<String> = ["txt", "md", "markdown", "swift", "rs", "ts", "tsx", "js", "jsx", "py", "json", "yaml", "yml", "toml", "sh", "zsh", "css", "html", "xml", "log", "gitignore", "env"]
        return textExts.contains(item.fileExtension.lowercased())
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11.5))
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }
}

private struct PDFKitPreviewView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(url: url)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document?.documentURL != url {
            nsView.document = PDFDocument(url: url)
        }
    }
}

private struct AVPlayerPreviewView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = AVPlayer(url: url)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.player = AVPlayer(url: url)
    }
}
