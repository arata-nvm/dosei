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
            // 開いたときと離れたときに Nikky に投稿する
            if phase != .inactive { Task { await NikkySync.run() } }
        }
        #endif
    }
}
