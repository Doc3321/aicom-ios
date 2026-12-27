import SwiftUI
import UIKit
import WebKit

/// The owner-only storefront preview is a page of the web app (`/preview/<storeId>`), rendered from the same document the
/// builder edits. It needs the session cookie, so the app copies its cookies for the server into the web view first.
struct PreviewView: View {
    let url: URL
    let base: URL
    let storeName: String
    @State private var loading = true
    @State private var failed: String?
    @State private var reload = 0

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            PreviewWebView(url: url, base: base, reload: reload, loading: $loading, failed: $failed)
                .ignoresSafeArea(edges: .bottom)
                .accessibilityIdentifier("previewWeb")
            if loading && failed == nil { ProgressView().tint(Theme.muted) }
            if let failed {
                VStack(spacing: Theme.s3) {
                    Text("The preview didn't load.").font(Theme.title()).foregroundStyle(Theme.text)
                    Text(failed).font(Theme.small()).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    Button("Try again") { self.failed = nil; reload += 1 }.buttonStyle(.pill)
                }
                .padding(Theme.s6)
            }
        }
        .navigationTitle(storeName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { reload += 1 } label: { Label("Reload", systemImage: "arrow.clockwise") }
            }
        }
    }
}

struct PreviewWebView: UIViewRepresentable {
    let url: URL
    let base: URL
    let reload: Int
    @Binding var loading: Bool
    @Binding var failed: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .black
        view.allowsBackForwardNavigationGestures = true
        context.coordinator.load(into: view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loadedReload != reload { context.coordinator.load(into: view) }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: PreviewWebView
        var loadedReload = -1

        init(_ parent: PreviewWebView) { self.parent = parent }

        func load(into view: WKWebView) {
            loadedReload = parent.reload
            let cookies = HTTPCookieStorage.shared.cookies(for: parent.base) ?? []
            let store = view.configuration.websiteDataStore.httpCookieStore
            let group = DispatchGroup()
            for cookie in cookies {
                group.enter()
                store.setCookie(cookie) { group.leave() }
            }
            let request = URLRequest(url: parent.url)
            group.notify(queue: .main) { MainActor.assumeIsolated { _ = view.load(request) } }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.loading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.loading = false
            // The web app sends a signed-out visitor to /login: the cookie didn't reach the page.
            if webView.url?.path.hasPrefix("/login") == true {
                parent.failed = "The preview needs your session. Sign out and sign in again, then retry."
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.loading = false
            parent.failed = error.localizedDescription
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.loading = false
            parent.failed = error.localizedDescription
        }

        /// Links that leave the AICOM server open in Safari, never inside the preview.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if let target = action.request.url, target.host != nil, target.host != parent.base.host, action.navigationType == .linkActivated {
                UIApplication.shared.open(target)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
