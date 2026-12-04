import AppKit
import Foundation

public enum ClipboardMode: String, Sendable {
    case copy
    case cut
}

public protocol PasteboardProvider: Sendable {
    func writeFileURLs(_ urls: [URL])
    func readFileURLs() -> [URL]
    func writeString(_ string: String)
}

public struct SystemPasteboardProvider: PasteboardProvider {
    public init() {}

    public func writeFileURLs(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    public func readFileURLs() -> [URL] {
        let pb = NSPasteboard.general
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        return (pb.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    }

    public func writeString(_ string: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(string, forType: .string)
    }
}

@MainActor
public final class ClipboardManager: ObservableObject {
    @Published public private(set) var mode: ClipboardMode = .copy
    @Published public private(set) var cutItemURLs: Set<URL> = []
    @Published public private(set) var stagedURLs: [URL] = []

    private let pasteboard: PasteboardProvider

    public init(pasteboard: PasteboardProvider = SystemPasteboardProvider()) {
        self.pasteboard = pasteboard
    }

    public func copy(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        mode = .copy
        cutItemURLs = []
        stagedURLs = urls
        pasteboard.writeFileURLs(urls)
    }

    public func cut(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        mode = .cut
        cutItemURLs = Set(urls.map { $0.standardizedFileURL })
        stagedURLs = urls
        pasteboard.writeFileURLs(urls)
    }

    public func clearCutState() {
        mode = .copy
        cutItemURLs = []
    }

    public func isCut(_ url: URL) -> Bool {
        mode == .cut && cutItemURLs.contains(url.standardizedFileURL)
    }

    public func itemsForPaste() -> (urls: [URL], isCut: Bool) {
        let pbURLs = pasteboard.readFileURLs()
        if mode == .cut && !cutItemURLs.isEmpty {
            let cutSet = cutItemURLs
            let pbSet = Set(pbURLs.map { $0.standardizedFileURL })
            if pbSet == cutSet || pbURLs.isEmpty {
                return (stagedURLs, true)
            }
        }
        if !pbURLs.isEmpty {
            return (pbURLs, false)
        }
        return (stagedURLs, mode == .cut)
    }

    public func copyPaths(_ urls: [URL], quoted: Bool = false) {
        guard !urls.isEmpty else { return }
        let paths = urls.map { url -> String in
            let p = url.path
            if quoted && p.contains(" ") {
                return "\"\(p)\""
            }
            return p
        }.joined(separator: "\n")
        pasteboard.writeString(paths)
    }
}
