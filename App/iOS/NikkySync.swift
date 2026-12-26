import BackgroundTasks
import DoseiCore
import Foundation
import SwiftData
import UserNotifications

/// 今の Nikky の日付の記録を、Nikky に投稿する。
@MainActor
enum NikkySync {
    private static var running = false

    static var refreshTaskID: String { "\(Bundle.main.bundleIdentifier ?? "").nikky" }

    /// 投稿ボタン。投稿してあれば更新する
    /// - Returns: 画面に出す結果
    static func post() async -> String {
        guard NikkyAccount.cookie != nil else { return "設定から Nikky にログインしてください" }
        do {
            let sent = try await send(recreate: true)
            schedule()
            return sent ? "投稿しました" : "投稿する記録がありません"
        } catch {
            await handle(error)
            return error.localizedDescription
        }
    }

    /// 11時台で、まだ投稿していなければ投稿する。更新はしない
    static func autoPost() async {
        guard NikkyAccount.cookie != nil else { return }
        let now = Date()
        if NikkyDate.isAutoPostTime(now) && lastPost?.date != NikkyDate.day(for: now).key {
            do {
                _ = try await send(recreate: false)
                UserDefaults.standard.removeObject(forKey: AppSettings.Key.nikkyError)
            } catch NikkyPublisher.Skipped.writtenByHand {
                // 自分で投稿してある
            } catch {
                UserDefaults.standard.set(error.localizedDescription, forKey: AppSettings.Key.nikkyError)
                await handle(error)
            }
        }
        schedule()
    }

    /// - Returns: 記録がなくて何も送らなかったら false
    private static func send(recreate: Bool) async throws -> Bool {
        // 二重に投稿しないように、同時には送らない
        guard !running, let cookie = NikkyAccount.cookie else { return false }
        running = true
        defer { running = false }

        let day = NikkyDate.day(for: Date())
        let context = Store.container.mainContext
        // 開いていない日のチェックインや曲も載るように、先に取り込む
        await Importer.importDay(day, into: context, force: true)
        let descriptor = FetchDescriptor<Entry>(
            predicate: Entry.on(day, includeHidden: false),
            sortBy: [SortDescriptor(\.start)])
        let entries = try context.fetch(descriptor)
        let text = DoseiFormatter().format(entries.map(\.timelineItem))
        guard !text.isEmpty else { return false }

        lastPost = try await NikkyPublisher.publish(
            content: NikkyDocument.json(from: text), date: day, previous: lastPost, recreate: recreate,
            api: NikkyAPI(cookie: cookie))
        return true
    }

    /// ログインが切れたら Cookie を捨てて知らせる（捨てるので、通知は一度だけ）
    private static func handle(_ error: Error) async {
        guard (error as? NikkyAPI.APIError)?.isLoggedOut == true else { return }
        NikkyAccount.cookie = nil
        cancelReminders()
        await NikkyNotification.postLoggedOut()
    }

    // MARK: - 11時の予約

    private static let reminderIDs = (0..<7).map { "nikky-reminder-\($0)" }

    static func cancelReminders() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: reminderIDs)
    }

    /// これから1週間の11時の通知と、裏での実行を予約し直す。投稿した日の分は入れない
    private static func schedule() {
        cancelReminders()
        guard NikkyAccount.cookie != nil else { return }
        let now = Date()
        let today = NikkyDate.day(for: now)
        let times = reminderIDs.indices
            .map { today.adding(days: $0) }
            .filter { $0.key != lastPost?.date }
            .map { NikkyDate.autoPostTime(for: $0) }
            .filter { $0 > now }
        for (id, time) in zip(reminderIDs, times) {
            let content = UNMutableNotificationContent()
            content.title = "Nikky にまだ投稿していません"
            content.body = "正午が締め切りです。開くと投稿します。"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: time.timeIntervalSince(now), repeats: false)
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
        if let first = times.first {
            // いつ起こすかは iOS が決める
            let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
            request.earliestBeginDate = first
            try? BGTaskScheduler.shared.submit(request)
        }
    }

    /// 最後に送った投稿
    private static var lastPost: NikkyPublisher.Record? {
        get {
            guard let d = UserDefaults.standard.stringArray(forKey: AppSettings.Key.nikkyLastPost), d.count == 3
            else { return nil }
            return .init(date: d[0], slug: d[1], content: d[2])
        }
        set {
            UserDefaults.standard.set(
                newValue.map { [$0.date, $0.slug, $0.content] }, forKey: AppSettings.Key.nikkyLastPost)
        }
    }
}
