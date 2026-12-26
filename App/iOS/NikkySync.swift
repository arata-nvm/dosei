import DoseiCore
import Foundation
import SwiftData

/// 今の Nikky の日付の記録を、Nikky に投稿する。
@MainActor
enum NikkySync {
    private static var running = false

    private enum SyncError: LocalizedError {
        case notLoggedIn, busy, empty

        var errorDescription: String? {
            switch self {
            case .notLoggedIn: "設定から Nikky にログインしてください"
            case .busy: "投稿しているところです"
            case .empty: "投稿する記録がありません"
            }
        }
    }

    /// 投稿ボタン。投稿してあれば更新する
    /// - Returns: 画面に出す結果
    static func post() async -> String {
        do {
            try await send()
            return "投稿しました"
        } catch {
            forgetCookieIfLoggedOut(error)
            return error.localizedDescription
        }
    }

    /// 11時台で、まだ投稿していなければ投稿する。更新はしない
    static func autoPost() async {
        let now = Date()
        guard NikkyAccount.cookie != nil, NikkyDate.isAutoPostTime(now),
            lastPost?.date != NikkyDate.day(for: now).key
        else { return }
        do {
            try await send()
        } catch NikkyPublisher.Skipped.writtenByHand, SyncError.busy, SyncError.empty {
            // 知らせるほどのことではない
        } catch {
            forgetCookieIfLoggedOut(error)
            await NikkyNotification.post(failure: error)
        }
    }

    private static func send() async throws {
        guard let cookie = NikkyAccount.cookie else { throw SyncError.notLoggedIn }
        // 二重に投稿しないように、同時には送らない
        guard !running else { throw SyncError.busy }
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
        guard !text.isEmpty else { throw SyncError.empty }

        lastPost = try await NikkyPublisher.publish(
            content: NikkyDocument.json(from: text), date: day, previous: lastPost,
            api: NikkyAPI(cookie: cookie))
    }

    /// ログインが切れたら Cookie を捨てる（次からは自動で投稿しようとしないので、通知は一度だけ）
    private static func forgetCookieIfLoggedOut(_ error: Error) {
        if (error as? NikkyAPI.APIError)?.isLoggedOut == true {
            NikkyAccount.cookie = nil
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
