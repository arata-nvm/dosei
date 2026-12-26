import DoseiCore
import SwiftUI
import WebKit

/// アプリの中で Nikky にログインして、セッションの Cookie を受け取る。
///
/// Web ビューの保存先はメモリだけなので、Google の ID・パスワードや Cookie は残らない。
/// Google は埋め込みのブラウザからのログインを断るので、Safari を名乗る。
struct NikkyLoginView: View {
    var onLogin: (_ username: String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            NikkyWebView { username in
                onLogin(username)
                dismiss()
            }
            .navigationTitle("Nikky にログイン")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 640)
        #endif
    }
}

private struct NikkyWebView {
    var onLogin: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onLogin: onLogin) }

    @MainActor
    private func makeWebView(_ coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        #if os(iOS)
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        #else
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        #endif
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = coordinator
        view.load(URLRequest(url: NikkyAPI.baseURL))
        return view
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onLogin: (String) -> Void
        private var finished = false

        init(onLogin: @escaping (String) -> Void) {
            self.onLogin = onLogin
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard webView.url?.host == NikkyAPI.baseURL.host else { return }
            Task { await check(webView) }
        }

        /// ログインできていれば Cookie を保存する
        private func check(_ webView: WKWebView) async {
            let host = NikkyAPI.baseURL.host!
            let cookie = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
                .filter { host == $0.domain || host.hasSuffix("." + $0.domain.drop { $0 == "." }) }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
            guard !cookie.isEmpty else { return }
            let api = NikkyAPI(cookie: cookie)
            guard let username = try? await api.username(), !finished else { return }
            finished = true
            NikkyAccount.cookie = await api.cookie
            onLogin(username)
        }
    }
}

#if os(iOS)
extension NikkyWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
#else
extension NikkyWebView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
#endif
