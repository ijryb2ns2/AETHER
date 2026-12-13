// YouTubeMusicSignInView.swift — constrained YouTube Music web-session sign-in.
// No JS bridge is exposed. Only HTTPS Google/YouTube pages are allowed; the session goes straight
// to Keychain-backed app storage and the WebKit site data is removed after sign-in.
// GPL-3.0 — AETHER.

import SwiftUI
import WebKit

struct YouTubeMusicSignInView: View {
    @EnvironmentObject private var account: YouTubeMusicAccount
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sign in to YouTube Music")
                        .font(AETHERFont.display(27))
                        .foregroundStyle(.white)
                    Text("Google’s sign-in page handles your password; AETHER only keeps the resulting session on this iPad.")
                        .font(AETHERFont.meta(12))
                        .foregroundStyle(Ink.grey)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button("Cancel") { dismiss() }
                    .font(AETHERFont.meta(13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Ink.coal, in: Capsule())
            }
            .padding(20)

            if let message {
                Text(message)
                    .font(AETHERFont.meta(12))
                    .foregroundStyle(Ink.signal)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            YouTubeMusicWebLogin(
                onSession: { cookieHeader in
                    Task {
                        await account.signIn(cookieHeader: cookieHeader)
                        if account.isConnected { dismiss() }
                    }
                },
                onIssue: { message = $0 }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Ink.black.ignoresSafeArea())
        .statusBarHidden(true)
    }
}

private struct YouTubeMusicWebLogin: UIViewRepresentable {
    let onSession: (String) -> Void
    let onIssue: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSession: onSession, onIssue: onIssue) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isInspectable = false
        webView.backgroundColor = UIColor(Ink.black)
        webView.isOpaque = false
        context.coordinator.webView = webView
        context.coordinator.clearSiteDataThenLoad()
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        coordinator.clearSiteData()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onSession: (String) -> Void
        private let onIssue: (String) -> Void
        weak var webView: WKWebView?
        private var didFinishSignIn = false

        init(onSession: @escaping (String) -> Void, onIssue: @escaping (String) -> Void) {
            self.onSession = onSession
            self.onIssue = onIssue
        }

        func clearSiteDataThenLoad() {
            clearSiteData { [weak self] in
                guard let self, let webView = self.webView else { return }
                webView.load(URLRequest(url: Self.startURL))
            }
        }

        func clearSiteData() { clearSiteData(completion: {}) }

        private func clearSiteData(completion: @escaping () -> Void) {
            let store = WKWebsiteDataStore.default()
            store.httpCookieStore.getAllCookies { cookies in
                let group = DispatchGroup()
                cookies.forEach { cookie in
                    group.enter()
                    store.httpCookieStore.delete(cookie) { group.leave() }
                }
                let types = WKWebsiteDataStore.allWebsiteDataTypes()
                store.removeData(ofTypes: types, modifiedSince: .distantPast) {
                    group.notify(queue: .main, execute: completion)
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url, Self.isAllowed(url) else {
                if navigationAction.targetFrame?.isMainFrame != false {
                    onIssue("That page is outside Google/YouTube sign-in, so it was blocked.")
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !didFinishSignIn, webView.url?.host == "music.youtube.com" else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self, !self.didFinishSignIn else { return }
                let relevant = cookies.filter { cookie in
                    let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    return "music.youtube.com" == domain || "music.youtube.com".hasSuffix(".\(domain)")
                }
                let header = relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                guard YouTubeMusicWebSession.parse(header) != nil else { return }
                self.didFinishSignIn = true
                DispatchQueue.main.async {
                    self.onSession(header)
                    webView.stopLoading()
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onIssue("Sign-in page failed to load. Check the connection and try again.")
        }

        private static let startURL = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&passive=true&continue=https%3A%2F%2Fmusic.youtube.com%2F")!
        private static let allowedSuffixes = ["google.com", "youtube.com", "gstatic.com", "googleusercontent.com", "ggpht.com", "ytimg.com", "googleapis.com"]
        private static let regionalGoogle = try! NSRegularExpression(pattern: #"^([a-z0-9-]+\.)*google\.(co\.[a-z]{2}|com\.[a-z]{2}|[a-z]{2})$"#)

        private static func isAllowed(_ url: URL) -> Bool {
            guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
            if allowedSuffixes.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) { return true }
            return regionalGoogle.firstMatch(in: host, range: NSRange(host.startIndex..., in: host)) != nil
        }
    }
}
