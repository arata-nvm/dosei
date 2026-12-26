import DoseiCore
import Foundation
import SwiftData

#if os(iOS)
import BackgroundTasks
import UIKit
#endif

/// 今の Nikky の日付の記録を、Nikky に投稿する（投稿してあれば書き換える）。
///
/// アプリを開いたとき・離れたとき、ヘルスケアの記録が増えたとき、バックグラウンド更新で呼ぶ。
@MainActor
enum NikkySync {
    private static var running: Task<Void, Never>?
    /// 実行中にもう一度呼ばれた
    private static var requestedAgain = false

    /// この端末から自動で投稿する。既定は iPhone だけ
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: AppSettings.Key.nikkyAutoPost) as? Bool
            ?? AppSettings.nikkyAutoPostDefault
    }

    static func runIfEnabled() async {
        guard isEnabled else { return }
        await run()
    }

    static func run() async {
        if let running {
            requestedAgain = true
            await running.value
            return
        }
        let task = Task {
            repeat {
                requestedAgain = false
                await publish()
            } while requestedAgain
            running = nil
        }
        running = task
        await task.value
    }

    private static func publish() async {
        guard let cookie = NikkyAccount.cookie else { return }
        let day = NikkyDate.day(for: Date())
        let context = Store.container.mainContext
        await Importer.importDay(day, from: Importer.sources(requestsAuthorization: false), into: context)

        let descriptor = FetchDescriptor<Entry>(
            predicate: Entry.on(day, includeHidden: false),
            sortBy: [SortDescriptor(\.start)])
        let entries = (try? context.fetch(descriptor)) ?? []
        let text = DoseiFormatter().format(entries.map(\.timelineItem))
        guard !text.isEmpty else { return }

        let api = NikkyAPI(cookie: cookie)
        do {
            let outcome = try await NikkyPublisher.publish(
                content: NikkyDocument.json(from: text), date: day, previous: lastPost, api: api)
            switch outcome {
            case .created(let record):
                lastPost = record
                report("\(day.title())の分を投稿しました")
            case .updated(let record):
                lastPost = record
                report("\(day.title())の分を更新しました")
            case .unchanged: break
            case .writtenByHand: report("\(day.title())は自分で書いた投稿があるので、そのままにしています")
            case .deleted: report("\(day.title())の投稿は Nikky で消されているので、作り直しません")
            case .locked: report("\(day.title())の投稿は写真などがあるか編集期限を過ぎたので、更新しません")
            }
        } catch {
            // つながらないだけなら、次の機会に送る
            if !Importer.isOffline(error) && !Importer.isCancellation(error) {
                report(error.localizedDescription)
            }
        }
        // 途中でログアウトしていたら戻さない
        let newCookie = await api.cookie
        if newCookie != cookie && NikkyAccount.cookie == cookie {
            NikkyAccount.cookie = newCookie
        }
    }

    /// 最後に送った投稿（iPhone と Mac で共有する）
    private static var lastPost: NikkyPublisher.Record? {
        get {
            guard let d = UserDefaults.standard.dictionary(forKey: AppSettings.Key.nikkyLastPost) as? [String: String],
                let date = d["date"], let slug = d["slug"], let content = d["content"]
            else { return nil }
            return .init(date: date, slug: slug, content: content)
        }
        set {
            UserDefaults.standard.set(
                newValue.map { ["date": $0.date, "slug": $0.slug, "content": $0.content] },
                forKey: AppSettings.Key.nikkyLastPost)
        }
    }

    /// 設定画面に出す、最後の結果
    private static func report(_ message: String) {
        UserDefaults.standard.set(message, forKey: AppSettings.Key.nikkyStatus)
    }

    #if os(iOS)
    static var refreshTaskID: String { "\(Bundle.main.bundleIdentifier ?? "").nikky" }

    /// アプリを離れるときに呼ぶ。送り終わるまで少しの間動かしてもらい、次の裏での更新も予約する
    static func enterBackground() {
        guard isEnabled else { return }
        scheduleRefresh()
        var id = UIBackgroundTaskIdentifier.invalid
        let end = {
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
        Task {
            await run()
            end()
        }
    }

    /// 1時間後以降にアプリを裏で起こしてもらう（いつ起こすかは iOS が決める）
    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date().addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }
    #endif
}
