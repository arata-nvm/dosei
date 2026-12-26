import XCTest

@testable import DoseiCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 決まった応答を返し、送られたリクエストを覚えておく
private final class FakeServer: @unchecked Sendable {
    var responses: [String: (status: Int, body: String)] = [:]
    private(set) var requests: [URLRequest] = []

    var sent: [String] { requests.map { "\($0.httpMethod!) \($0.url!.path)" } }

    var api: NikkyAPI {
        NikkyAPI(cookie: "session=a") { request in
            self.requests.append(request)
            let key = "\(request.httpMethod!) \(request.url!.path)"
            let r = self.responses[key] ?? (404, #"{"error":"NOT_FOUND"}"#)
            let response = HTTPURLResponse(
                url: request.url!, statusCode: r.status, httpVersion: nil, headerFields: nil)!
            return (Data(r.body.utf8), response)
        }
    }
}

final class NikkyTests: XCTestCase {
    private let day = DiaryDay(year: 2026, month: 11, day: 3)
    private let post = #"{"diaryDate":"2026-11-03","hash":"abc"}"#

    private func publish(
        _ content: String, previous: NikkyPublisher.Record?, recreate: Bool = false, server: FakeServer
    ) async throws -> NikkyPublisher.Record {
        try await NikkyPublisher.publish(
            content: content, date: day, previous: previous, recreate: recreate, api: server.api)
    }

    private func assertSkipped(
        _ reason: NikkyPublisher.Skipped, _ content: String, previous: NikkyPublisher.Record?,
        server: FakeServer
    ) async throws {
        do {
            _ = try await publish(content, previous: previous, server: server)
            XCTFail("投稿しないはず")
        } catch let skipped as NikkyPublisher.Skipped {
            XCTAssertEqual(skipped, reason)
        }
    }

    private func record(_ content: String) -> NikkyPublisher.Record {
        .init(date: "2026-11-03", slug: "2026-11-03-abc", content: content)
    }

    func testDocument() {
        XCTAssertEqual(
            NikkyDocument.json(from: "本文。\n\nhttps://open.spotify.com/track/3dPQuX8Gs42Y7b454ybpMR"),
            #"{"content":[{"content":[{"text":"本文。","type":"text"}],"type":"paragraph"},"#
                + #"{"attrs":{"originalUrl":"https://open.spotify.com/track/3dPQuX8Gs42Y7b454ybpMR","#
                + #""src":"https://open.spotify.com/embed/track/3dPQuX8Gs42Y7b454ybpMR"},"type":"embed"}],"#
                + #""type":"doc"}"#)
    }

    /// Nikky の日付は日本時間の正午で切り替わる
    func testDateChangesAtNoonInJapan() {
        let noon = ISO8601DateFormatter().date(from: "2026-11-03T12:00:00+09:00")!
        XCTAssertEqual(NikkyDate.day(for: noon).key, "2026-11-03")
        XCTAssertEqual(NikkyDate.day(for: noon.addingTimeInterval(-1)).key, "2026-11-02")
    }

    func testCreatesPublicPost() async throws {
        let server = FakeServer()
        server.responses = [
            "GET /api/me/posts/today": (200, #"{"data":{"item":null}}"#),
            "POST /api/me/posts": (201, #"{"data":\#(post)}"#),
        ]
        let content = NikkyDocument.json(from: "起床。")
        let outcome = try await publish(content, previous: nil, server: server)
        XCTAssertEqual(outcome, record(content))
        let body = try JSONSerialization.jsonObject(with: server.requests[1].httpBody!) as! [String: Any]
        XCTAssertEqual(body["visibility"] as? String, "public")
        XCTAssertEqual(server.requests[1].value(forHTTPHeaderField: "Cookie"), "session=a")
    }

    func testUpdatesOwnPostKeepingVisibility() async throws {
        let server = FakeServer()
        server.responses = [
            "GET /api/me/posts/today": (200, #"{"data":{"item":\#(post)}}"#),
            "GET /api/me": (200, #"{"data":{"username":"arata"}}"#),
            "GET /api/users/arata/posts/2026-11-03-abc": (
                200, #"{"data":{"visibility":"private","canEdit":true,"images":[],"audio":null}}"#
            ),
            "PATCH /api/me/posts/2026-11-03-abc": (200, #"{"data":\#(post)}"#),
        ]
        let content = NikkyDocument.json(from: "新しい。")
        let outcome = try await publish(content, previous: record("古い"), server: server)
        XCTAssertEqual(outcome, record(content))
        let body = try JSONSerialization.jsonObject(with: server.requests.last!.httpBody!) as! [String: Any]
        XCTAssertEqual(body["visibility"] as? String, "private")
    }

    func testSameContentIsNotSent() async throws {
        let server = FakeServer()
        server.responses = ["GET /api/me/posts/today": (200, #"{"data":{"item":\#(post)}}"#)]
        try await assertSkipped(.unchanged, "x", previous: record("x"), server: server)
        XCTAssertEqual(server.sent, ["GET /api/me/posts/today"])
    }

    func testDoesNotOverwritePostWrittenByHand() async throws {
        let server = FakeServer()
        server.responses = ["GET /api/me/posts/today": (200, #"{"data":{"item":\#(post)}}"#)]
        try await assertSkipped(.writtenByHand, "x", previous: nil, server: server)
        XCTAssertEqual(server.sent, ["GET /api/me/posts/today"])
    }

    func testRecreatesDeletedPostOnlyWhenAsked() async throws {
        let server = FakeServer()
        server.responses = [
            "GET /api/me/posts/today": (200, #"{"data":{"item":null}}"#),
            "POST /api/me/posts": (201, #"{"data":\#(post)}"#),
        ]
        try await assertSkipped(.deleted, "y", previous: record("x"), server: server)
        let sent = try await publish("{}", previous: record("x"), recreate: true, server: server)
        XCTAssertEqual(sent, record("{}"))
    }

    func testDoesNotRemovePhotos() async throws {
        let server = FakeServer()
        server.responses = [
            "GET /api/me/posts/today": (200, #"{"data":{"item":\#(post)}}"#),
            "GET /api/me": (200, #"{"data":{"username":"arata"}}"#),
            "GET /api/users/arata/posts/2026-11-03-abc": (
                200, #"{"data":{"visibility":"public","canEdit":true,"images":[{"url":"u"}],"audio":null}}"#
            ),
        ]
        try await assertSkipped(.locked, "y", previous: record("x"), server: server)
    }

    func testAutoPostAtElevenOfNextDay() {
        let eleven = ISO8601DateFormatter().date(from: "2026-11-04T11:00:00+09:00")!
        XCTAssertEqual(NikkyDate.autoPostTime(for: day), eleven)
        XCTAssertTrue(NikkyDate.isAutoPostTime(eleven))
        XCTAssertTrue(NikkyDate.isAutoPostTime(eleven.addingTimeInterval(3599)))
        XCTAssertFalse(NikkyDate.isAutoPostTime(eleven.addingTimeInterval(-1)))
        XCTAssertFalse(NikkyDate.isAutoPostTime(eleven.addingTimeInterval(3600)))
    }

    func testLoggedOut() async throws {
        let server = FakeServer()
        server.responses = ["GET /api/me/posts/today": (401, #"{"error":"UNAUTHORIZED"}"#)]
        do {
            _ = try await publish("x", previous: nil, server: server)
            XCTFail("エラーになるはず")
        } catch let error as NikkyAPI.APIError {
            XCTAssertTrue(error.isLoggedOut)
        }
    }
}
