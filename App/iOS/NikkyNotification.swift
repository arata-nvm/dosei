import UserNotifications

/// Nikky のログインが切れたことを知らせる通知
final class NikkyNotification: NSObject, UNUserNotificationCenterDelegate {
    private static let shared = NikkyNotification()

    /// 起動のたびに呼ぶ。アプリを開いている間も通知を出すため
    static func setUp() {
        UNUserNotificationCenter.current().delegate = shared
    }

    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func postLoggedOut() async {
        let content = UNMutableNotificationContent()
        content.title = "Nikky のログインが切れました"
        content.body = "自動投稿を止めています。設定からログインし直してください。"
        content.sound = .default
        let request = UNNotificationRequest(identifier: "nikky-logged-out", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
