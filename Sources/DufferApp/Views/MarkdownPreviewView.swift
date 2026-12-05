import AppKit
import DufferCore
import SwiftUI
import WebKit

struct MarkdownPreviewView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> WebPreviewCoordinator { WebPreviewCoordinator() }

    func makeNSView(context: Context) -> WKWebView { WebPreviewCoordinator.makeWebView(context.coordinator) }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.loaded != url else { return }
        context.coordinator.loaded = url
        let data = (try? FileHandle(forReadingFrom: url).read(upToCount: 262_144)) ?? Data()
        web.loadHTMLString(MarkdownHTML.page(String(decoding: data, as: UTF8.self)), baseURL: nil)
    }
}
