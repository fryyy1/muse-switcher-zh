import SwiftUI
import WebKit

/// SwiftUI wrapper around a WKWebView owned by WebViewManager.
/// The web view itself is kept alive by the manager, so switching accounts
/// never reloads the page.
struct MuseWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // The manager owns the web view and its state; nothing to sync here.
    }
}
