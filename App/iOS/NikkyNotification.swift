import UserNotifications

/// Nikky に投稿できなかったことを知らせる通知
final class NikkyNotification: NSObject, UNUserNotificationCenterDelegate {
    private static let shared = NikkyNotification()

    /// 起動のたびに呼ぶ。アプリを開いている間も通知を出すため
    static func setUp() {
        UNUserNotificationCenter.current().delegate = shared
    }

    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func post(failure error: Error) async {
        let content = UNMutableNotificationContent()
        content.title = "Nikky に投稿できませんでした"
        content.body = error.localizedDescription
        content.sound = .default
        // 同じ ID にして、何度失敗しても1件だけ残す
        let request = UNNotificationRequest(identifier: "nikky-failure", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
