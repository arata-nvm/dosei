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
    @State private var loading = true

    var body: some View {
        NavigationStack {
            NikkyWebView(onLoad: { loading = false }) { username in
                onLogin(username)
                dismiss()
            }
            .overlay { if loading { ProgressView() } }
            .navigationTitle("Nikky にログイン")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
        }
    }
}

private struct NikkyWebView: UIViewRepresentable {
    var onLoad: () -> Void
    var onLogin: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onLoad: onLoad, onLogin: onLogin) }

    func updateUIView(_ view: WKWebView, context: Context) {}

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: NikkyAPI.baseURL))
        return view
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onLogin: (String) -> Void
        private let onLoad: () -> Void
        private var finished = false

        init(onLoad: @escaping () -> Void, onLogin: @escaping (String) -> Void) {
            self.onLoad = onLoad
            self.onLogin = onLogin
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoad()
            guard webView.url?.host == NikkyAPI.baseURL.host else { return }
            Task { await check(webView) }
        }

        func webView(
            _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
        ) {
            onLoad()
        }

        /// ログインできていれば Cookie を保存する
        private func check(_ webView: WKWebView) async {
            let host = NikkyAPI.baseURL.host!
            let cookie = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
                .filter { host == $0.domain || host.hasSuffix("." + $0.domain.drop { $0 == "." }) }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
            guard !cookie.isEmpty else { return }
            guard let username = try? await NikkyAPI(cookie: cookie).username(), !finished else { return }
            finished = true
            NikkyAccount.cookie = cookie
            onLogin(username)
        }
    }
}
