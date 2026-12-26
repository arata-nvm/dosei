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
            await NikkySync.scheduleRefresh()
            await NikkySync.runIfEnabled()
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
        .task { await NikkySync.runIfEnabled() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await NikkySync.runIfEnabled() } }
            #if os(iOS)
            if phase == .background { NikkySync.enterBackground() }
            #endif
        }
    }
}
