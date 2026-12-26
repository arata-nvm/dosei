import AuthenticationServices
import DoseiCore
import SwiftUI

struct SettingsView: View {
    @AppStorage(AppSettings.Key.nikkyID) private var nikkyID = ""
    @AppStorage(AppSettings.Key.boundaryHour) private var boundaryHour = AppSettings.defaultBoundaryHour
    @AppStorage(AppSettings.Key.swarmClientID) private var clientID = ""
    @AppStorage(AppSettings.Key.spotifyClientID) private var spotifyClientID = ""
    @State private var spotifyLoggedIn = SpotifyAccount.isLoggedIn
    @State private var spotifyError: String?
    #if os(iOS)
    @State private var nikkyLoggedIn = NikkyAccount.cookie != nil
    @State private var showNikkyLogin = false
    #endif
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.dismiss) private var dismiss

    /// トークンは iCloud キーチェーンで共有されるので、別の端末でログインしていればログイン済みになる
    @State private var isLoggedIn = SwarmAccount.token != nil
    @State private var tokenDraft = ""
    @State private var authError: String?

    var body: some View {
        Form {
            Section {
                #if os(macOS)
                TextField("Nikky の ID", text: $nikkyID)
                    .autocorrectionDisabled()
                #endif
                Picker("日付の区切り", selection: $boundaryHour) {
                    ForEach(0...8, id: \.self) { Text("午前\($0)時").tag($0) }
                }
            }

            #if os(iOS)
            Section {
                if nikkyLoggedIn {
                    Label(nikkyID.isEmpty ? "ログイン済み" : "@\(nikkyID)", systemImage: "checkmark.circle")
                    Button("ログアウト", role: .destructive) {
                        NikkyAccount.cookie = nil
                        nikkyLoggedIn = false
                    }
                } else {
                    Button("ログイン") { showNikkyLogin = true }
                }
            } header: {
                Text("Nikky への投稿（公開）")
            } footer: {
                Text(
                    "寝ていても11時に自動で投稿するには、ショートカットのオートメーション（時刻 11:00・毎日・すぐに実行）に"
                        + "「Nikky に未投稿なら投稿」を追加してください。")
            }
            #endif

            Section("Swarm") {
                if isLoggedIn {
                    Label("ログイン済み", systemImage: "checkmark.circle")
                    Button("ログアウト", role: .destructive) {
                        SwarmAccount.token = nil
                        isLoggedIn = false
                    }
                } else {
                    TextField("Client ID", text: $clientID)
                    Button("ログイン") { Task { await login() } }
                        .disabled(clientID.isEmpty)
                    SecureField("アクセストークン", text: $tokenDraft)
                        .onSubmit(saveTokenDraft)
                }
                if let authError {
                    Text(authError).foregroundStyle(.red)
                }
            }

            Section("Spotify") {
                if spotifyLoggedIn {
                    Label("ログイン済み", systemImage: "checkmark.circle")
                    Button("ログアウト", role: .destructive) {
                        SpotifyAccount.logout()
                        spotifyLoggedIn = false
                    }
                } else {
                    TextField("Client ID", text: $spotifyClientID)
                    Button("ログイン") { Task { await loginSpotify() } }
                        .disabled(spotifyClientID.isEmpty)
                }
                if let spotifyError {
                    Text(spotifyError).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("設定")
        .onDisappear(perform: saveTokenDraft)
        #if os(iOS)
        .onAppear { nikkyLoggedIn = NikkyAccount.cookie != nil }
        .sheet(isPresented: $showNikkyLogin) {
            NikkyLoginView { username in
                nikkyID = username
                nikkyLoggedIn = true
                Task {
                    await NikkyNotification.requestAuthorization()
                    await NikkySync.autoPost()
                }
            }
        }
        #endif
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完了") { dismiss() }
            }
        }
        #else
        .frame(width: 520)
        .padding()
        #endif
    }

    /// トークンを直接貼ったとき
    private func saveTokenDraft() {
        let t = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        SwarmAccount.token = t
        tokenDraft = ""
        isLoggedIn = true
    }

    private func loginSpotify() async {
        guard let request = SpotifyAccount.makeLoginRequest() else { return }
        do {
            let callback = try await webAuth.authenticate(using: request.url, callbackURLScheme: "dosei")
            try await SpotifyAccount.finish(request, callback: callback)
            spotifyLoggedIn = true
            spotifyError = nil
        } catch {
            spotifyError = error.localizedDescription
        }
    }

    private func login() async {
        guard let url = SwarmAPI.authorizeURL(clientID: clientID) else { return }
        do {
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: SwarmAPI.callbackScheme)
            if let t = SwarmAPI.token(fromCallback: callback) {
                SwarmAccount.token = t
                isLoggedIn = true
                authError = nil
            } else {
                authError = "ログインできませんでした"
            }
        } catch {
            authError = error.localizedDescription
        }
    }
}
