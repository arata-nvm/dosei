import DoseiCore
import Foundation
import SwiftData

/// 今の Nikky の日付の記録を、Nikky に投稿する。
@MainActor
enum NikkySync {
    private static var running = false

    /// 投稿する内容
    struct Draft {
        let day: DiaryDay
        let text: String
        let content: String
    }

    private enum SyncError: LocalizedError {
        case notLoggedIn, busy, empty, dayChanged

        var errorDescription: String? {
            switch self {
            case .notLoggedIn: "設定から Nikky にログインしてください"
            case .busy: "投稿しているところです"
            case .empty: "投稿する記録がありません"
            case .dayChanged: "正午を過ぎて日付が変わりました。開き直してください"
            }
        }
    }

    /// 今の Nikky の日付の記録から、投稿する内容を作る
    static func draft() async throws -> Draft {
        let day = NikkyDate.day(for: Date())
        let context = Store.container.mainContext
        // 開いていない日のチェックインや曲も載るように、先に取り込む
        await Importer.importDay(day, into: context, force: true)
        let descriptor = FetchDescriptor<Entry>(
            predicate: Entry.on(day, includeHidden: false),
            sortBy: [SortDescriptor(\.start)])
        let text = DoseiFormatter().format(try context.fetch(descriptor).map(\.timelineItem))
        guard !text.isEmpty else { throw SyncError.empty }
        return Draft(day: day, text: text, content: NikkyDocument.json(from: text))
    }

    /// 送ると何が起きるか
    static func plan(for draft: Draft) async throws -> NikkyPublisher.Plan {
        do {
            return try await NikkyPublisher.plan(
                content: draft.content, date: draft.day, previous: lastPost, api: try api())
        } catch {
            forgetCookieIfLoggedOut(error)
            throw error
        }
    }

    /// 投稿する。投稿してあれば更新する
    static func send(_ draft: Draft) async throws {
        // 二重に投稿しないように、同時には送らない
        guard !running else { throw SyncError.busy }
        guard draft.day == NikkyDate.day(for: Date()) else { throw SyncError.dayChanged }
        running = true
        defer { running = false }
        do {
            lastPost = try await NikkyPublisher.publish(
                content: draft.content, date: draft.day, previous: lastPost, api: try api())
        } catch {
            forgetCookieIfLoggedOut(error)
            throw error
        }
    }

    /// 11時台で、まだ投稿していなければ投稿する。更新はしない
    static func autoPost() async {
        let now = Date()
        guard NikkyAccount.cookie != nil, NikkyDate.isAutoPostTime(now),
            lastPost?.date != NikkyDate.day(for: now).key
        else { return }
        do {
            try await send(try await draft())
        } catch NikkyPublisher.Skipped.writtenByHand, SyncError.busy, SyncError.empty {
            // 知らせるほどのことではない
        } catch {
            await NikkyNotification.post(failure: error)
        }
    }

    private static func api() throws -> NikkyAPI {
        guard let cookie = NikkyAccount.cookie else { throw SyncError.notLoggedIn }
        return NikkyAPI(cookie: cookie)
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
