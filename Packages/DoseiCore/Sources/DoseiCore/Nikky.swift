import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Nikky に投稿する本文。Nikky のエディタ（TipTap）の JSON にする。
public enum NikkyDocument {
    /// DoseiFormatter の文章を段落に分ける。Spotify の曲の URL だけの段落は、埋め込みにする。
    /// 同じ文章からは同じ文字列ができる（前に送った内容と比べるため）。
    public static func json(from text: String) -> String {
        let blocks = text.components(separatedBy: "\n\n").filter { !$0.isEmpty }.map(block)
        let doc: [String: Any] = ["type": "doc", "content": blocks]
        let data = try! JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    private static func block(_ paragraph: String) -> [String: Any] {
        let prefix = "https://open.spotify.com/track/"
        let id = String(paragraph.dropFirst(prefix.count))
        if paragraph.hasPrefix(prefix), id.count == 22, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            let embed = "https://open.spotify.com/embed/track/\(id)"
            return ["type": "embed", "attrs": ["src": embed, "originalUrl": paragraph]]
        }
        return ["type": "paragraph", "content": [["type": "text", "text": paragraph]]]
    }
}

/// Nikky の日付。日本時間の正午で切り替わる（その日の日記は、翌日の正午まで投稿できる）。
public enum NikkyDate {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }

    public static func day(for date: Date) -> DiaryDay {
        DiaryDay(calendarDayOf: date.addingTimeInterval(-12 * 3600), calendar: calendar)
    }

    /// day の日記が未投稿なら自動で投稿する時刻（締め切りの1時間前、翌日の11時）
    public static func autoPostTime(for day: DiaryDay) -> Date {
        day.adding(days: 1, calendar: calendar).start(boundaryHour: 11, calendar: calendar)
    }

    /// date が自動で投稿する時間帯（11時台）か
    public static func isAutoPostTime(_ date: Date) -> Bool {
        date >= autoPostTime(for: day(for: date))
    }
}

/// Nikky の Web アプリが使っている API（公開されたものではないので、予告なく変わりうる）。
/// ログインはブラウザと同じ Cookie を使う。
public struct NikkyAPI: Sendable {
    public static let baseURL = URL(string: "https://nikky.slimalized.dev/")!

    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    public struct Post: Decodable, Equatable, Sendable {
        public var diaryDate: String
        public var hash: String
        public var slug: String { "\(diaryDate)-\(hash)" }
    }

    public struct Detail: Decodable, Sendable {
        public var visibility: String
        public var canEdit: Bool
        public var images: [Ignored]?
        public var audio: Ignored?

        /// 中身は使わず、あるかどうかだけを見る
        public struct Ignored: Decodable, Sendable {
            public init(from decoder: Decoder) throws {}
        }
    }

    public struct APIError: LocalizedError, Equatable {
        public var status: Int
        public var code: String

        public var isLoggedOut: Bool { status == 401 }

        public var errorDescription: String? {
            isLoggedOut
                ? "Nikky のログインが切れました。設定からログインし直してください"
                : "Nikky に投稿できませんでした（\(status) \(code)）"
        }
    }

    /// Cookie ヘッダーの形（"a=1; b=2"）
    private let cookie: String
    private let transport: Transport

    public init(cookie: String, transport: @escaping Transport = NikkyAPI.urlSession) {
        self.cookie = cookie
        self.transport = transport
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // Cookie は自分で付ける
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    public static let urlSession: Transport = { request in
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    public func username() async throws -> String {
        struct Me: Decodable { var username: String }
        let me: Me = try await send("GET", "api/me")
        return me.username
    }

    /// 今の Nikky の日付の、自分の投稿
    public func today() async throws -> Post? {
        struct Today: Decodable { var item: Post? }
        let today: Today = try await send("GET", "api/me/posts/today")
        return today.item
    }

    public func detail(username: String, slug: String) async throws -> Detail {
        try await send("GET", "api/users/\(username)/posts/\(slug)")
    }

    public func create(content: String, visibility: String) async throws -> Post {
        try await send("POST", "api/me/posts", body: body(content: content, visibility: visibility))
    }

    public func update(slug: String, content: String, visibility: String) async throws {
        let _: Detail.Ignored = try await send(
            "PATCH", "api/me/posts/\(slug)", body: body(content: content, visibility: visibility))
    }

    private func body(content: String, visibility: String) throws -> Data {
        let doc = try JSONSerialization.jsonObject(with: Data(content.utf8))
        return try JSONSerialization.data(
            withJSONObject: ["content": doc, "visibility": visibility, "imageKeys": [String]()])
    }

    private func send<T: Decodable>(_ method: String, _ path: String, body: Data? = nil) async throws -> T {
        let url = URL(string: path, relativeTo: Self.baseURL)!.absoluteURL
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if method != "GET" {
            request.setValue("https://nikky.slimalized.dev", forHTTPHeaderField: "Origin")
        }

        let (data, response) = try await transport(request)
        guard (200..<300).contains(response.statusCode) else {
            let code = (try? JSONDecoder().decode(Failure.self, from: data))?.error
            throw APIError(status: response.statusCode, code: code ?? "UNKNOWN_ERROR")
        }
        return try JSONDecoder().decode(Envelope<T>.self, from: data).data
    }

    private struct Failure: Decodable { var error: String }
    private struct Envelope<Value: Decodable>: Decodable { var data: Value }
}

/// その日の投稿を作るか書き換える。
public enum NikkyPublisher {
    /// このアプリが送った投稿
    public struct Record: Equatable, Sendable {
        public var date: String
        public var slug: String
        public var content: String

        public init(date: String, slug: String, content: String) {
            self.date = date
            self.slug = slug
            self.content = content
        }
    }

    /// 投稿しなかった理由
    public enum Skipped: LocalizedError, Equatable {
        case unchanged, writtenByHand, deleted, locked

        public var errorDescription: String? {
            switch self {
            case .unchanged: "前に投稿した内容から変わっていません"
            case .writtenByHand: "Nikky で自分で書いた投稿があるので、そのままにしました"
            case .deleted: "投稿が Nikky で消されています"
            case .locked: "投稿に写真や音声があるか、編集できる期間を過ぎたので、そのままにしました"
            }
        }
    }

    /// - Parameter recreate: Nikky で消した投稿を作り直すか
    /// - Returns: 送った内容
    public static func publish(
        content: String, date: DiaryDay, previous: Record?, recreate: Bool, api: NikkyAPI
    ) async throws -> Record {
        let previous = previous?.date == date.key ? previous : nil
        let post = try await api.today()

        guard let post else {
            if previous != nil && !recreate { throw Skipped.deleted }
            let created = try await api.create(content: content, visibility: "public")
            return Record(date: created.diaryDate, slug: created.slug, content: content)
        }

        guard let previous, post.slug == previous.slug else { throw Skipped.writtenByHand }
        if previous.content == content { throw Skipped.unchanged }
        // 写真や音声を足した投稿を書き換えると消えてしまうので、そのままにする
        let detail = try await api.detail(username: try await api.username(), slug: post.slug)
        guard detail.canEdit, detail.audio == nil, detail.images?.isEmpty != false else { throw Skipped.locked }
        // 公開範囲は Nikky で変えていればそのままにする
        try await api.update(slug: post.slug, content: content, visibility: detail.visibility)
        return Record(date: date.key, slug: post.slug, content: content)
    }
}
