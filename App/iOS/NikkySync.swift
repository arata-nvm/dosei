import DoseiCore
import Foundation
import SwiftData

/// 今の Nikky の日付の記録を、Nikky に投稿する（投稿してあれば書き換える）。
@MainActor
enum NikkySync {
    private static var running = false

    static func run() async {
        // 送れなかった分は、次の機会に送られる
        guard !running, let cookie = NikkyAccount.cookie else { return }
        running = true
        defer { running = false }

        let day = NikkyDate.day(for: Date())
        let context = Store.container.mainContext
        // 開いていない日のチェックインや曲も載るように、先に取り込む
        await Importer.importDay(day, into: context, force: false)
        let descriptor = FetchDescriptor<Entry>(
            predicate: Entry.on(day, includeHidden: false),
            sortBy: [SortDescriptor(\.start)])
        let entries = (try? context.fetch(descriptor)) ?? []
        let text = DoseiFormatter().format(entries.map(\.timelineItem))
        guard !text.isEmpty else { return }

        do {
            if let sent = try await NikkyPublisher.publish(
                content: NikkyDocument.json(from: text), date: day, previous: lastPost,
                api: NikkyAPI(cookie: cookie))
            {
                lastPost = sent
            }
            UserDefaults.standard.removeObject(forKey: AppSettings.Key.nikkyError)
        } catch {
            UserDefaults.standard.set(error.localizedDescription, forKey: AppSettings.Key.nikkyError)
            // ログインが切れたら Cookie を捨てて知らせる（捨てるので、通知は一度だけ）
            if (error as? NikkyAPI.APIError)?.isLoggedOut == true {
                NikkyAccount.cookie = nil
                await NikkyNotification.postLoggedOut()
            }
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
