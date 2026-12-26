import SwiftData
import SwiftUI

@main
struct DoseiApp: App {
    init() {
        // Nikky の ID などの設定を iPhone と Mac でそろえる
        SettingsSync.start()
        #if os(iOS)
        // バックグラウンドで起こされたときも含め、起動のたびにヘルスケアの監視を登録し直す
        HealthBackground.start()
        NikkyNotification.setUp()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(Store.container)
        #if os(macOS)
        .defaultSize(width: 520, height: 720)
        #else
        .backgroundTask(.appRefresh(NikkySync.refreshTaskID)) {
            await NikkySync.autoPost()
        }
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
        }
        #endif
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            TodayView()
        }
        #if os(iOS)
        .onChange(of: scenePhase, initial: true) { _, phase in
            // 11時台なら未投稿の日記を投稿する。それ以外は11時の通知と裏での実行を予約する
            if phase != .inactive { Task { await NikkySync.autoPost() } }
        }
        #endif
    }
}
