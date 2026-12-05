import AppKit
import SwiftUI
import WebKit

/// Shared web-view setup for previews. JavaScript is off; link clicks open in the default browser.
@MainActor
final class WebPreviewCoordinator: NSObject, WKNavigationDelegate {
    var loaded: URL?

    static func makeWebView(_ coordinator: WebPreviewCoordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = coordinator
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    nonisolated func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                             decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated, let link = action.request.url {
            NSWorkspace.shared.open(link)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }
}

/// HTML and SVG files, rendered as the browser would show them.
struct WebPagePreviewView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> WebPreviewCoordinator { WebPreviewCoordinator() }

    func makeNSView(context: Context) -> WKWebView { WebPreviewCoordinator.makeWebView(context.coordinator) }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.loaded != url else { return }
        context.coordinator.loaded = url
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }
}
