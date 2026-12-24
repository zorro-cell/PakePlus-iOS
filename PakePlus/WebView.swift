import SwiftUI
import UIKit
import WebKit

private let geminiSafariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1"

private func isGeminiHost(_ host: String) -> Bool {
    host == "gemini.google.com"
}

private func isGoogleAuthURL(_ url: URL) -> Bool {
    guard let host = url.host?.lowercased() else { return true }
    if host == "accounts.google.com" || host == "accounts.youtube.com" || host == "myaccount.google.com" {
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

        // Small layout fixes on top of Gemini's own page: lower the composer
        // near the home indicator and keep body text off the screen edges.
        let layoutScript = WKUserScript(
            source: """
                (() => {
                    const STYLE_ID = 'pp-gemini-layout';
                    const ensureStyle = () => {
                        if (document.getElementById(STYLE_ID)) return;
                        const style = document.createElement('style');
                        style.id = STYLE_ID;
                        style.textContent = `
                            body {
                                padding-left: 20px !important;
                                padding-right: 20px !important;
                                box-sizing: border-box !important;
                            }
                        `;
                        (document.head || document.documentElement).appendChild(style);
                    };

                    const findInput = () => document.querySelector('rich-textarea [contenteditable="true"], rich-textarea textarea, [contenteditable="true"], textarea');
                    const hasBg = (cs) => cs.backgroundColor && cs.backgroundColor !== 'rgba(0, 0, 0, 0)' && cs.backgroundColor !== 'transparent';
                    const findPill = (input) => {
                        let el = input;
                        while (el && el !== document.body) {
                            if (hasBg(getComputedStyle(el))) return el;
                            el = el.parentElement;
                        }
                        return null;
                    };

                    const applyComposer = () => {
                        try {
                            const input = findInput();
                            if (!input) return;
                            const pill = findPill(input) || input;
                            const vh = window.innerHeight;
                            const target = vh - 18;
                            let delta = target - pill.getBoundingClientRect().bottom;
                            if (delta <= 2) return;

                            let el = pill.parentElement;
                            for (let i = 0; i < 5 && el && el !== document.body; i++) {
                                const r = el.getBoundingClientRect();
                                if (r.height > 260 || r.top < vh * 0.45) break;
                                const cs = getComputedStyle(el);
                                const pb = parseFloat(cs.paddingBottom) || 0;
                                if (pb > 0) el.style.setProperty('padding-bottom', Math.max(0, pb - delta) + 'px', 'important');
                                const mb = parseFloat(cs.marginBottom) || 0;
                                if (mb > 0) el.style.setProperty('margin-bottom', Math.max(0, mb - delta) + 'px', 'important');
                                el = el.parentElement;
                            }
                            delta = target - pill.getBoundingClientRect().bottom;
                            if (delta <= 2) return;

                            let bar = pill;
                            while (bar.parentElement && bar.parentElement !== document.body) {
                                const r = bar.parentElement.getBoundingClientRect();
                                if (r.height > 260 || r.top < vh * 0.45) break;
                                bar = bar.parentElement;
                            }
                            bar.style.setProperty('transform', 'translateY(' + Math.round(delta) + 'px)', 'important');
                        } catch (_) {}
                    };

                    const run = () => { ensureStyle(); applyComposer(); };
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
                        setTimeout(() => { scheduled = false; applyComposer(); }, 300);
                    };
                    try {
                        new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
                    } catch (_) {}
                })();
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(layoutScript)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = true
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black

        // Match Mobile Safari on the iOS 16.6 device so Google sign-in treats
        // the embedded web view as a supported browser.
        webView.customUserAgent = geminiSafariUserAgent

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
        if isGeminiHost(host) {
            webView.load(URLRequest(url: url))
            return nil
        }

        // Google sign-in relies on a real auxiliary browsing context and
        // window.opener. Returning a WebKit-created child preserves that
        // relationship, the shared data store, redirect state, and window.close.
        if host.isEmpty || isGoogleAuthURL(url) {
            authenticationWebView?.removeFromSuperview()

            let popup = WKWebView(frame: webView.bounds, configuration: configuration)
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.customUserAgent = geminiSafariUserAgent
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
