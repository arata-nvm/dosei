import AuthenticationServices
import DoseiCore
import SwiftUI

struct SettingsView: View {
    @AppStorage(AppSettings.Key.nikkyID) private var nikkyID = ""
    @AppStorage(AppSettings.Key.boundaryHour) private var boundaryHour = AppSettings.defaultBoundaryHour
    @AppStorage(AppSettings.Key.spotifyClientID) private var spotifyClientID = ""
    /// トークンは iCloud キーチェーンで共有されるので、別の端末でログインしていればログイン済みになる
    @State private var spotifyLoggedIn = SpotifyAccount.isLoggedIn
    @State private var spotifyError: String?
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField("Nikky の ID", text: $nikkyID)
                    .autocorrectionDisabled()
                    #if os(iOS)
                .textInputAutocapitalization(.never)
                    #endif
                Picker("日付の区切り", selection: $boundaryHour) {
                    ForEach(0...8, id: \.self) { Text("午前\($0)時").tag($0) }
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
}
