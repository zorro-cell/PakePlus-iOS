import SwiftUI
import UIKit
import WebKit

private let claudeSafariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1"

private func isClaudeHost(_ host: String) -> Bool {
    let h = host.lowercased()
    return h == "claude.ai" || h.hasSuffix(".claude.ai") || h == "anthropic.com" || h.hasSuffix(".anthropic.com")
}

private func isAuthURL(_ url: URL) -> Bool {
    guard let host = url.host?.lowercased() else { return true }
    if host == "accounts.google.com" || host == "accounts.youtube.com" || host == "myaccount.google.com" {
        return true
    }
    if host == "appleid.apple.com" || host == "idmsa.apple.com" {
        return true
    }
    if host == "google.com" || host == "www.google.com" {
        let path = url.path.lowercased()
        return path.contains("accounts") || path.contains("oauth") || path.contains("signin")
    }
    return false
}

struct WebView: UIViewRepresentable {
    let webUrl: URL
    let debug: Bool
    let onLoadFinished: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoadFinished: onLoadFinished)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let viewportScript = WKUserScript(
            source: """
                (() => {
                    var meta = document.querySelector('meta[name=viewport]');
                    if (!meta) {
                        meta = document.createElement('meta');
                        meta.name = 'viewport';
                        document.head.appendChild(meta);
                    }
                    var content = meta.content || 'width=device-width, initial-scale=1.0';
                    if (content.indexOf('viewport-fit') === -1) content += ', viewport-fit=cover';
                    if (content.indexOf('maximum-scale') === -1) content += ', maximum-scale=1.0';
                    if (content.indexOf('user-scalable') === -1) content += ', user-scalable=no';
                    meta.content = content;
                })();
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(viewportScript)

        // Let the page background fill the whole screen while the page content
        // stays inside the safe area (Hermes v1.0.3 + v1.0.16 pattern).
        let safeAreaScript = WKUserScript(
            source: """
                (() => {
                    const STYLE_ID = 'pp-claude-safe-area';
                    const ensureStyle = () => {
                        if (document.getElementById(STYLE_ID)) return;
                        const style = document.createElement('style');
                        style.id = STYLE_ID;
                        style.textContent = `
                            html, body { height: 100% !important; }
                            html { background-color: var(--pp-page-bg, #191919) !important; }
                            body {
                                min-height: 0 !important;
                                box-sizing: border-box !important;
                                padding-top: max(8px, calc(env(safe-area-inset-top, 0px) - 16px)) !important;
                                padding-bottom: max(8px, calc(env(safe-area-inset-bottom, 0px) - 16px)) !important;
                                background-color: var(--pp-page-bg, #191919) !important;
                            }
                            .h-screen, .h-dvh { height: 100% !important; }
                            .min-h-screen, .min-h-dvh { min-height: 100% !important; }
                        `;
                        (document.head || document.documentElement).appendChild(style);
                    };

                    const applyComposer = () => {
                        try {
                            const input = document.querySelector('[data-testid="chat-input"], div.ProseMirror[contenteditable="true"], [contenteditable="true"], textarea');
                            if (!input) return;
                            let el = input;
                            let target = null;
                            while (el && el !== document.body) {
                                const rect = el.getBoundingClientRect();
                                if (rect.height > window.innerHeight * 0.75) break;
                                target = el;
                                el = el.parentElement;
                            }
                            if (target) target.style.setProperty('padding-bottom', '0px', 'important');
                        } catch (_) {}
                    };

                    const run = () => {
                        try {
                            const bg = getComputedStyle(document.body).backgroundColor;
                            if (bg && bg !== 'rgba(0, 0, 0, 0)') document.documentElement.style.setProperty('--pp-page-bg', bg);
                        } catch (_) {}
                        ensureStyle();
                        applyComposer();
                    };

                    if (document.readyState === 'loading') {
                        document.addEventListener('DOMContentLoaded', run, { once: true });
                    } else {
                        run();
                    }
                    setTimeout(run, 800);
                    setTimeout(run, 2500);

                    let scheduled = false;
                    const schedule = () => {
                        if (scheduled) return;
                        scheduled = true;
                        setTimeout(() => { scheduled = false; ensureStyle(); applyComposer(); }, 300);
                    };
                    try {
                        new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
                    } catch (_) {}
                })();
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(safeAreaScript)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = true
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black

        // Match Mobile Safari on the iOS 16.6 device so Google/Apple sign-in
        // and the Cloudflare check treat the embedded web view as a browser.
        webView.customUserAgent = claudeSafariUserAgent

        if #available(iOS 16.4, *) {
            webView.isInspectable = debug
        }
        webView.load(URLRequest(url: webUrl))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let onLoadFinished: (() -> Void)?
    private var didFinishOnce = false
    private weak var authenticationWebView: WKWebView?

    init(onLoadFinished: (() -> Void)?) {
        self.onLoadFinished = onLoadFinished
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !didFinishOnce else { return }
        didFinishOnce = true
        onLoadFinished?()
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil,
              let url = navigationAction.request.url else { return nil }
        let host = url.host?.lowercased() ?? ""

        // Same-site links stay in the main web view.
        if isClaudeHost(host) {
            webView.load(URLRequest(url: url))
            return nil
        }

        // Google and Apple sign-in rely on a real auxiliary browsing context and
        // window.opener. Returning a WebKit-created child preserves that
        // relationship, the shared data store, redirect state, and window.close.
        if host.isEmpty || isAuthURL(url) {
            authenticationWebView?.removeFromSuperview()

            let popup = WKWebView(frame: webView.bounds, configuration: configuration)
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.customUserAgent = claudeSafariUserAgent
            popup.allowsBackForwardNavigationGestures = true
            popup.isOpaque = true
            popup.backgroundColor = .black
            popup.scrollView.backgroundColor = .black
            popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]

            webView.addSubview(popup)
            authenticationWebView = popup
            return popup
        }

        // Ordinary external links open in Safari rather than trapping the user
        // inside a popup that has no close button.
        UIApplication.shared.open(url)
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let authenticationWebView,
              webView === authenticationWebView else { return }
        webView.removeFromSuperview()
        self.authenticationWebView = nil
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }

        if !["http", "https", "about", "blob", "data"].contains(scheme) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
}
